#include "file_drop_target.h"

#include <shellapi.h>

#include <utility>

#include "utils.h"

FileDropTarget::FileDropTarget(Send send) : send_(std::move(send)) {}

HRESULT STDMETHODCALLTYPE FileDropTarget::QueryInterface(REFIID riid,
                                                         void** object) {
  if (object == nullptr) {
    return E_POINTER;
  }
  if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_IDropTarget)) {
    *object = static_cast<IDropTarget*>(this);
    AddRef();
    return S_OK;
  }
  *object = nullptr;
  return E_NOINTERFACE;
}

ULONG STDMETHODCALLTYPE FileDropTarget::AddRef() {
  return static_cast<ULONG>(InterlockedIncrement(&refs_));
}

ULONG STDMETHODCALLTYPE FileDropTarget::Release() {
  const LONG left = InterlockedDecrement(&refs_);
  if (left == 0) {
    delete this;
  }
  return static_cast<ULONG>(left);
}

HRESULT STDMETHODCALLTYPE FileDropTarget::DragEnter(IDataObject* data,
                                                    DWORD /*keys*/,
                                                    POINTL /*point*/,
                                                    DWORD* effect) {
  const std::vector<std::string> paths = PathsOf(data);
  over_ = !paths.empty();
  if (effect != nullptr) {
    *effect = over_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
  }
  if (over_ && send_) {
    send_("dragEntered", paths);
  }
  return S_OK;
}

HRESULT STDMETHODCALLTYPE FileDropTarget::DragOver(DWORD /*keys*/,
                                                   POINTL /*point*/,
                                                   DWORD* effect) {
  if (effect != nullptr) {
    *effect = over_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
  }
  return S_OK;
}

HRESULT STDMETHODCALLTYPE FileDropTarget::DragLeave() {
  if (over_ && send_) {
    send_("dragExited", std::vector<std::string>());
  }
  over_ = false;
  return S_OK;
}

HRESULT STDMETHODCALLTYPE FileDropTarget::Drop(IDataObject* data,
                                               DWORD /*keys*/,
                                               POINTL /*point*/,
                                               DWORD* effect) {
  const std::vector<std::string> paths = PathsOf(data);
  over_ = false;
  if (effect != nullptr) {
    *effect = paths.empty() ? DROPEFFECT_NONE : DROPEFFECT_COPY;
  }
  if (send_) {
    // The app hears that the files left the window, even when the drop
    // held none it can take.
    send_(paths.empty() ? "dragExited" : "filesDropped", paths);
  }
  return S_OK;
}

void FileDropTarget::Detach() {
  send_ = nullptr;
  over_ = false;
}

std::vector<std::string> FileDropTarget::PathsOf(IDataObject* data) {
  std::vector<std::string> paths;
  if (data == nullptr) {
    return paths;
  }
  FORMATETC format = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
  STGMEDIUM medium = {};
  if (FAILED(data->GetData(&format, &medium))) {
    return paths;
  }
  HDROP drop = static_cast<HDROP>(GlobalLock(medium.hGlobal));
  if (drop != nullptr) {
    const UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
    for (UINT i = 0; i < count; ++i) {
      // The length excludes the closing null, which the buffer needs.
      const UINT length = DragQueryFileW(drop, i, nullptr, 0);
      std::wstring path(static_cast<size_t>(length) + 1, L'\0');
      DragQueryFileW(drop, i, path.data(), length + 1);
      // A path that cannot be read is still counted, as an empty one, so
      // that the app sees how many things were dropped.
      paths.push_back(Utf8FromUtf16(path.c_str()));
    }
    GlobalUnlock(medium.hGlobal);
  }
  ReleaseStgMedium(&medium);
  return paths;
}
