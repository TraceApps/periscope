#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gdk/gdkwayland.h>
#include <gdk/gdkx.h>
#include <glib/gstdio.h>
#include <unistd.h>
#include <X11/extensions/XInput2.h>
#include <wayland-client.h>

#include "pointer-constraints-unstable-v1-client-protocol.h"
#include "relative-pointer-unstable-v1-client-protocol.h"

#include <cstring>
#include <map>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // The window, once there is one; a later launch hands its links to it.
  GtkWindow* window;
  // Links (ssh://, vnc://, rdp://) from later launches, for Dart.
  FlMethodChannel* links;
  // System keys (Alt+Tab, Super) for a remote desktop session: whether Dart
  // wants them (lib/core/platform/system_key_capture.dart), and whether the
  // keyboard is grabbed now, which it is only while the window is focused.
  FlMethodChannel* keyboard;
  // Files on the system clipboard (copied in Dolphin, say), for a remote
  // desktop to paste; see lib/core/platform/clipboard_files.dart.
  FlMethodChannel* clipboard;
  // One remote desktop across every monitor; see
  // lib/core/platform/monitor_span.dart.
  FlMethodChannel* monitors;
  gboolean capture_wanted;
  gboolean captured;
  // How the window was before it spanned the monitors or floated small
  // (picture-in-picture), to put it back.
  gboolean spanned;
  gboolean floating;
  gboolean was_maximized;
  gint saved_x, saved_y, saved_width, saved_height;
  // The mouse captured for games (Capture Mouse), as Android's pointer
  // capture: the pointer grabbed (hidden), its raw movement, buttons and
  // wheel to Dart; see remote_session_screen.dart. X11 only for now.
  FlMethodChannel* mouse;
  // The window brought forward from a chat notification's Open, with the
  // desktop's activation token (lib/core/platform/chat_alerts.dart).
  FlMethodChannel* window_channel;
  gboolean mouse_captured;
  // Raw events come on a connection of their own: GDK hands each one to its
  // filters twice, which would double every move and click.
  Display* raw_display;
  guint raw_watch;
  gint xi_opcode;
  // On Wayland: the compositor's pointer lock and relative movement, bound
  // once, and while captured a pointer of our own on the seat (GDK keeps
  // its own; the compositor sends both the same buttons and wheel), locked
  // to the window, with its relative pointer.
  gboolean wl_bound;
  struct zwp_pointer_constraints_v1* wl_constraints;
  struct zwp_relative_pointer_manager_v1* wl_relative_manager;
  // The seat as we see it ourselves: whether it has a pointer at all (GDK
  // says it does even with no mouse).
  struct wl_seat* wl_seat;
  gboolean wl_seat_pointer;
  struct wl_pointer* wl_pointer;
  struct zwp_locked_pointer_v1* wl_locked;
  struct zwp_relative_pointer_v1* wl_relative;
  // The wheel's notches for this frame, when the compositor says them
  // (a mouse); a touchpad's scrolls come as distances only.
  gint wl_notches[2];
  gdouble mouse_dx, mouse_dy;
  gint mouse_buttons;
  guint mouse_flush;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static void release_mouse(MyApplication* self, gboolean tell);
static gboolean grab_pointer(MyApplication* self);

// Takes the keyboard for the window, shortcuts included. On Wayland GTK asks
// the compositor to stop handling its own shortcuts for the window (the
// keyboard-shortcuts-inhibit protocol; KDE and GNOME may ask the user once);
// on X11 it grabs the keyboard. Only while the window is focused: a grab
// kept after focus moved on would take the keyboard from the other window.
static void grab_keyboard(MyApplication* self) {
  if (self->captured || !self->capture_wanted || self->window == nullptr ||
      !gtk_window_is_active(self->window)) {
    return;
  }
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(self->window));
  if (window == nullptr) return;
  GdkSeat* seat = gdk_display_get_default_seat(gdk_window_get_display(window));
  self->captured =
      gdk_seat_grab(seat, window, GDK_SEAT_CAPABILITY_KEYBOARD, TRUE, nullptr,
                    nullptr, nullptr, nullptr) == GDK_GRAB_SUCCESS;
  // A captured mouse keeps its own grab.
  if (self->mouse_captured) grab_pointer(self);
}

static void ungrab_keyboard(MyApplication* self) {
  if (!self->captured || self->window == nullptr) return;
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(self->window));
  if (window != nullptr) {
    gdk_seat_ungrab(
        gdk_display_get_default_seat(gdk_window_get_display(window)));
  }
  self->captured = FALSE;
  // The seat's ungrab lets the pointer go too: a captured mouse takes it
  // back.
  if (self->mouse_captured) grab_pointer(self);
}

static gboolean focus_in_cb(GtkWidget*, GdkEvent*, MyApplication* self) {
  grab_keyboard(self);
  return FALSE;
}

static gboolean focus_out_cb(GtkWidget*, GdkEvent*, MyApplication* self) {
  ungrab_keyboard(self);
  // A captured mouse goes back when the window is left, as Android's.
  release_mouse(self, TRUE);
  return FALSE;
}

// A device's axes, for one that reports places (a VM's tablet, a pen, a
// touchscreen): its movement is the change in place, in screen pixels.
struct RawDevice {
  bool absolute = false;
  double min_x = 0, max_x = 0, min_y = 0, max_y = 0;
  bool seen = false;
  double last_x = 0, last_y = 0;
};
static std::map<int, RawDevice> raw_devices;

static RawDevice& raw_device(Display* x, int id) {
  auto found = raw_devices.find(id);
  if (found != raw_devices.end()) return found->second;
  RawDevice device;
  int count = 0;
  XIDeviceInfo* info = XIQueryDevice(x, id, &count);
  for (int i = 0; info != nullptr && i < info->num_classes; i++) {
    if (info->classes[i]->type != XIValuatorClass) continue;
    const auto* axis = reinterpret_cast<const XIValuatorClassInfo*>(info->classes[i]);
    if (axis->number == 0) {
      device.absolute = axis->mode == XIModeAbsolute;
      device.min_x = axis->min;
      device.max_x = axis->max;
    } else if (axis->number == 1) {
      device.min_y = axis->min;
      device.max_y = axis->max;
    }
  }
  if (info != nullptr) XIFreeDeviceInfo(info);
  return raw_devices.emplace(id, device).first->second;
}

