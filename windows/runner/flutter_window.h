#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <windows.h>

#include <shellapi.h>

#include <memory>
#include <string>
#include <vector>

#include "file_drop_target.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // Lets files be dragged over and dropped on this window (program files,
  // and pictures and videos on the Slides page). Called for the ordinary
  // app window only, never for the stage window.
  void AcceptDroppedFiles();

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

  // Tells the app about its window: "dragEntered" and "filesDropped" with
  // a list of UTF-8 paths, and "dragExited" (lib/windows/file_drop.dart).
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;

  // Takes files dragged over the window and dropped on it, through OLE;
  // null where OLE could not take it, and the window then takes dropped
  // files the plain way (WM_DROPFILES), with nothing while they are
  // dragged.
  FileDropTarget* drop_target_ = nullptr;
  HWND drop_window_ = nullptr;
  bool ole_ready_ = false;

  // Sends |method| with |paths| to the app.
  void SendDrop(const char* method,
                const std::vector<std::string>& paths) noexcept;

  // Sends the paths in |drop| to the app and releases |drop|.
  void OnFilesDropped(HDROP drop) noexcept;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
