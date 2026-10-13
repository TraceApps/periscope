#include "flutter_window.h"

#include <shellapi.h>

#include <optional>

#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <string>
#include <utility>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow* FlutterWindow::capturing_ = nullptr;

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() { CaptureSystemKeys(false); }

namespace {

// The keys Windows keeps for itself, by the names Dart knows them by
// (Flutter's PhysicalKeyboardKey debug names, in camel case).
const char* SystemKeyName(DWORD vk) {
  switch (vk) {
    case VK_LWIN:
      return "metaLeft";
    case VK_RWIN:
      return "metaRight";
    case VK_TAB:
      return "tab";
    case VK_ESCAPE:
      return "escape";
    case VK_SPACE:
      return "space";
    case VK_F4:
      return "f4";
    default:
      return nullptr;
  }
}

bool Held(int vk) { return (GetAsyncKeyState(vk) & 0x8000) != 0; }

}  // namespace

void FlutterWindow::CaptureSystemKeys(bool on) {
  if (on) {
    if (hook_ != nullptr) return;
    // One window at a time: a second one takes over.
    if (capturing_ != nullptr && capturing_ != this) {
      capturing_->CaptureSystemKeys(false);
    }
    hook_ = SetWindowsHookEx(WH_KEYBOARD_LL, KeyboardHook,
                             GetModuleHandle(nullptr), 0);
    if (hook_ != nullptr) capturing_ = this;
    return;
  }
  if (hook_ != nullptr) {
    UnhookWindowsHookEx(hook_);
    hook_ = nullptr;
  }
  if (capturing_ == this) capturing_ = nullptr;
  // Whatever is still held on the remote is let go of there.
  if (keyboard_) {
    for (DWORD vk : taken_down_) {
      const char* name = SystemKeyName(vk);
      if (name == nullptr) continue;
      keyboard_->InvokeMethod(
          "key", std::make_unique<flutter::EncodableValue>(
                     flutter::EncodableMap{
                         {flutter::EncodableValue("key"),
                          flutter::EncodableValue(name)},
                         {flutter::EncodableValue("down"),
                          flutter::EncodableValue(false)},
                     }));
    }
  }
  taken_down_.clear();
}

bool FlutterWindow::TakeKey(WPARAM message, const KBDLLHOOKSTRUCT& key) {
  const bool down = message == WM_KEYDOWN || message == WM_SYSKEYDOWN;
  const char* name = SystemKeyName(key.vkCode);
  if (name == nullptr || !keyboard_) return false;

  if (!down) {
    // Released: taken if its press was.
    if (taken_down_.erase(key.vkCode) == 0) return false;
  } else {
    // Only while this window has the keyboard.
    if (GetForegroundWindow() != GetHandle()) return false;
    const bool alt = (key.flags & LLKHF_ALTDOWN) != 0;
    const bool ctrl = Held(VK_CONTROL);
    bool system = false;
    switch (key.vkCode) {
      case VK_LWIN:
      case VK_RWIN:
        system = true;  // Start, and every Windows-key shortcut.
        break;
      case VK_TAB:
        system = alt;  // Alt+Tab.
        break;
      case VK_ESCAPE:
        system = alt || ctrl;  // Alt+Esc, Ctrl+Esc, Ctrl+Shift+Esc.
        break;
      case VK_SPACE:
        system = alt;  // The window menu.
        break;
      case VK_F4:
        system = alt;  // Closing this window.
        break;
    }
    if (!system) return false;
    taken_down_.insert(key.vkCode);
  }

  keyboard_->InvokeMethod(
      "key", std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
                 {flutter::EncodableValue("key"), flutter::EncodableValue(name)},
                 {flutter::EncodableValue("down"),
                  flutter::EncodableValue(down)},
             }));
  return true;
}