// The captured mouse's moves, gathered into one per turn of the loop.
static gboolean flush_mouse(gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  self->mouse_flush = 0;
  if ((self->mouse_dx == 0 && self->mouse_dy == 0) || self->mouse == nullptr) {
    return G_SOURCE_REMOVE;
  }
  g_autoptr(FlValue) move = fl_value_new_list();
  fl_value_append_take(move, fl_value_new_float(self->mouse_dx));
  fl_value_append_take(move, fl_value_new_float(self->mouse_dy));
  fl_method_channel_invoke_method(self->mouse, "move", move, nullptr, nullptr, nullptr);
  self->mouse_dx = self->mouse_dy = 0;
  return G_SOURCE_REMOVE;
}

// The moves gathered so far, at once (before a button or the wheel).
static void flush_mouse_now(MyApplication* self) {
  if (self->mouse_flush != 0) {
    g_source_remove(self->mouse_flush);
    self->mouse_flush = 0;
  }
  flush_mouse(self);
}

static void send_mouse(MyApplication* self, const char* method, FlValue* args) {
  if (self->mouse != nullptr) {
    fl_method_channel_invoke_method(self->mouse, method, args, nullptr, nullptr, nullptr);
  }
}

// XInput2's raw events (from the root window, wherever the pointer is):
// movement before acceleration, as games want it, and buttons and the
// wheel. Read off the connection opened for them.
static void raw_mouse_event(MyApplication* self, XGenericEventCookie* cookie) {
  const XIRawEvent* raw = static_cast<const XIRawEvent*>(cookie->data);
  if (cookie->evtype == XI_RawMotion) {
    RawDevice& device = raw_device(self->raw_display, raw->sourceid);
    double moved[2] = {0, 0};
    bool has[2] = {false, false};
    const double* value = raw->raw_values;
    for (int axis = 0; axis < raw->valuators.mask_len * 8 && axis < 2; axis++) {
      if (!XIMaskIsSet(raw->valuators.mask, axis)) continue;
      moved[axis] = *value;
      has[axis] = true;
      value++;
    }
    if (device.absolute) {
      // Places, not movement: the change since the last, as the screen's
      // pixels.
      const int screen = DefaultScreen(self->raw_display);
      const double width = DisplayWidth(self->raw_display, screen);
      const double height = DisplayHeight(self->raw_display, screen);
      const double x = has[0] && device.max_x > device.min_x ? (moved[0] - device.min_x) / (device.max_x - device.min_x) * width : device.last_x;
      const double y = has[1] && device.max_y > device.min_y ? (moved[1] - device.min_y) / (device.max_y - device.min_y) * height : device.last_y;
      if (device.seen) {
        self->mouse_dx += x - device.last_x;
        self->mouse_dy += y - device.last_y;
      }
      device.seen = true;
      device.last_x = x;
      device.last_y = y;
    } else {
      self->mouse_dx += moved[0];
      self->mouse_dy += moved[1];
    }
    if ((self->mouse_dx != 0 || self->mouse_dy != 0) && self->mouse_flush == 0) {
      self->mouse_flush = g_idle_add(flush_mouse, self);
    }
  } else if (cookie->evtype == XI_RawButtonPress || cookie->evtype == XI_RawButtonRelease) {
    const bool down = cookie->evtype == XI_RawButtonPress;
    const int button = raw->detail;
    if (button >= 4 && button <= 7) {
      // The wheel: notches, up and right positive, as Android's.
      if (down) {
        flush_mouse_now(self);
        g_autoptr(FlValue) wheel = fl_value_new_list();
        fl_value_append_take(wheel, fl_value_new_float(button == 6 ? -1.0 : button == 7 ? 1.0 : 0.0));
        fl_value_append_take(wheel, fl_value_new_float(button == 4 ? 1.0 : button == 5 ? -1.0 : 0.0));
        send_mouse(self, "wheel", wheel);
      }
    } else {
      // X's buttons as RFB's bits, as Android's: left, middle, right,
      // back, forward.
      const int bit = button == 1 ? 1 : button == 2 ? 2 : button == 3 ? 4 : button == 8 ? 1 << 7 : button == 9 ? 1 << 8 : 0;
      const int mask = down ? (self->mouse_buttons | bit) : (self->mouse_buttons & ~bit);
      if (bit != 0 && mask != self->mouse_buttons) {
        flush_mouse_now(self);
        self->mouse_buttons = mask;
        g_autoptr(FlValue) buttons = fl_value_new_int(mask);
        send_mouse(self, "buttons", buttons);
      }
    }
  }
}

static gboolean raw_mouse_ready(GIOChannel*, GIOCondition, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  Display* x = self->raw_display;
  if (x == nullptr) return G_SOURCE_REMOVE;
  while (XPending(x)) {
    XEvent ev;
    XNextEvent(x, &ev);
    if (ev.type != GenericEvent || ev.xcookie.extension != self->xi_opcode || !XGetEventData(x, &ev.xcookie)) continue;
    if (self->mouse_captured) raw_mouse_event(self, &ev.xcookie);
    XFreeEventData(x, &ev.xcookie);
  }
  return G_SOURCE_CONTINUE;
}

// The pointer only (not the keyboard, which may be grabbed for the system
// keys): every click comes here, the pointer hidden everywhere.
static gboolean grab_pointer(MyApplication* self) {
  GdkWindow* window = self->window != nullptr ? gtk_widget_get_window(GTK_WIDGET(self->window)) : nullptr;
  if (window == nullptr) return FALSE;
  GdkDisplay* display = gdk_window_get_display(window);
  // X11's only: Wayland's capture is the compositor's pointer lock, and a
  // GDK grab there would leave its blank cursor behind after release.
  if (!GDK_IS_X11_DISPLAY(display)) return FALSE;
  GdkDevice* pointer = gdk_seat_get_pointer(gdk_display_get_default_seat(display));
  g_autoptr(GdkCursor) blank = gdk_cursor_new_for_display(display, GDK_BLANK_CURSOR);
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  const GdkGrabStatus grabbed = gdk_device_grab(
      pointer, window, GDK_OWNERSHIP_NONE, TRUE,
      static_cast<GdkEventMask>(GDK_POINTER_MOTION_MASK | GDK_BUTTON_PRESS_MASK |
                                GDK_BUTTON_RELEASE_MASK | GDK_SCROLL_MASK),
      blank, GDK_CURRENT_TIME);
  G_GNUC_END_IGNORE_DEPRECATIONS
  return grabbed == GDK_GRAB_SUCCESS;
}

static void wl_seat_capabilities(void* data, struct wl_seat*, uint32_t capabilities) {
  MY_APPLICATION(data)->wl_seat_pointer = (capabilities & WL_SEAT_CAPABILITY_POINTER) != 0;
}

