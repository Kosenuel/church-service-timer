#ifndef RUNNER_FILE_DROP_TARGET_H_
#define RUNNER_FILE_DROP_TARGET_H_

#include <windows.h>

#include <ole2.h>

#include <functional>
#include <string>
#include <vector>

// Takes files dragged over the app window and dropped on it (OLE's
// IDropTarget, part of Windows), so the app can show where they will go
// while they are dragged as well as take them when they are dropped. Only
// files are taken (a file list, CF_HDROP): text, links and the like are
// refused, and Windows shows the "no" cursor for them.
//
// It tells the app through |send|: "dragEntered" with the UTF-8 paths when
// files come over the window, "dragExited" when they leave it without
// being dropped, and "filesDropped" with the paths when they are dropped
// (lib/windows/file_drop.dart).
class FileDropTarget final : public IDropTarget {
 public:
  using Send = std::function<void(const char* method,
                                  const std::vector<std::string>& paths)>;

  explicit FileDropTarget(Send send);

  // IUnknown
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** object) override;
  ULONG STDMETHODCALLTYPE AddRef() override;
  ULONG STDMETHODCALLTYPE Release() override;

  // IDropTarget
  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data, DWORD keys,
                                      POINTL point, DWORD* effect) override;
  HRESULT STDMETHODCALLTYPE DragOver(DWORD keys, POINTL point,
                                     DWORD* effect) override;
  HRESULT STDMETHODCALLTYPE DragLeave() override;
  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data, DWORD keys, POINTL point,
                                 DWORD* effect) override;

  // Stops telling the app anything, before the window goes.
  void Detach();

 private:
  ~FileDropTarget() = default;

  // The UTF-8 paths of the files in |data|; empty when it holds none.
  static std::vector<std::string> PathsOf(IDataObject* data);

  LONG refs_ = 1;
  Send send_;

  // Whether files are over the window now.
  bool over_ = false;
};

#endif  // RUNNER_FILE_DROP_TARGET_H_