// Runs on this thread's message loop, for every key pressed anywhere while
// installed; it has to be quick, and passes on anything it doesn't take.
LRESULT CALLBACK FlutterWindow::KeyboardHook(int code, WPARAM wparam,
                                             LPARAM lparam) {
  if (code == HC_ACTION && capturing_ != nullptr) {
    const auto* key = reinterpret_cast<const KBDLLHOOKSTRUCT*>(lparam);
    // Keys typed by software (including a remote session's own injection)
    // are left alone.
    if ((key->flags & LLKHF_INJECTED) == 0 &&
        capturing_->TakeKey(wparam, *key)) {
      return 1;
    }
  }
  return CallNextHookEx(nullptr, code, wparam, lparam);
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  links_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "app.periscope/links",
      &flutter::StandardMethodCodec::GetInstance());
  clipboard_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "app.periscope/clipboard",
      &flutter::StandardMethodCodec::GetInstance());
  clipboard_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& name = call.method_name();
        if (name == "files") {
          result->Success(flutter::EncodableValue(ClipboardFiles()));
        } else if (name == "stamp") {
          // Counts every copy, anywhere: a picture is read only when it moved.
          result->Success(flutter::EncodableValue(
              static_cast<int64_t>(GetClipboardSequenceNumber())));
        } else if (name == "image") {
          result->Success(ClipboardImage());
        } else if (name == "putImage") {
          const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
          result->Success(flutter::EncodableValue(
              args != nullptr && PutClipboardImage(*args)));
        } else {
          result->NotImplemented();
        }
      });
  keyboard_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "app.periscope/keyboard",
      &flutter::StandardMethodCodec::GetInstance());
  keyboard_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "capture") {
          result->NotImplemented();
          return;
        }
        const auto* on = std::get_if<bool>(call.arguments());
        CaptureSystemKeys(on != nullptr && *on);
        result->Success(flutter::EncodableValue(hook_ != nullptr));
      });
  mouse_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "app.periscope/mouse",
      &flutter::StandardMethodCodec::GetInstance());
  mouse_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "capture") {
          result->NotImplemented();
          return;
        }
        const auto* on = std::get_if<bool>(call.arguments());
        if (on != nullptr && *on) {
          result->Success(flutter::EncodableValue(CaptureMouse()));
        } else {
          ReleaseMouse(false);
          result->Success(flutter::EncodableValue(false));
        }
      });
  monitors_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "app.periscope/monitors",
      &flutter::StandardMethodCodec::GetInstance());
  monitors_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& name = call.method_name();
        if (name == "method") {
          result->Success(flutter::EncodableValue(std::string("win32")));
        } else if (name == "list") {
          result->Success(flutter::EncodableValue(Monitors()));
        } else if (name == "span") {
          const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
          auto get = [args](const char* key) -> int {
            if (args == nullptr) return 0;
            auto it = args->find(flutter::EncodableValue(std::string(key)));
            if (it == args->end()) return 0;
            if (const auto* v = std::get_if<int32_t>(&it->second)) return *v;
            if (const auto* v = std::get_if<int64_t>(&it->second)) {
              return static_cast<int>(*v);
            }
            return 0;
          };
          Span(get("x"), get("y"), get("width"), get("height"));
          result->Success();
        } else if (name == "unspan") {
          Unspan();
          result->Success();
        } else if (name == "float") {
          const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
          auto get = [args](const char* key) -> int {
            if (args == nullptr) return 0;
            auto it = args->find(flutter::EncodableValue(std::string(key)));
            if (it == args->end()) return 0;
            if (const auto* v = std::get_if<int32_t>(&it->second)) return *v;
            if (const auto* v = std::get_if<int64_t>(&it->second)) {
              return static_cast<int>(*v);
            }
            return 0;
          };
          Float(get("width"), get("height"));
          result->Success();
        } else if (name == "unfloat") {
          Unfloat();
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

// The picture on the clipboard: {"png": bytes} when an app copied one as PNG
// (browsers, the Snipping Tool), else {"dib": bytes} (a device-independent
// bitmap, for the Dart side to make a PNG of); null when there's none.
flutter::EncodableValue FlutterWindow::ClipboardImage() {
  const UINT png = RegisterClipboardFormatW(L"PNG");
  const bool has_png = IsClipboardFormatAvailable(png);
  if ((!has_png && !IsClipboardFormatAvailable(CF_DIB)) ||
      !OpenClipboard(GetHandle())) {
    return flutter::EncodableValue();
  }
  const UINT format = has_png ? png : CF_DIB;
  flutter::EncodableValue result;
  HANDLE data = GetClipboardData(format);
  const auto* bytes =
      data == nullptr ? nullptr : static_cast<const uint8_t*>(GlobalLock(data));
  if (bytes != nullptr) {
    std::vector<uint8_t> copy(bytes, bytes + GlobalSize(data));
    GlobalUnlock(data);
    flutter::EncodableMap map;
    map[flutter::EncodableValue(std::string(has_png ? "png" : "dib"))] =
        flutter::EncodableValue(copy);
    result = flutter::EncodableValue(map);
  }
  CloseClipboard();
  return result;
}

// Copies a picture: as PNG, and as a bitmap for the apps that only take
// those ({"png": bytes, "dib": bytes}, the Dart side making both).
bool FlutterWindow::PutClipboardImage(const flutter::EncodableMap& args) {
  auto bytes_of = [&args](const char* key) -> const std::vector<uint8_t>* {
    auto it = args.find(flutter::EncodableValue(std::string(key)));
    return it == args.end() ? nullptr
                            : std::get_if<std::vector<uint8_t>>(&it->second);
  };
  const auto* png = bytes_of("png");
  const auto* dib = bytes_of("dib");
  if ((png == nullptr && dib == nullptr) || !OpenClipboard(GetHandle())) {
    return false;
  }
  EmptyClipboard();
  auto put = [](UINT format, const std::vector<uint8_t>& data) {
    HGLOBAL global = GlobalAlloc(GMEM_MOVEABLE, data.size());
    if (global == nullptr) return;
    void* to = GlobalLock(global);
    if (to == nullptr) {
      GlobalFree(global);
      return;
    }
    memcpy(to, data.data(), data.size());
    GlobalUnlock(global);
    // The clipboard owns it now; freed only if it wasn't taken.
    if (SetClipboardData(format, global) == nullptr) GlobalFree(global);
  };
  if (png != nullptr) put(RegisterClipboardFormatW(L"PNG"), *png);
  if (dib != nullptr) put(CF_DIB, *dib);
  CloseClipboard();
  return true;
}

// The paths of the files on the clipboard (copied in Explorer, say), as UTF-8;
// empty when there are none.
flutter::EncodableList FlutterWindow::ClipboardFiles() {
  flutter::EncodableList paths;
  if (!IsClipboardFormatAvailable(CF_HDROP) || !OpenClipboard(GetHandle())) {
    return paths;
  }
  HANDLE data = GetClipboardData(CF_HDROP);
  auto* drop = data == nullptr ? nullptr : static_cast<HDROP>(GlobalLock(data));
  if (drop != nullptr) {
    const UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
    for (UINT i = 0; i < count; i++) {
      const UINT length = DragQueryFileW(drop, i, nullptr, 0);
      std::wstring path(length, L'\0');
      DragQueryFileW(drop, i, path.data(), length + 1);
      const int bytes = WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1,
                                            nullptr, 0, nullptr, nullptr);
      if (bytes <= 1) continue;
      std::string utf8(bytes - 1, '\0');
      WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1, utf8.data(), bytes,
                          nullptr, nullptr);
      paths.push_back(flutter::EncodableValue(utf8));
    }
    GlobalUnlock(data);
  }
  CloseClipboard();
  return paths;
}