static void wl_seat_name(void*, struct wl_seat*, const char*) {}

static const struct wl_seat_listener wl_seat_listener = {wl_seat_capabilities, wl_seat_name};

// Wayland: the compositor's globals for the pointer lock and relative
// movement, and the seat.
static void wl_global(void* data, struct wl_registry* registry, uint32_t name, const char* interface, uint32_t version) {
  MyApplication* self = MY_APPLICATION(data);
  if (strcmp(interface, wl_seat_interface.name) == 0 && self->wl_seat == nullptr) {
    // Version 5: the wheel's notches (axis_discrete) and the pointer's own
    // release.
    self->wl_seat = static_cast<struct wl_seat*>(wl_registry_bind(registry, name, &wl_seat_interface, MIN(version, 5u)));
    wl_seat_add_listener(self->wl_seat, &wl_seat_listener, self);
    return;
  }
  if (strcmp(interface, zwp_pointer_constraints_v1_interface.name) == 0) {
    self->wl_constraints = static_cast<struct zwp_pointer_constraints_v1*>(
        wl_registry_bind(registry, name, &zwp_pointer_constraints_v1_interface, 1));
  } else if (strcmp(interface, zwp_relative_pointer_manager_v1_interface.name) == 0) {
    self->wl_relative_manager = static_cast<struct zwp_relative_pointer_manager_v1*>(
        wl_registry_bind(registry, name, &zwp_relative_pointer_manager_v1_interface, 1));
  }
}

static void wl_global_gone(void*, struct wl_registry*, uint32_t) {}

static const struct wl_registry_listener wl_registry_listener = {wl_global, wl_global_gone};

// The relative pointer's movement, before acceleration, as games want it.
static void wl_relative_motion(void* data, struct zwp_relative_pointer_v1*, uint32_t, uint32_t, wl_fixed_t,
                               wl_fixed_t, wl_fixed_t dx_unaccel, wl_fixed_t dy_unaccel) {
  MyApplication* self = MY_APPLICATION(data);
  if (!self->mouse_captured) return;
  self->mouse_dx += wl_fixed_to_double(dx_unaccel);
  self->mouse_dy += wl_fixed_to_double(dy_unaccel);
  if ((self->mouse_dx != 0 || self->mouse_dy != 0) && self->mouse_flush == 0) {
    self->mouse_flush = g_idle_add(flush_mouse, self);
  }
}

static const struct zwp_relative_pointer_v1_listener wl_relative_listener = {wl_relative_motion};

static void wl_locked(void*, struct zwp_locked_pointer_v1*) {}

// The compositor ended the lock (the window lost focus, say): let go, as
// Android's does when the system takes capture back.
static void wl_unlocked(void* data, struct zwp_locked_pointer_v1*) {
  release_mouse(MY_APPLICATION(data), TRUE);
}

static const struct zwp_locked_pointer_v1_listener wl_locked_listener = {wl_locked, wl_unlocked};

// Our own pointer's events: only its buttons and wheel matter.
static void wl_enter(void*, struct wl_pointer*, uint32_t, struct wl_surface*, wl_fixed_t, wl_fixed_t) {}
static void wl_leave(void*, struct wl_pointer*, uint32_t, struct wl_surface*) {}
static void wl_motion(void*, struct wl_pointer*, uint32_t, wl_fixed_t, wl_fixed_t) {}

static void wl_button(void* data, struct wl_pointer*, uint32_t, uint32_t, uint32_t button, uint32_t state) {
  MyApplication* self = MY_APPLICATION(data);
  if (!self->mouse_captured) return;
  // Linux's button codes as RFB's bits, as Android's: left, middle, right,
  // back, forward (BTN_LEFT 0x110 and on).
  const int bit = button == 0x110 ? 1 : button == 0x112 ? 2 : button == 0x111 ? 4 : button == 0x113 ? 1 << 7 : button == 0x114 ? 1 << 8 : 0;
  const bool down = state == WL_POINTER_BUTTON_STATE_PRESSED;
  const int mask = down ? (self->mouse_buttons | bit) : (self->mouse_buttons & ~bit);
  if (bit == 0 || mask == self->mouse_buttons) return;
  flush_mouse_now(self);
  self->mouse_buttons = mask;
  g_autoptr(FlValue) buttons = fl_value_new_int(mask);
  send_mouse(self, "buttons", buttons);
}

static void wl_wheel(MyApplication* self, double dx, double dy) {
  flush_mouse_now(self);
  g_autoptr(FlValue) wheel = fl_value_new_list();
  fl_value_append_take(wheel, fl_value_new_float(dx));
  fl_value_append_take(wheel, fl_value_new_float(dy));
  send_mouse(self, "wheel", wheel);
}

// The wheel: notches, up and right positive, as Android's. A mouse's come
// counted (axis_discrete, just before); a touchpad's as a distance, about
// ten to a notch.
static void wl_axis(void* data, struct wl_pointer*, uint32_t, uint32_t axis, wl_fixed_t value) {
  MyApplication* self = MY_APPLICATION(data);
  if (!self->mouse_captured || axis > 1) return;
  const int notches = self->wl_notches[axis];
  self->wl_notches[axis] = 0;
  const double amount = notches != 0 ? notches : wl_fixed_to_double(value) / 10.0;
  if (axis == WL_POINTER_AXIS_VERTICAL_SCROLL) {
    wl_wheel(self, 0, -amount);
  } else {
    wl_wheel(self, amount, 0);
  }
}

static void wl_frame(void*, struct wl_pointer*) {}
static void wl_axis_source(void*, struct wl_pointer*, uint32_t) {}
static void wl_axis_stop(void*, struct wl_pointer*, uint32_t, uint32_t) {}

static void wl_axis_discrete(void* data, struct wl_pointer*, uint32_t axis, int32_t discrete) {
  MyApplication* self = MY_APPLICATION(data);
  if (axis <= 1) self->wl_notches[axis] += discrete;
}

// Newer pointers' events, where the headers have them (libwayland 1.21 and
// 1.22): the listener holds one for every event its pointer can send.
#ifdef WL_POINTER_AXIS_VALUE120_SINCE_VERSION
static void wl_axis_value120(void* data, struct wl_pointer*, uint32_t axis, int32_t value120) {
  MyApplication* self = MY_APPLICATION(data);
  if (axis <= 1 && value120 % 120 == 0) self->wl_notches[axis] += value120 / 120;
}
#endif
#ifdef WL_POINTER_AXIS_RELATIVE_DIRECTION_SINCE_VERSION
static void wl_axis_relative_direction(void*, struct wl_pointer*, uint32_t, uint32_t) {}
#endif

