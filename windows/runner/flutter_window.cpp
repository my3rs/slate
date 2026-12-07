#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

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
  SetupWindowChannel();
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

void FlutterWindow::OnDestroy() {
  window_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::SetupWindowChannel() {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "slate/window",
          &flutter::StandardMethodCodec::GetInstance());

  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HWND hwnd = GetHandle();
        if (!hwnd) {
          result->Success();
          return;
        }
        const std::string& method = call.method_name();
        if (method == "startDragging") {
          ReleaseCapture();
          SendMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          // Windows' modal move loop consumes WM_LBUTTONUP when the user
          // releases the mouse button. Post a synthetic WM_LBUTTONUP to the
          // Flutter child view so the engine's pointer state does not stay
          // stuck as pressed after window dragging finishes.
          const int primary_vk =
              GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON;
          if (flutter_controller_ && flutter_controller_->view() &&
              (GetAsyncKeyState(primary_vk) & 0x8000) == 0) {
            HWND flutter_hwnd = flutter_controller_->view()->GetNativeWindow();
            POINT pt{};
            GetCursorPos(&pt);
            ScreenToClient(flutter_hwnd, &pt);
            PostMessage(flutter_hwnd, WM_LBUTTONUP, 0, MAKELPARAM(pt.x, pt.y));
          }
          result->Success();
        } else if (method == "handleTitleBarDoubleClick" ||
                   method == "toggleMaximize") {
          ShowWindow(hwnd, IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
          result->Success();
        } else if (method == "minimize") {
          ShowWindow(hwnd, SW_MINIMIZE);
          result->Success();
        } else if (method == "close") {
          PostMessage(hwnd, WM_CLOSE, 0, 0);
          result->Success();
        } else if (method == "getWindowState") {
          result->Success(flutter::EncodableValue(CurrentWindowState()));
        } else {
          result->NotImplemented();
        }
      });
}

flutter::EncodableMap FlutterWindow::CurrentWindowState() const {
  HWND hwnd = const_cast<FlutterWindow*>(this)->GetHandle();
  const bool maximized = hwnd ? (IsZoomed(hwnd) != FALSE) : false;
  return flutter::EncodableMap{
      {flutter::EncodableValue("isFullScreen"),
       flutter::EncodableValue(false)},
      {flutter::EncodableValue("isMaximized"),
       flutter::EncodableValue(maximized)},
  };
}

void FlutterWindow::NotifyWindowStateChanged() {
  if (!window_channel_) return;
  window_channel_->InvokeMethod(
      "onWindowStateChanged",
      std::make_unique<flutter::EncodableValue>(CurrentWindowState()));
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_SIZE: {
      const bool maximized = IsZoomed(hwnd) != FALSE;
      if (maximized != last_maximized_) {
        last_maximized_ = maximized;
        NotifyWindowStateChanged();
      }
      break;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