// Each monitor in physical pixels on the desktop (the runner is per-monitor
// DPI aware), with its scale and whether it's the primary one.
flutter::EncodableList FlutterWindow::Monitors() {
  flutter::EncodableList list;
  EnumDisplayMonitors(
      nullptr, nullptr,
      [](HMONITOR monitor, HDC, LPRECT, LPARAM data) -> BOOL {
        auto* list = reinterpret_cast<flutter::EncodableList*>(data);
        MONITORINFO info = {sizeof(MONITORINFO)};
        if (!GetMonitorInfo(monitor, &info)) return TRUE;
        const RECT& r = info.rcMonitor;
        flutter::EncodableMap entry;
        entry[flutter::EncodableValue("x")] = flutter::EncodableValue(
            static_cast<int32_t>(r.left));
        entry[flutter::EncodableValue("y")] = flutter::EncodableValue(
            static_cast<int32_t>(r.top));
        entry[flutter::EncodableValue("width")] = flutter::EncodableValue(
            static_cast<int32_t>(r.right - r.left));
        entry[flutter::EncodableValue("height")] = flutter::EncodableValue(
            static_cast<int32_t>(r.bottom - r.top));
        entry[flutter::EncodableValue("scale")] = flutter::EncodableValue(
            FlutterDesktopGetDpiForMonitor(monitor) / 96.0);
        entry[flutter::EncodableValue("primary")] = flutter::EncodableValue(
            (info.dwFlags & MONITORINFOF_PRIMARY) != 0);
        list->push_back(flutter::EncodableValue(entry));
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&list));
  return list;
}