static const struct wl_pointer_listener wl_pointer_listener = {
    wl_enter,
    wl_leave,
    wl_motion,
    wl_button,
    wl_axis,
    wl_frame,
    wl_axis_source,
    wl_axis_stop,
    wl_axis_discrete,
#ifdef WL_POINTER_AXIS_VALUE120_SINCE_VERSION
    wl_axis_value120,
#endif
#ifdef WL_POINTER_AXIS_RELATIVE_DIRECTION_SINCE_VERSION
    wl_axis_relative_direction,
#endif
};

// The hidden pointer, on the window and Flutter's view (which sets its own).
static void hide_pointer(MyApplication* self, gboolean hide) {
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(self->window));
  if (window == nullptr) return;
  g_autoptr(GdkCursor) blank =
      hide ? gdk_cursor_new_for_display(gdk_window_get_display(window), GDK_BLANK_CURSOR) : nullptr;
  gdk_window_set_cursor(window, blank);
  GtkWidget* view = gtk_bin_get_child(GTK_BIN(self->window));
  GdkWindow* view_window = view != nullptr ? gtk_widget_get_window(view) : nullptr;
  if (view_window != nullptr && view_window != window) gdk_window_set_cursor(view_window, blank);
}

// Wayland: the pointer locked to the window (until it loses focus) and its
// relative movement read, where the compositor offers both (KDE, GNOME and
// wlroots do).
static gboolean capture_mouse_wayland(MyApplication* self, GdkDisplay* display, GdkWindow* window) {
  struct wl_display* wl = gdk_wayland_display_get_wl_display(display);
  if (!self->wl_bound) {
    self->wl_bound = TRUE;
    struct wl_registry* registry = wl_display_get_registry(wl);
    wl_registry_add_listener(registry, &wl_registry_listener, self);
    // The globals, then what the seat has.
    wl_display_roundtrip(wl);
    wl_display_roundtrip(wl);
    wl_registry_destroy(registry);
  }
  if (self->wl_constraints == nullptr || self->wl_relative_manager == nullptr) return FALSE;
  // No mouse at all: asking the seat for a pointer would be a protocol
  // error, which ends the app's connection to the desktop.
  if (self->wl_seat == nullptr || !self->wl_seat_pointer) return FALSE;
  struct wl_seat* seat = self->wl_seat;
  struct wl_surface* surface = gdk_wayland_window_get_wl_surface(window);
  if (surface == nullptr) return FALSE;
  self->wl_notches[0] = self->wl_notches[1] = 0;
  self->wl_pointer = wl_seat_get_pointer(seat);
  wl_pointer_add_listener(self->wl_pointer, &wl_pointer_listener, self);
  self->wl_relative = zwp_relative_pointer_manager_v1_get_relative_pointer(self->wl_relative_manager, self->wl_pointer);
  zwp_relative_pointer_v1_add_listener(self->wl_relative, &wl_relative_listener, self);
  self->wl_locked = zwp_pointer_constraints_v1_lock_pointer(self->wl_constraints, surface, self->wl_pointer, nullptr,
                                                            ZWP_POINTER_CONSTRAINTS_V1_LIFETIME_ONESHOT);
  zwp_locked_pointer_v1_add_listener(self->wl_locked, &wl_locked_listener, self);
  wl_display_flush(wl);
  return TRUE;
}

static void release_mouse_wayland(MyApplication* self) {
  if (self->wl_locked != nullptr) {
    zwp_locked_pointer_v1_destroy(self->wl_locked);
    self->wl_locked = nullptr;
  }
  if (self->wl_relative != nullptr) {
    zwp_relative_pointer_v1_destroy(self->wl_relative);
    self->wl_relative = nullptr;
  }
  if (self->wl_pointer != nullptr) {
    if (wl_pointer_get_version(self->wl_pointer) >= WL_POINTER_RELEASE_SINCE_VERSION) {
      wl_pointer_release(self->wl_pointer);
    } else {
      wl_pointer_destroy(self->wl_pointer);
    }
    self->wl_pointer = nullptr;
  }
}

static gboolean capture_mouse(MyApplication* self) {
  if (self->mouse_captured) return TRUE;
  if (self->window == nullptr) return FALSE;
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(self->window));
  if (window == nullptr) return FALSE;
  GdkDisplay* display = gdk_window_get_display(window);
  if (GDK_IS_WAYLAND_DISPLAY(display)) {
    if (!capture_mouse_wayland(self, display, window)) return FALSE;
    self->mouse_captured = TRUE;
    self->mouse_dx = self->mouse_dy = 0;
    self->mouse_buttons = 0;
    hide_pointer(self, TRUE);
    return TRUE;
  }
  if (!GDK_IS_X11_DISPLAY(display)) return FALSE;
  // The raw events' own connection, opened once.
  if (self->raw_display == nullptr) {
    self->raw_display = XOpenDisplay(gdk_display_get_name(display));
    if (self->raw_display == nullptr) return FALSE;
    int event, error;
    if (!XQueryExtension(self->raw_display, "XInputExtension", &self->xi_opcode, &event, &error)) {
      XCloseDisplay(self->raw_display);
      self->raw_display = nullptr;
      return FALSE;
    }
    GIOChannel* channel = g_io_channel_unix_new(ConnectionNumber(self->raw_display));
    self->raw_watch = g_io_add_watch(channel, G_IO_IN, raw_mouse_ready, self);
    g_io_channel_unref(channel);
  }
  Display* x = self->raw_display;
  if (!grab_pointer(self)) return FALSE;
  // Devices are looked at afresh: one may have come or gone.
  raw_devices.clear();
  unsigned char bits[XIMaskLen(XI_LASTEVENT)] = {};
  XISetMask(bits, XI_RawMotion);
  XISetMask(bits, XI_RawButtonPress);
  XISetMask(bits, XI_RawButtonRelease);
  XIEventMask mask = {XIAllMasterDevices, static_cast<int>(sizeof(bits)), bits};
  XISelectEvents(x, DefaultRootWindow(x), &mask, 1);
  XFlush(x);
  self->mouse_captured = TRUE;
  self->mouse_dx = self->mouse_dy = 0;
  self->mouse_buttons = 0;
  return TRUE;
}

// The window gone (closed while the mouse was captured, say): the mouse let
// go while it's still there, and the window never touched after.
static void window_destroyed_cb(GtkWidget*, MyApplication* self) {
  release_mouse(self, FALSE);
  self->window = nullptr;
}

