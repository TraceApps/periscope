#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <set>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // WM_COPYDATA's tag for a link handed over by a second launch.
  static constexpr ULONG_PTR kLinkMessage = 0x50455249;  // "PERI"

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Links (ssh://, vnc://, rdp://) from later launches, for Dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> links_;

  // System keys (Alt+Tab, the Windows key) for a remote desktop session; see
  // lib/core/platform/system_key_capture.dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> keyboard_;

  // Files on the system clipboard, for a remote desktop to paste.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> clipboard_;
  flutter::EncodableList ClipboardFiles();
  flutter::EncodableValue ClipboardImage();
  bool PutClipboardImage(const flutter::EncodableMap& args);

  // One remote desktop across every monitor; see
  // lib/core/platform/monitor_span.dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> monitors_;
  flutter::EncodableList Monitors();
  void Span(int x, int y, int width, int height);
  void Unspan();
  // Picture-in-picture: small, borderless and on top in the corner.
  void Float(int width, int height);
  void Unfloat();
  // How the window was before it spanned or floated, to put it back.
  bool spanned_ = false;
  bool floating_ = false;
  LONG_PTR saved_style_ = 0;
  WINDOWPLACEMENT saved_placement_ = {sizeof(WINDOWPLACEMENT)};

  // Takes or gives back the system keys.
  void CaptureSystemKeys(bool on);

  // Whether a low-level keyboard event is one Windows would act on itself,
  // and if so, hands it to Dart instead. Returns whether it was taken.
  bool TakeKey(WPARAM message, const KBDLLHOOKSTRUCT& key);

  static LRESULT CALLBACK KeyboardHook(int code, WPARAM wparam, LPARAM lparam);

  // The window whose hook is installed: one at a time.
  static FlutterWindow* capturing_;
  HHOOK hook_ = nullptr;

  // Keys taken while pressed: their release is taken too, even after the
  // capture ends, so the remote never keeps a key held down.
  std::set<DWORD> taken_down_;

  // The mouse captured for games (Capture Mouse): its raw movement, buttons
  // and wheel to Dart, the pointer held in the window and hidden, as
  // Android's pointer capture does; see remote_session_screen.dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> mouse_;
  bool CaptureMouse();
  // Gives it back; [tell]: Dart hears it ("released"), when it wasn't Dart
  // that asked.
  void ReleaseMouse(bool tell);
  void ClipToWindow();
  void OnRawMouse(LPARAM lparam);
  void FlushMouse();
  bool mouse_captured_ = false;
  bool mouse_flush_posted_ = false;
  double mouse_dx_ = 0;
  double mouse_dy_ = 0;
  int mouse_buttons_ = 0;
  // A device that reports places, not movement (a VM's tablet, a remote
  // session): its movement is the change since the last.
  bool mouse_place_seen_ = false;
  LONG mouse_last_x_ = 0;
  LONG mouse_last_y_ = 0;
  // Moves gathered into one per turn of the message loop.
  static constexpr UINT kFlushMouse = WM_APP + 0x50;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