// Spreads the window over x, y, width and height (physical pixels), with no
// frame, as Windows' own Remote Desktop client does across monitors.
void FlutterWindow::Span(int x, int y, int width, int height) {
  HWND window = GetHandle();
  if (!spanned_) {
    saved_style_ = GetWindowLongPtr(window, GWL_STYLE);
    saved_placement_.length = sizeof(WINDOWPLACEMENT);
    GetWindowPlacement(window, &saved_placement_);
  }
  spanned_ = true;
  SetWindowLongPtr(window, GWL_STYLE,
                   (saved_style_ & ~(WS_CAPTION | WS_THICKFRAME |
                                     WS_MAXIMIZE | WS_MINIMIZE)) |
                       WS_POPUP);
  SetWindowPos(window, HWND_TOP, x, y, width, height,
               SWP_FRAMECHANGED | SWP_SHOWWINDOW);
}

// Back as it was: its frame, place and size, maximized if it was.
void FlutterWindow::Unspan() {
  if (!spanned_) return;
  spanned_ = false;
  HWND window = GetHandle();
  SetWindowLongPtr(window, GWL_STYLE, saved_style_);
  SetWindowPlacement(window, &saved_placement_);
  SetWindowPos(window, nullptr, 0, 0, 0, 0,
               SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                   SWP_NOACTIVATE);
}

// Shrinks the window to width by height (logical pixels, scaled to its
// monitor), borderless but resizable, on top of the others, in the bottom
// right corner of its monitor's work area: picture-in-picture for a session.
void FlutterWindow::Float(int width, int height) {
  if (spanned_ || floating_) return;
  HWND window = GetHandle();
  saved_style_ = GetWindowLongPtr(window, GWL_STYLE);
  saved_placement_.length = sizeof(WINDOWPLACEMENT);
  GetWindowPlacement(window, &saved_placement_);
  floating_ = true;
  HMONITOR monitor = MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST);
  MONITORINFO info = {sizeof(MONITORINFO)};
  GetMonitorInfo(monitor, &info);
  const double scale = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
  const int w = static_cast<int>(width * scale);
  const int h = static_cast<int>(height * scale);
  const int margin = static_cast<int>(24 * scale);
  const RECT& area = info.rcWork;
  SetWindowLongPtr(window, GWL_STYLE,
                   (saved_style_ & ~(WS_CAPTION | WS_MAXIMIZE | WS_MINIMIZE)) |
                       WS_POPUP | WS_THICKFRAME);
  SetWindowPos(window, HWND_TOPMOST, area.right - w - margin,
               area.bottom - h - margin, w, h,
               SWP_FRAMECHANGED | SWP_SHOWWINDOW);
}