static void release_mouse(MyApplication* self, gboolean tell) {
  if (!self->mouse_captured) return;
  flush_mouse_now(self);
  self->mouse_captured = FALSE;
  if (self->wl_pointer != nullptr) {
    release_mouse_wayland(self);
    if (self->window != nullptr) hide_pointer(self, FALSE);
    if (self->mouse_buttons != 0) {
      self->mouse_buttons = 0;
      g_autoptr(FlValue) none = fl_value_new_int(0);
      send_mouse(self, "buttons", none);
    }
    if (tell) send_mouse(self, "released", nullptr);
    return;
  }
  if (self->raw_display != nullptr) {
    Display* x = self->raw_display;
    unsigned char bits[XIMaskLen(XI_LASTEVENT)] = {};
    XIEventMask mask = {XIAllMasterDevices, static_cast<int>(sizeof(bits)), bits};
    XISelectEvents(x, DefaultRootWindow(x), &mask, 1);
    XFlush(x);
  }
  GdkWindow* window = self->window != nullptr ? gtk_widget_get_window(GTK_WIDGET(self->window)) : nullptr;
  if (window != nullptr) {
    GdkDisplay* display = gdk_window_get_display(window);
    G_GNUC_BEGIN_IGNORE_DEPRECATIONS
    gdk_device_ungrab(gdk_seat_get_pointer(gdk_display_get_default_seat(display)), GDK_CURRENT_TIME);
    G_GNUC_END_IGNORE_DEPRECATIONS
  }
  // Nothing left held at the computer.
  if (self->mouse_buttons != 0) {
    self->mouse_buttons = 0;
    g_autoptr(FlValue) none = fl_value_new_int(0);
    send_mouse(self, "buttons", none);
  }
  if (tell) send_mouse(self, "released", nullptr);
}

