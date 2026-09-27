#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <libsecret/secret.h>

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
  // Reads what Periscope kept under the app ID it had before; see
  // legacy_secrets_cb.
  FlMethodChannel* legacy;
  // Files on the system clipboard (copied in Dolphin, say), for a remote
  // desktop to paste; see lib/core/platform/clipboard_files.dart.
  FlMethodChannel* clipboard;
  gboolean capture_wanted;
  gboolean captured;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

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
}

static void ungrab_keyboard(MyApplication* self) {
  if (!self->captured || self->window == nullptr) return;
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(self->window));
  if (window != nullptr) {
    gdk_seat_ungrab(
        gdk_display_get_default_seat(gdk_window_get_display(window)));
  }
  self->captured = FALSE;
}

static gboolean focus_in_cb(GtkWidget*, GdkEvent*, MyApplication* self) {
  grab_keyboard(self);
  return FALSE;
}

static gboolean focus_out_cb(GtkWidget*, GdkEvent*, MyApplication* self) {
  ungrab_keyboard(self);
  return FALSE;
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

// The keychain item flutter_secure_storage kept for Periscope while its app ID
// was app.periscope.periscope (Flutter's default), as its JSON text, or null.
// Dart copies the values into the store under the current ID
// (lib/core/platform/legacy_app_id.dart); the old item is only read, never
// changed. Found by its account alone: the plugin's schema name is not
// reliable enough to match on.
static void legacy_method_cb(FlMethodChannel* channel,
                             FlMethodCall* method_call, gpointer) {
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(fl_method_call_get_name(method_call), "secrets") == 0) {
    static const SecretSchema schema = {
        "app.periscope.legacy",
        SECRET_SCHEMA_DONT_MATCH_NAME,
        {{"account", SECRET_SCHEMA_ATTRIBUTE_STRING},
         {nullptr, SECRET_SCHEMA_ATTRIBUTE_STRING}},
        0, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr};
    g_autoptr(GError) error = nullptr;
    gchar* secret = secret_password_lookup_sync(
        &schema, nullptr, &error, "account",
        "app.periscope.periscope.secureStorage", nullptr);
    g_autoptr(FlValue) result = secret == nullptr
                                    ? fl_value_new_null()
                                    : fl_value_new_string(secret);
    if (secret != nullptr) secret_password_free(secret);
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

// "files": the paths of the files on the clipboard, empty when there are
// none (text, an image, nothing). Asynchronous: the clipboard's owner, often
// another app, answers in its own time.
// "put": copies the given paths, for pasting in a file manager.
static void clipboard_method_cb(FlMethodChannel*, FlMethodCall* method_call,
                                gpointer) {
  const gchar* method = fl_method_call_get_name(method_call);
  if (g_strcmp0(method, "files") == 0) {
    GtkClipboard* clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
    gtk_clipboard_request_uris(clipboard, clipboard_uris_cb,
                               g_object_ref(method_call));
    return;
  }
  g_autoptr(FlMethodResponse) response = nullptr;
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
  gdk_rgba_parse(&background_color, "#090C11");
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
  self->legacy = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "app.periscope/legacy", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->legacy, legacy_method_cb,
                                            self, nullptr);
  self->clipboard = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "app.periscope/clipboard", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->clipboard,
                                            clipboard_method_cb, self, nullptr);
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
  g_clear_object(&self->legacy);
  g_clear_object(&self->clipboard);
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
  self->legacy = nullptr;
  self->clipboard = nullptr;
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