void FlutterWindow::Unfloat() {
  if (!floating_) return;
  floating_ = false;
  HWND window = GetHandle();
  SetWindowLongPtr(window, GWL_STYLE, saved_style_);
  SetWindowPlacement(window, &saved_placement_);
  SetWindowPos(window, HWND_NOTOPMOST, 0, 0, 0, 0,
               SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

void FlutterWindow::OnDestroy() {
  CaptureSystemKeys(false);
  ReleaseMouse(false);
  mouse_ = nullptr;
  monitors_ = nullptr;
  clipboard_ = nullptr;
  keyboard_ = nullptr;
  links_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // The captured mouse first: its raw input, its moves sent once per turn,
  // and let go when the window is left.
  switch (message) {
    case WM_INPUT:
      if (mouse_captured_) OnRawMouse(lparam);
      break;
    case kFlushMouse:
      FlushMouse();
      return 0;
    case WM_ACTIVATE:
      if (LOWORD(wparam) == WA_INACTIVE) ReleaseMouse(true);
      break;
    case WM_SIZE:
    case WM_MOVE:
      if (mouse_captured_) ClipToWindow();
      break;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_COPYDATA: {
      const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
      if (data != nullptr && data->dwData == kLinkMessage && links_) {
        std::string arg(static_cast<const char*>(data->lpData), data->cbData);
        links_->InvokeMethod(
            "open", std::make_unique<flutter::EncodableValue>(arg));
        return TRUE;
      }
      break;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

bool FlutterWindow::CaptureMouse() {
  if (mouse_captured_) return true;
  // The mouse's own movement, unaccelerated, whatever the pointer does.
  RAWINPUTDEVICE device = {};
  device.usUsagePage = 0x01;  // generic desktop
  device.usUsage = 0x02;      // mouse
  device.dwFlags = 0;
  device.hwndTarget = GetHandle();
  if (!RegisterRawInputDevices(&device, 1, sizeof(device))) return false;
  mouse_captured_ = true;
  mouse_dx_ = mouse_dy_ = 0;
  mouse_buttons_ = 0;
  mouse_place_seen_ = false;
  ClipToWindow();
  ShowCursor(FALSE);
  return true;
}

void FlutterWindow::ReleaseMouse(bool tell) {
  if (!mouse_captured_) return;
  FlushMouse();
  mouse_captured_ = false;
  RAWINPUTDEVICE device = {};
  device.usUsagePage = 0x01;
  device.usUsage = 0x02;
  device.dwFlags = RIDEV_REMOVE;
  device.hwndTarget = nullptr;
  RegisterRawInputDevices(&device, 1, sizeof(device));
  ClipCursor(nullptr);
  ShowCursor(TRUE);
  // Nothing left held at the computer.
  if (mouse_buttons_ != 0 && mouse_) {
    mouse_buttons_ = 0;
    mouse_->InvokeMethod("buttons", std::make_unique<flutter::EncodableValue>(0));
  }
  if (tell && mouse_) mouse_->InvokeMethod("released", nullptr);
}

void FlutterWindow::ClipToWindow() {
  RECT area;
  if (!GetClientRect(GetHandle(), &area)) return;
  MapWindowPoints(GetHandle(), nullptr, reinterpret_cast<POINT*>(&area), 2);
  ClipCursor(&area);
}

void FlutterWindow::OnRawMouse(LPARAM lparam) {
  RAWINPUT raw;
  UINT size = sizeof(raw);
  if (GetRawInputData(reinterpret_cast<HRAWINPUT>(lparam), RID_INPUT, &raw,
                      &size, sizeof(RAWINPUTHEADER)) == static_cast<UINT>(-1) ||
      raw.header.dwType != RIM_TYPEMOUSE) {
    return;
  }
  const RAWMOUSE& m = raw.data.mouse;
  // The clip can be lost to Windows (Ctrl+Alt+Del, a display change, a
  // secure desktop) while the window stays in front: held again.
  // Compared as Windows keeps it, held to the screens (a window reaching
  // past them is clipped to what's on them), or it would be set again on
  // every move.
  RECT clip, area, screens, wanted;
  if (GetClipCursor(&clip) && GetClientRect(GetHandle(), &area)) {
    MapWindowPoints(GetHandle(), nullptr, reinterpret_cast<POINT*>(&area), 2);
    const int left = GetSystemMetrics(SM_XVIRTUALSCREEN);
    const int top = GetSystemMetrics(SM_YVIRTUALSCREEN);
    SetRect(&screens, left, top, left + GetSystemMetrics(SM_CXVIRTUALSCREEN),
            top + GetSystemMetrics(SM_CYVIRTUALSCREEN));
    if (IntersectRect(&wanted, &area, &screens) && !EqualRect(&clip, &wanted)) {
      ClipCursor(&area);
    }
  }
  if (m.usFlags & MOUSE_MOVE_ABSOLUTE) {
    const bool desktop = (m.usFlags & MOUSE_VIRTUAL_DESKTOP) != 0;
    const LONG width = GetSystemMetrics(desktop ? SM_CXVIRTUALSCREEN : SM_CXSCREEN);
    const LONG height = GetSystemMetrics(desktop ? SM_CYVIRTUALSCREEN : SM_CYSCREEN);
    const LONG x = MulDiv(m.lLastX, width, 65535);
    const LONG y = MulDiv(m.lLastY, height, 65535);
    if (mouse_place_seen_) {
      mouse_dx_ += x - mouse_last_x_;
      mouse_dy_ += y - mouse_last_y_;
    }
    mouse_place_seen_ = true;
    mouse_last_x_ = x;
    mouse_last_y_ = y;
  } else {
    mouse_dx_ += m.lLastX;
    mouse_dy_ += m.lLastY;
  }
  // Windows' buttons as RFB's bits, as Android's: left, middle, right,
  // back, forward.
  int mask = mouse_buttons_;
  const USHORT flags = m.usButtonFlags;
  auto button = [&](USHORT down, USHORT up, int bit) {
    if (flags & down) mask |= bit;
    if (flags & up) mask &= ~bit;
  };
  // Raw input's buttons are where they are on the mouse: swapped for the
  // left-handed, as Windows swaps them everywhere else.
  const bool swapped = GetSystemMetrics(SM_SWAPBUTTON) != 0;
  button(RI_MOUSE_LEFT_BUTTON_DOWN, RI_MOUSE_LEFT_BUTTON_UP, swapped ? 4 : 1);
  button(RI_MOUSE_MIDDLE_BUTTON_DOWN, RI_MOUSE_MIDDLE_BUTTON_UP, 2);
  button(RI_MOUSE_RIGHT_BUTTON_DOWN, RI_MOUSE_RIGHT_BUTTON_UP, swapped ? 1 : 4);
  button(RI_MOUSE_BUTTON_4_DOWN, RI_MOUSE_BUTTON_4_UP, 1 << 7);
  button(RI_MOUSE_BUTTON_5_DOWN, RI_MOUSE_BUTTON_5_UP, 1 << 8);
  if (mask != mouse_buttons_) {
    // After the moves before it.
    FlushMouse();
    mouse_buttons_ = mask;
    mouse_->InvokeMethod("buttons", std::make_unique<flutter::EncodableValue>(mask));
  }
  // Notches, up and right positive, as Android's.
  if (flags & (RI_MOUSE_WHEEL | RI_MOUSE_HWHEEL)) {
    FlushMouse();
    const double notches = static_cast<SHORT>(m.usButtonData) / static_cast<double>(WHEEL_DELTA);
    const bool sideways = (flags & RI_MOUSE_HWHEEL) != 0;
    mouse_->InvokeMethod(
        "wheel", std::make_unique<flutter::EncodableValue>(flutter::EncodableList{
                     flutter::EncodableValue(sideways ? notches : 0.0),
                     flutter::EncodableValue(sideways ? 0.0 : notches)}));
  }
  if ((mouse_dx_ != 0 || mouse_dy_ != 0) && !mouse_flush_posted_) {
    mouse_flush_posted_ = true;
    PostMessage(GetHandle(), kFlushMouse, 0, 0);
  }
}

void FlutterWindow::FlushMouse() {
  mouse_flush_posted_ = false;
  if ((mouse_dx_ == 0 && mouse_dy_ == 0) || !mouse_) return;
  mouse_->InvokeMethod(
      "move", std::make_unique<flutter::EncodableValue>(flutter::EncodableList{
                  flutter::EncodableValue(mouse_dx_), flutter::EncodableValue(mouse_dy_)}));
  mouse_dx_ = mouse_dy_ = 0;
}