// "capture" (bool): the mouse captured for games, or given back. Answers
// whether it's captured now.
static void mouse_method_cb(FlMethodChannel* channel, FlMethodCall* method_call,
                            gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(fl_method_call_get_name(method_call), "capture") == 0) {
    FlValue* args = fl_method_call_get_args(method_call);
    const gboolean on = args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL &&
                        fl_value_get_bool(args);
    gboolean captured = FALSE;
    if (on) {
      captured = capture_mouse(self);
    } else {
      release_mouse(self, FALSE);
    }
    g_autoptr(FlValue) result = fl_value_new_bool(captured);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

// "capture" (bool): take the system keys while focused, or give them back.
// Answers whether they are taken now.
static void keyboard_method_cb(FlMethodChannel* channel,
                               FlMethodCall* method_call, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(fl_method_call_get_name(method_call), "capture") == 0) {
    FlValue* args = fl_method_call_get_args(method_call);
    self->capture_wanted = args != nullptr &&
                           fl_value_get_type(args) == FL_VALUE_TYPE_BOOL &&
                           fl_value_get_bool(args);
    if (self->capture_wanted) {
      grab_keyboard(self);
    } else {
      ungrab_keyboard(self);
    }
    g_autoptr(FlValue) result = fl_value_new_bool(self->captured);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

// The local paths of the files on the clipboard, answered when GTK has them.
// GTK owns [uris] and frees them after this returns.
static void clipboard_uris_cb(GtkClipboard*, gchar** uris, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(FlValue) list = fl_value_new_list();
  for (gchar** uri = uris; uri != nullptr && *uri != nullptr; uri++) {
    // Only files here: a link to a web page is text, not a file.
    g_autofree gchar* path = g_filename_from_uri(*uri, nullptr, nullptr);
    if (path != nullptr) fl_value_append_take(list, fl_value_new_string(path));
  }
  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_success_response_new(list));
  fl_method_call_respond(call, response, nullptr);
}

// Serves files this app put on the clipboard, as a file manager's copy does:
// a URI list, and GNOME's copy for the file managers that read that first.
// The data is the NULL-terminated URI list "put" made.
static void clipboard_get_cb(GtkClipboard*, GtkSelectionData* selection,
                             guint info, gpointer data) {
  gchar** uris = static_cast<gchar**>(data);
  if (info == 0) {
    gtk_selection_data_set_uris(selection, uris);
    return;
  }
  g_autoptr(GString) copied = g_string_new("copy");
  for (gchar** uri = uris; *uri != nullptr; uri++) {
    g_string_append_c(copied, '\n');
    g_string_append(copied, *uri);
  }
  gtk_selection_data_set(selection, gtk_selection_data_get_target(selection),
                         8, reinterpret_cast<const guchar*>(copied->str),
                         copied->len);
}

static void clipboard_clear_cb(GtkClipboard*, gpointer data) {
  g_strfreev(static_cast<gchar**>(data));
}

// How many times something new was copied, anywhere: a picture is read
// only when this has moved.
static gint64 clipboard_changes = 0;

static void clipboard_owner_change_cb(GtkClipboard*, GdkEvent*, gpointer) {
  clipboard_changes++;
}

// The picture on the clipboard as PNG, answered when GTK has it; null when
// there's none.
static void clipboard_image_cb(GtkClipboard*, GdkPixbuf* pixbuf,
                               gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(FlValue) result = fl_value_new_null();
  gchar* png = nullptr;
  gsize size = 0;
  if (pixbuf != nullptr &&
      gdk_pixbuf_save_to_buffer(pixbuf, &png, &size, "png", nullptr, nullptr)) {
    result = fl_value_new_uint8_list(reinterpret_cast<const uint8_t*>(png),
                                     size);
    g_free(png);
  }
  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  fl_method_call_respond(call, response, nullptr);
}

// "files": the paths of the files on the clipboard, empty when there are
// none (text, an image, nothing). Asynchronous: the clipboard's owner, often
// another app, answers in its own time.
// "put": copies the given paths, for pasting in a file manager.
// "image": the picture on the clipboard as PNG, or null; "putImage" copies
// a PNG; "stamp" counts the copies made, anywhere, to tell a new one.
static void clipboard_method_cb(FlMethodChannel*, FlMethodCall* method_call,
                                gpointer) {
  const gchar* method = fl_method_call_get_name(method_call);
  GtkClipboard* clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  if (g_strcmp0(method, "files") == 0) {
    gtk_clipboard_request_uris(clipboard, clipboard_uris_cb,
                               g_object_ref(method_call));
    return;
  }
  if (g_strcmp0(method, "image") == 0) {
    gtk_clipboard_request_image(clipboard, clipboard_image_cb,
                                g_object_ref(method_call));
    return;
  }
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(method, "stamp") == 0) {
    response = FL_METHOD_RESPONSE(
        fl_method_success_response_new(fl_value_new_int(clipboard_changes)));
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }
  if (g_strcmp0(method, "putImage") == 0) {
    FlValue* args = fl_method_call_get_args(method_call);
    gboolean ok = FALSE;
    if (fl_value_get_type(args) == FL_VALUE_TYPE_UINT8_LIST) {
      g_autoptr(GdkPixbufLoader) loader = gdk_pixbuf_loader_new();
      if (gdk_pixbuf_loader_write(loader, fl_value_get_uint8_list(args),
                                  fl_value_get_length(args), nullptr) &&
          gdk_pixbuf_loader_close(loader, nullptr)) {
        GdkPixbuf* pixbuf = gdk_pixbuf_loader_get_pixbuf(loader);
        if (pixbuf != nullptr) {
          gtk_clipboard_set_image(clipboard, pixbuf);
          ok = TRUE;
        }
      }
    }
    response = FL_METHOD_RESPONSE(
        fl_method_success_response_new(fl_value_new_bool(ok)));
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }
  if (g_strcmp0(method, "put") == 0) {
    FlValue* args = fl_method_call_get_args(method_call);
    GPtrArray* uris = g_ptr_array_new();
    if (fl_value_get_type(args) == FL_VALUE_TYPE_LIST) {
      for (size_t i = 0; i < fl_value_get_length(args); i++) {
        FlValue* path = fl_value_get_list_value(args, i);
        if (fl_value_get_type(path) != FL_VALUE_TYPE_STRING) continue;
        gchar* uri =
            g_filename_to_uri(fl_value_get_string(path), nullptr, nullptr);
        if (uri != nullptr) g_ptr_array_add(uris, uri);
      }
    }
    g_ptr_array_add(uris, nullptr);
    gchar** list = reinterpret_cast<gchar**>(g_ptr_array_free(uris, FALSE));
    static const GtkTargetEntry targets[] = {
        {const_cast<gchar*>("text/uri-list"), 0, 0},
        {const_cast<gchar*>("x-special/gnome-copied-files"), 0, 1},
    };
    // The list is freed by clipboard_clear_cb once something else is copied.
    gboolean ok = list[0] != nullptr &&
                  gtk_clipboard_set_with_data(
                      gtk_clipboard_get(GDK_SELECTION_CLIPBOARD), targets,
                      G_N_ELEMENTS(targets), clipboard_get_cb,
                      clipboard_clear_cb, list);
    if (!ok) g_strfreev(list);
    response = FL_METHOD_RESPONSE(
        fl_method_success_response_new(fl_value_new_bool(ok)));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

// How the window can be spread across the monitors: X11 places windows as
// asked; on Wayland only the compositor can, and KDE's (KWin) takes a script
// to do it. Other Wayland desktops can't, so the option isn't offered.
static const gchar* span_method() {
  GdkDisplay* display = gdk_display_get_default();
  if (GDK_IS_X11_DISPLAY(display)) return "x11";
  const gchar* desktop = g_getenv("XDG_CURRENT_DESKTOP");
  if (GDK_IS_WAYLAND_DISPLAY(display) && desktop != nullptr &&
      strstr(desktop, "KDE") != nullptr) {
    return "kwin";
  }
  return nullptr;
}

// Each monitor, in the desktop's logical pixels with its scale; the primary
// one marked (on Wayland, where there is none, the one at 0,0).
static FlValue* monitors_list() {
  GdkDisplay* display = gdk_display_get_default();
  GdkMonitor* primary = gdk_display_get_primary_monitor(display);
  FlValue* list = fl_value_new_list();
  const int count = gdk_display_get_n_monitors(display);
  for (int i = 0; i < count; i++) {
    GdkMonitor* monitor = gdk_display_get_monitor(display, i);
    GdkRectangle geometry;
    gdk_monitor_get_geometry(monitor, &geometry);
    FlValue* entry = fl_value_new_map();
    fl_value_set_string_take(entry, "x", fl_value_new_int(geometry.x));
    fl_value_set_string_take(entry, "y", fl_value_new_int(geometry.y));
    fl_value_set_string_take(entry, "width", fl_value_new_int(geometry.width));
    fl_value_set_string_take(entry, "height",
                             fl_value_new_int(geometry.height));
    fl_value_set_string_take(
        entry, "scale",
        fl_value_new_float(gdk_monitor_get_scale_factor(monitor)));
    const gboolean is_primary =
        primary != nullptr ? monitor == primary
                           : geometry.x == 0 && geometry.y == 0;
    fl_value_set_string_take(entry, "primary", fl_value_new_bool(is_primary));
    fl_value_append_take(list, entry);
  }
  return list;
}

// Runs a KWin script once, for placing the window on Wayland, where only the
// compositor can. The same plugin name each time: loading unloads the last.
static void run_kwin_script(const gchar* source) {
  g_autoptr(GError) error = nullptr;
  g_autoptr(GDBusConnection) bus =
      g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &error);
  if (bus == nullptr) return;
  gchar* path = nullptr;
  const gint fd = g_file_open_tmp("periscope-span-XXXXXX.js", &path, &error);
  if (fd < 0) return;
  close(fd);
  if (!g_file_set_contents(path, source, -1, nullptr)) {
    g_free(path);
    return;
  }
  const gchar* plugin = "periscope-span";
  g_autoptr(GVariant) unloaded = g_dbus_connection_call_sync(
      bus, "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting",
      "unloadScript", g_variant_new("(s)", plugin), nullptr,
      G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, nullptr);
  g_autoptr(GVariant) loaded = g_dbus_connection_call_sync(
      bus, "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting",
      "loadScript", g_variant_new("(ss)", path, plugin), G_VARIANT_TYPE("(i)"),
      G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, &error);
  if (loaded != nullptr) {
    gint id = -1;
    g_variant_get(loaded, "(i)", &id);
    if (id >= 0) {
      g_autofree gchar* object = g_strdup_printf("/Scripting/Script%d", id);
      g_autoptr(GVariant) ran = g_dbus_connection_call_sync(
          bus, "org.kde.KWin", object, "org.kde.kwin.Script", "run", nullptr,
          nullptr, G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, nullptr);
    }
  }
  g_unlink(path);
  g_free(path);
}

// What the script does to this process's window, once GTK has dropped its
// decorations; KWin script is JavaScript.
typedef struct {
  gchar* script;
} KwinJob;

static gboolean kwin_job_cb(gpointer data) {
  KwinJob* job = static_cast<KwinJob*>(data);
  run_kwin_script(job->script);
  g_free(job->script);
  g_free(job);
  return G_SOURCE_REMOVE;
}

static void run_kwin_script_soon(gchar* script) {
  KwinJob* job = g_new0(KwinJob, 1);
  job->script = script;
  // A moment for GTK to drop or restore its decorations first, so KWin
  // places the window as it will be.
  g_timeout_add(150, kwin_job_cb, job);
}

// Spreads the window over x, y, width and height (the desktop's logical
// pixels): no decorations, above the panels.
static void span_window(MyApplication* self, gint x, gint y, gint width,
                        gint height) {
  GtkWindow* window = self->window;
  if (!self->spanned) {
    self->was_maximized = gtk_window_is_maximized(window);
    gtk_window_get_position(window, &self->saved_x, &self->saved_y);
    gtk_window_get_size(window, &self->saved_width, &self->saved_height);
  }
  self->spanned = TRUE;
  gtk_window_unfullscreen(window);
  gtk_window_unmaximize(window);
  gtk_window_set_decorated(window, FALSE);
  gtk_window_set_keep_above(window, TRUE);
  gtk_window_resize(window, width, height);
  if (g_strcmp0(span_method(), "x11") == 0) {
    gtk_window_move(window, x, y);
    return;
  }
  run_kwin_script_soon(g_strdup_printf(
      "for (const w of workspace.windowList()) {\n"
      "  if (w.pid !== %d || !w.normalWindow) continue;\n"
      "  w.fullScreen = false;\n"
      "  w.setMaximize(false, false);\n"
      "  w.keepAbove = true;\n"
      "  w.frameGeometry = {x: %d, y: %d, width: %d, height: %d};\n"
      "}\n",
      getpid(), x, y, width, height));
}

// Back as it was: decorated, at its old size (and place, where the desktop
// lets an app say), or maximized again.
static void unspan_window(MyApplication* self) {
  if (!self->spanned) return;
  self->spanned = FALSE;
  GtkWindow* window = self->window;
  gtk_window_set_keep_above(window, FALSE);
  gtk_window_set_decorated(window, TRUE);
  gtk_window_resize(window, self->saved_width, self->saved_height);
  if (g_strcmp0(span_method(), "x11") == 0) {
    gtk_window_move(window, self->saved_x, self->saved_y);
    if (self->was_maximized) gtk_window_maximize(window);
    return;
  }
  run_kwin_script_soon(g_strdup_printf(
      "for (const w of workspace.windowList()) {\n"
      "  if (w.pid !== %d || !w.normalWindow) continue;\n"
      "  w.keepAbove = false;\n"
      "  if (%s) { w.setMaximize(true, true); continue; }\n"
      "  const area = workspace.clientArea(KWin.PlacementArea, w);\n"
      "  w.frameGeometry = {x: area.x + (area.width - %d) / 2,\n"
      "    y: area.y + (area.height - %d) / 2, width: %d, height: %d};\n"
      "}\n",
      getpid(), self->was_maximized ? "true" : "false", self->saved_width,
      self->saved_height, self->saved_width, self->saved_height));
}

// Shrinks the window to width by height (logical pixels), borderless and on
// top, in the bottom right corner of its monitor: picture-in-picture for a
// session. On a Wayland desktop other than KDE Plasma it still shrinks, but
// only the user can keep it on top there (the window menu).
static void float_window(MyApplication* self, gint width, gint height) {
  GtkWindow* window = self->window;
  if (self->spanned || self->floating) return;
  self->was_maximized = gtk_window_is_maximized(window);
  gtk_window_get_position(window, &self->saved_x, &self->saved_y);
  gtk_window_get_size(window, &self->saved_width, &self->saved_height);
  self->floating = TRUE;
  gtk_window_unfullscreen(window);
  gtk_window_unmaximize(window);
  // Smaller than the host list's own minimum.
  gtk_widget_set_size_request(GTK_WIDGET(window), 160, 90);
  gtk_window_set_decorated(window, FALSE);
  gtk_window_set_keep_above(window, TRUE);
  gtk_window_resize(window, width, height);
  const gchar* method = span_method();
  if (g_strcmp0(method, "x11") == 0) {
    GdkDisplay* display = gdk_display_get_default();
    GdkMonitor* monitor = gdk_display_get_monitor_at_window(
        display, gtk_widget_get_window(GTK_WIDGET(window)));
    GdkRectangle area;
    gdk_monitor_get_workarea(monitor, &area);
    gtk_window_move(window, area.x + area.width - width - 24,
                    area.y + area.height - height - 24);
  } else if (g_strcmp0(method, "kwin") == 0) {
    run_kwin_script_soon(g_strdup_printf(
        "for (const w of workspace.windowList()) {\n"
        "  if (w.pid !== %d || !w.normalWindow) continue;\n"
        "  w.fullScreen = false;\n"
        "  w.setMaximize(false, false);\n"
        "  w.keepAbove = true;\n"
        "  const area = workspace.clientArea(KWin.PlacementArea, w);\n"
        "  w.frameGeometry = {x: area.x + area.width - %d - 24,\n"
        "    y: area.y + area.height - %d - 24, width: %d, height: %d};\n"
        "}\n",
        getpid(), width, height, width, height));
  }
}

static void unfloat_window(MyApplication* self) {
  if (!self->floating) return;
  self->floating = FALSE;
  gtk_widget_set_size_request(GTK_WIDGET(self->window), 360, 480);
  // The same way back as from spanning.
  self->spanned = TRUE;
  unspan_window(self);
}

// "method": how the window can span ("x11", "kwin"), or null where it
// can't. "list": the monitors. "span" ({x, y, width, height}): across them.
// "unspan": back as it was.
static void monitors_method_cb(FlMethodChannel*, FlMethodCall* method_call,
                               gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* name = fl_method_call_get_name(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(name, "method") == 0) {
    const gchar* method = span_method();
    g_autoptr(FlValue) result =
        method == nullptr ? fl_value_new_null() : fl_value_new_string(method);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (g_strcmp0(name, "list") == 0) {
    g_autoptr(FlValue) result = monitors_list();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (g_strcmp0(name, "span") == 0 && span_method() != nullptr) {
    FlValue* args = fl_method_call_get_args(method_call);
    auto get = [args](const char* key) -> gint {
      FlValue* v = fl_value_lookup_string(args, key);
      return v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_INT
                 ? static_cast<gint>(fl_value_get_int(v))
                 : 0;
    };
    span_window(self, get("x"), get("y"), get("width"), get("height"));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(name, "unspan") == 0) {
    unspan_window(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(name, "float") == 0) {
    FlValue* args = fl_method_call_get_args(method_call);
    auto get = [args](const char* key) -> gint {
      FlValue* v = fl_value_lookup_string(args, key);
      return v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_INT
                 ? static_cast<gint>(fl_value_get_int(v))
                 : 0;
    };
    float_window(self, get("width"), get("height"));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(name, "unfloat") == 0) {
    unfloat_window(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

// "present" [token]: the window to the front. A Wayland desktop only lets a
// window take focus with a token from what the person clicked (here, the
// notification), which GTK hands on as the startup id.
static void window_method_cb(FlMethodChannel*, FlMethodCall* method_call,
                             gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(fl_method_call_get_name(method_call), "present") == 0) {
    FlValue* args = fl_method_call_get_args(method_call);
    if (self->window != nullptr) {
      if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_STRING) {
        gtk_window_set_startup_id(self->window, fl_value_get_string(args));
      }
      gtk_window_present(self->window);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  // Launched again: bring the window forward rather than open another.
  if (self->window != nullptr) {
    gtk_window_present(self->window);
    return;
  }
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  g_signal_connect(window, "destroy", G_CALLBACK(window_destroyed_cb), self);

  // No system title bar: Periscope draws its own, with minimize, maximize
  // and close (lib/core/widgets/window_frame.dart). An empty custom title bar
  // keeps GTK's client-side decorations, so the window still has its resize
  // edges and shadow, without the header bar that had only a close button.
  GtkWidget* empty_titlebar = gtk_fixed_new();
  gtk_widget_set_size_request(empty_titlebar, 0, 0);
  gtk_widget_show(empty_titlebar);
  gtk_window_set_titlebar(window, empty_titlebar);
  // Still the name the taskbar and window switcher show.
  gtk_window_set_title(window, "Periscope");

  gtk_window_set_default_size(window, 1280, 800);
  // Below this the host list and a session toolbar stop fitting.
  gtk_widget_set_size_request(GTK_WIDGET(window), 360, 480);

  // The window icon ships beside the binary, in the bundle's data directory.
  // When installed with a desktop entry, the themed icon of the same name
  // takes over.
  gtk_window_set_default_icon_name(APPLICATION_ID);
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe != nullptr) {
    g_autofree gchar* dir = g_path_get_dirname(exe);
    g_autofree gchar* icon =
        g_build_filename(dir, "data", "app_icon.png", nullptr);
    gtk_window_set_icon_from_file(window, icon, nullptr);
  }

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // The dark canvas color, so the window does not flash black then change.
  gdk_rgba_parse(&background_color, "#16181C");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  // Files dropped from a file manager arrive as file URIs. desktop_drop asks
  // for the XDG portal's transfer key first, which only a sandboxed app
  // (Flatpak) can redeem: outside one, KDE refuses it ("Invalid transfer")
  // and the drop arrives empty. So outside a sandbox, URIs only.
  if (g_getenv("FLATPAK_ID") == nullptr) {
    GtkTargetList* targets = gtk_target_list_new(nullptr, 0);
    gtk_target_list_add_uri_targets(targets, 0);
    gtk_drag_dest_set_target_list(GTK_WIDGET(view), targets);
    gtk_target_list_unref(targets);
  }

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->links = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "app.periscope/links", FL_METHOD_CODEC(codec));

  self->keyboard = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "app.periscope/keyboard", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->keyboard, keyboard_method_cb,
                                            self, nullptr);
  self->clipboard = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "app.periscope/clipboard", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->clipboard,
                                            clipboard_method_cb, self, nullptr);
  g_signal_connect(gtk_clipboard_get(GDK_SELECTION_CLIPBOARD), "owner-change",
                   G_CALLBACK(clipboard_owner_change_cb), nullptr);
  self->monitors = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "app.periscope/monitors", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->monitors, monitors_method_cb,
                                            self, nullptr);
  self->mouse = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "app.periscope/mouse", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->mouse, mouse_method_cb, self, nullptr);
  self->window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "app.periscope/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->window_channel,
                                            window_method_cb, self, nullptr);
  g_signal_connect(window, "focus-in-event", G_CALLBACK(focus_in_cb), self);
  g_signal_connect(window, "focus-out-event", G_CALLBACK(focus_out_cb), self);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::command_line. Runs in the first instance, for its
// own launch and for every later one (which then exits): Periscope keeps one
// window, and a link opened while it runs goes to that window.
static gint my_application_command_line(GApplication* application,
                                        GApplicationCommandLine* command_line) {
  MyApplication* self = MY_APPLICATION(application);
  gint argc = 0;
  g_auto(GStrv) argv = g_application_command_line_get_arguments(command_line,
                                                                &argc);
  if (self->window == nullptr) {
    // Strip out the first argument as it is the binary name.
    self->dart_entrypoint_arguments =
        g_strdupv(argc > 0 ? argv + 1 : argv);
  } else if (self->links != nullptr) {
    for (gint i = 1; i < argc; i++) {
      g_autoptr(FlValue) arg = fl_value_new_string(argv[i]);
      fl_method_channel_invoke_method(self->links, "open", arg, nullptr,
                                      nullptr, nullptr);
    }
  }
  g_application_activate(application);
  return 0;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->links);
  g_clear_object(&self->keyboard);
  g_clear_object(&self->clipboard);
  g_clear_object(&self->monitors);
  release_mouse(self, FALSE);
  g_clear_object(&self->mouse);
  g_clear_object(&self->window_channel);
  g_clear_pointer(&self->wl_constraints, zwp_pointer_constraints_v1_destroy);
  g_clear_pointer(&self->wl_relative_manager, zwp_relative_pointer_manager_v1_destroy);
  g_clear_pointer(&self->wl_seat, wl_seat_destroy);
  if (self->raw_watch != 0) {
    g_source_remove(self->raw_watch);
    self->raw_watch = 0;
  }
  if (self->raw_display != nullptr) {
    XCloseDisplay(self->raw_display);
    self->raw_display = nullptr;
  }
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->command_line = my_application_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->window = nullptr;
  self->links = nullptr;
  self->keyboard = nullptr;
  self->clipboard = nullptr;
  self->monitors = nullptr;
  self->window_channel = nullptr;
  self->spanned = FALSE;
  self->floating = FALSE;
  self->capture_wanted = FALSE;
  self->captured = FALSE;
}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_HANDLES_COMMAND_LINE,
                                     nullptr));
}
