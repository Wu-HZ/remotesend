#include "clipboard_sync_bridge.h"
#include "resource.h"
#include <windows.h>
#include <wincrypt.h>
#include <shlobj.h>
#include <shellapi.h>
#include <flutter/standard_method_codec.h>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
constexpr UINT_PTR kReceiptPopupTimerId = 1;
constexpr UINT kReceiptPopupDurationMs = 2000;
constexpr UINT kDefaultDpi = 96;
int ScaleForDpi(int value, UINT dpi) {
  return MulDiv(value, static_cast<int>(dpi), static_cast<int>(kDefaultDpi));
}
UINT GetMonitorDpi(HMONITOR monitor) {
  using GetDpiForMonitorFn = HRESULT(WINAPI*)(HMONITOR, int, UINT*, UINT*);
  HMODULE shcore = LoadLibraryW(L"shcore.dll");
  if (!shcore) return kDefaultDpi;
  auto get_dpi = reinterpret_cast<GetDpiForMonitorFn>(
      GetProcAddress(shcore, "GetDpiForMonitor"));
  UINT dpi_x = kDefaultDpi;
  UINT dpi_y = kDefaultDpi;
  const bool succeeded = get_dpi && SUCCEEDED(get_dpi(monitor, 0, &dpi_x, &dpi_y));
  FreeLibrary(shcore);
  return succeeded && dpi_x != 0 ? dpi_x : kDefaultDpi;
}
int PopupHeightForPreview(const std::wstring& preview, int width, UINT dpi) {
  const int body_width = width - ScaleForDpi(94, dpi);
  HDC dc = GetDC(nullptr);
  if (!dc) return ScaleForDpi(170, dpi);
  HFONT font = CreateFontW(ScaleForDpi(20, dpi), 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
                           DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
                           CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_DONTCARE,
                           L"Microsoft YaHei UI");
  if (!font) {
    ReleaseDC(nullptr, dc);
    return ScaleForDpi(170, dpi);
  }
  HGDIOBJ previous = SelectObject(dc, font);
  RECT text_rect{0, 0, body_width, 0};
  DrawTextW(dc, preview.c_str(), -1, &text_rect,
            DT_CALCRECT | DT_WORDBREAK | DT_NOPREFIX);
  if (previous) SelectObject(dc, previous);
  DeleteObject(font);
  ReleaseDC(nullptr, dc);

  const int minimum = ScaleForDpi(105, dpi);
  const int maximum = ScaleForDpi(170, dpi);
  const int desired = ScaleForDpi(52, dpi) +
                      (text_rect.bottom - text_rect.top) + ScaleForDpi(10, dpi);
  return desired < minimum ? minimum : (desired > maximum ? maximum : desired);
}
using V = flutter::EncodableValue;
using M = flutter::EncodableMap;
std::filesystem::path StorePath() {
  PWSTR folder = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, KF_FLAG_CREATE, nullptr, &folder))) throw std::runtime_error("store");
  std::filesystem::path path(folder);
  CoTaskMemFree(folder);
  return path / L"RemoteSend" / L"clipboard_sync.dpapi";
}
std::string Protect(const std::string& input, bool decrypt) {
  if (input.size() > 300000) throw std::runtime_error("limit");
  DATA_BLOB in{static_cast<DWORD>(input.size()), reinterpret_cast<BYTE*>(const_cast<char*>(input.data()))};
  DATA_BLOB out{};
  const BOOL ok = decrypt ? CryptUnprotectData(&in, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out)
                         : CryptProtectData(&in, L"RemoteSend clipboard sync", nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out);
  if (!ok) throw std::runtime_error("store");
  std::string result(reinterpret_cast<char*>(out.pbData), out.cbData);
  SecureZeroMemory(out.pbData, out.cbData); LocalFree(out.pbData);
  return result;
}
std::wstring Wide(const std::string& text) {
  const int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(), static_cast<int>(text.size()), nullptr, 0);
  if (length <= 0) throw std::runtime_error("text");
  std::wstring result(static_cast<size_t>(length), L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(), static_cast<int>(text.size()), result.data(), length);
  return result;
}
std::string Utf8(const wchar_t* text, size_t count) {
  const int length = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, text, static_cast<int>(count), nullptr, 0, nullptr, nullptr);
  if (length <= 0) throw std::runtime_error("text");
  std::string result(static_cast<size_t>(length), '\0');
  WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, text, static_cast<int>(count), result.data(), length, nullptr, nullptr);
  return result;
}
struct ClipboardLock {
  explicit ClipboardLock(HWND window) { if (!OpenClipboard(window)) throw std::runtime_error("clipboard"); }
  ~ClipboardLock() { CloseClipboard(); }
};
void WriteClipboard(HWND window, const std::string& text) {
  if (text.empty() || text.size() > 32768 || text.find('\0') != std::string::npos) throw std::runtime_error("text");
  const auto wide = Wide(text);
  HGLOBAL data = GlobalAlloc(GMEM_MOVEABLE, (wide.size() + 1) * sizeof(wchar_t));
  if (!data) throw std::runtime_error("clipboard");
  auto target = static_cast<wchar_t*>(GlobalLock(data));
  if (!target) { GlobalFree(data); throw std::runtime_error("clipboard"); }
  memcpy(target, wide.c_str(), (wide.size() + 1) * sizeof(wchar_t)); GlobalUnlock(data);
  try {
    ClipboardLock lock(window);
    if (!EmptyClipboard() || !SetClipboardData(CF_UNICODETEXT, data)) throw std::runtime_error("clipboard");
    data = nullptr; // ownership transferred to the OS
  } catch (...) { if (data) GlobalFree(data); throw; }
}
bool MarkedPrivate() {
  if (IsClipboardFormatAvailable(RegisterClipboardFormatW(L"ExcludeClipboardContentFromMonitorProcessing"))) return true;
  for (const auto* name : {L"CanIncludeInClipboardHistory", L"CanUploadToCloudClipboard"}) {
    HANDLE data = GetClipboardData(RegisterClipboardFormatW(name));
    if (data && GlobalSize(data) >= sizeof(DWORD)) {
      auto value = static_cast<const DWORD*>(GlobalLock(data));
      if (value) { const bool skip = *value == 0; GlobalUnlock(data); if (skip) return true; }
    }
  }
  return false;
}
V ReadClipboard(HWND window, DWORD own) {
  ClipboardLock lock(window);
  const bool internal = own != 0 && own == GetClipboardSequenceNumber();
  M meta{{V("kind"), V("unavailable")}, {V("internal"), V(internal)}};
  if (MarkedPrivate()) { meta[V("kind")] = V("sensitive"); return V(meta); }
  if (!IsClipboardFormatAvailable(CF_UNICODETEXT)) { meta[V("kind")] = V("non_text"); return V(meta); }
  HANDLE data = GetClipboardData(CF_UNICODETEXT);
  if (!data) return V(meta);
  const size_t capacity = GlobalSize(data) / sizeof(wchar_t);
  const auto* text = static_cast<const wchar_t*>(GlobalLock(data));
  if (!text) return V(meta);
  size_t count = 0; while (count < capacity && text[count]) ++count;
  std::string value;
  try { if (count > 0 && count <= 32768) value = Utf8(text, count); }
  catch (...) { GlobalUnlock(data); throw; }
  GlobalUnlock(data);
  if (count > 32768 || value.size() > 32768) { meta[V("kind")] = V("too_large"); return V(meta); }
  meta[V("kind")] = V(value.empty() ? "empty" : "text");
  meta[V("bytes")] = V(static_cast<int32_t>(value.size()));
  if (!value.empty()) meta[V("text")] = V(value);
  return V(meta);
}
} // namespace

ClipboardSyncBridge::ClipboardSyncBridge(flutter::BinaryMessenger* messenger, HWND window) : window_(window) {
  channel_ = std::make_unique<flutter::MethodChannel<V>>(messenger, "remote_send/clipboard_sync", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const flutter::MethodCall<V>& call, std::unique_ptr<flutter::MethodResult<V>> result) {
    try {
      const auto* args = call.arguments() ? std::get_if<M>(call.arguments()) : nullptr;
      auto text = [&]() -> std::string {
        if (!args) throw std::runtime_error("argument");
        const auto it = args->find(V("value"));
        if (it == args->end() || !std::holds_alternative<std::string>(it->second)) throw std::runtime_error("argument");
        return std::get<std::string>(it->second);
      };
      const auto& method = call.method_name();
      if (method == "load") {
        const auto path = StorePath();
        if (!std::filesystem::exists(path)) { result->Success(); return; }
        if (std::filesystem::file_size(path) > 300000) throw std::runtime_error("limit");
        std::ifstream file(path, std::ios::binary);
        if (!file) throw std::runtime_error("store");
        const std::string cipher((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
        result->Success(V(Protect(cipher, true)));
      } else if (method == "save") {
        const auto value = text();
        if (value.size() > 262144) throw std::runtime_error("limit");
        const auto encrypted = Protect(value, false); const auto path = StorePath();
        std::filesystem::create_directories(path.parent_path()); auto temporary = path; temporary += L".tmp";
        { std::ofstream file(temporary, std::ios::binary | std::ios::trunc); file.write(encrypted.data(), static_cast<std::streamsize>(encrypted.size())); file.flush(); if (!file) throw std::runtime_error("store"); }
        if (!MoveFileExW(temporary.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) throw std::runtime_error("store");
        result->Success();
      } else if (method == "locked") {
        HDESK desktop = OpenInputDesktop(0, FALSE, DESKTOP_READOBJECTS);
        result->Success(V(desktop == nullptr)); if (desktop) CloseDesktop(desktop);
      } else if (method == "readClipboard") {
        result->Success(ReadClipboard(window_, last_write_));
      } else if (method == "writeClipboard") {
        WriteClipboard(window_, text()); last_write_ = GetClipboardSequenceNumber(); result->Success();
      } else if (method == "notifyClipboardReceived") {
        if (!args) throw std::runtime_error("argument");
        const auto body = args->find(V("text"));
        if (body == args->end() || !std::holds_alternative<std::string>(body->second)) throw std::runtime_error("argument");
        const auto& value = std::get<std::string>(body->second);
        if (value.empty() || value.size() > 32768 || value.find('\0') != std::string::npos) throw std::runtime_error("text");
        std::string name, locale = "system";
        const auto device = args->find(V("deviceName"));
        if (device != args->end() && std::holds_alternative<std::string>(device->second)) {
          name = std::get<std::string>(device->second);
          if (name.size() > 128) name.clear();
        }
        const auto language = args->find(V("locale"));
        if (language != args->end() && std::holds_alternative<std::string>(language->second)) {
          locale = std::get<std::string>(language->second);
        }
        ShowClipboardNotification(name, value, locale);
        result->Success();
      } else { result->NotImplemented(); }
    } catch (...) { result->Error("platform_failed", "Clipboard or encrypted storage operation failed"); }
  });
}

ClipboardSyncBridge::~ClipboardSyncBridge() {
  // The handler captures this bridge. Unregister while the messenger/engine is
  // still alive, before tearing down native windows or receiving late polls.
  if (channel_) channel_->SetMethodCallHandler(nullptr);
  if (IsWindow(receipt_popup_)) DestroyWindow(receipt_popup_);
  if (tray_icon_added_) {
    NOTIFYICONDATAW icon{};
    icon.cbSize = sizeof(icon);
    icon.hWnd = window_;
    icon.uID = 0x52;
    Shell_NotifyIconW(NIM_DELETE, &icon);
  }
}

LRESULT CALLBACK ClipboardSyncBridge::ReceiptWindowProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_NCCREATE) {
    auto* create = reinterpret_cast<CREATESTRUCTW*>(lparam);
    SetWindowLongPtrW(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(create->lpCreateParams));
  }
  auto* owner = reinterpret_cast<ClipboardSyncBridge*>(GetWindowLongPtrW(window, GWLP_USERDATA));
  if (message == WM_TIMER && owner != nullptr &&
      owner->receipt_timer_id_ != 0 &&
      static_cast<UINT_PTR>(wparam) == owner->receipt_timer_id_) {
    KillTimer(window, owner->receipt_timer_id_);
    owner->receipt_timer_id_ = 0;
    DestroyWindow(window);
    return 0;
  }
  if (message == WM_NCHITTEST) return HTTRANSPARENT;
  if (message == WM_PAINT) {
    PAINTSTRUCT paint;
    HDC dc = BeginPaint(window, &paint);
    RECT rect;
    GetClientRect(window, &rect);
    HBRUSH background = CreateSolidBrush(RGB(37, 43, 57));
    FillRect(dc, &rect, background);
    DeleteObject(background);
    const UINT dpi = owner ? owner->receipt_dpi_ : kDefaultDpi;
    const int icon_size = ScaleForDpi(40, dpi);
    HICON app_icon = static_cast<HICON>(LoadImageW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON),
                                                  IMAGE_ICON, icon_size, icon_size, LR_DEFAULTCOLOR));
    if (app_icon) {
      DrawIconEx(dc, ScaleForDpi(18, dpi), ScaleForDpi(17, dpi), app_icon,
                 icon_size, icon_size, 0, nullptr, DI_NORMAL);
      DestroyIcon(app_icon);
    }
    SetBkMode(dc, TRANSPARENT);
    if (owner) {
      RECT title{ScaleForDpi(76, dpi), ScaleForDpi(14, dpi),
                 rect.right - ScaleForDpi(16, dpi), ScaleForDpi(45, dpi)};
      HFONT title_font = CreateFontW(ScaleForDpi(24, dpi), 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                                     OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
                                     DEFAULT_PITCH | FF_DONTCARE, L"Microsoft YaHei UI");
      HGDIOBJ previous = title_font ? SelectObject(dc, title_font) : nullptr;
      SetTextColor(dc, RGB(255, 255, 255));
      DrawTextW(dc, owner->receipt_title_.c_str(), -1, &title,
                DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
      if (previous) SelectObject(dc, previous);
      if (title_font) DeleteObject(title_font);
      HFONT text_font = CreateFontW(ScaleForDpi(20, dpi), 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                                    OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
                                    DEFAULT_PITCH | FF_DONTCARE, L"Microsoft YaHei UI");
      previous = text_font ? SelectObject(dc, text_font) : nullptr;
      SetTextColor(dc, RGB(222, 229, 240));
      RECT body{ScaleForDpi(76, dpi), ScaleForDpi(52, dpi),
                rect.right - ScaleForDpi(18, dpi),
                rect.bottom - ScaleForDpi(10, dpi)};
      DrawTextW(dc, owner->receipt_preview_.c_str(), -1, &body,
                DT_WORDBREAK | DT_END_ELLIPSIS | DT_NOPREFIX);
      if (previous) SelectObject(dc, previous);
      if (text_font) DeleteObject(text_font);
    }
    EndPaint(window, &paint);
    return 0;
  }
  if (message == WM_NCDESTROY && owner) {
    if (owner->receipt_timer_id_ != 0) {
      KillTimer(window, owner->receipt_timer_id_);
      owner->receipt_timer_id_ = 0;
    }
    owner->receipt_popup_ = nullptr;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}

bool ClipboardSyncBridge::ShowReceiptPopup() {
  // Refresh an active popup without restarting its timer. A burst of clipboard
  // updates therefore stays within one fixed display window.
  if (IsWindow(receipt_popup_)) {
    RECT current{};
    if (GetWindowRect(receipt_popup_, &current)) {
      const int width = current.right - current.left;
      const int height = PopupHeightForPreview(receipt_preview_, width, receipt_dpi_);
      const HMONITOR monitor_handle = MonitorFromWindow(receipt_popup_, MONITOR_DEFAULTTONEAREST);
      MONITORINFO monitor{sizeof(MONITORINFO)};
      if (GetMonitorInfoW(monitor_handle, &monitor)) {
        const int margin = ScaleForDpi(20, receipt_dpi_);
        SetWindowPos(receipt_popup_, HWND_TOPMOST,
                     monitor.rcWork.right - width - margin,
                     monitor.rcWork.bottom - height - margin,
                     width, height, SWP_NOACTIVATE);
      }
    }
    InvalidateRect(receipt_popup_, nullptr, TRUE);
    return false;
  }
  receipt_popup_ = nullptr;

  // Show the received text without activating the app, even when minimized.
  // The preview is bounded; the complete text remains in the OS clipboard and local history.
  static constexpr wchar_t kClass[] = L"RemoteSendClipboardReceipt";
  WNDCLASSW cls{};
  cls.lpfnWndProc = ReceiptWindowProc;
  cls.hInstance = GetModuleHandleW(nullptr);
  cls.lpszClassName = kClass;
  if (!RegisterClassW(&cls) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) return true;
  POINT cursor{};
  GetCursorPos(&cursor);
  const HMONITOR target_monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
  MONITORINFO monitor{sizeof(MONITORINFO)};
  if (!GetMonitorInfoW(target_monitor, &monitor)) return true;
  receipt_dpi_ = GetMonitorDpi(target_monitor);
  const int width = ScaleForDpi(440, receipt_dpi_);
  const int height = PopupHeightForPreview(receipt_preview_, width, receipt_dpi_);
  const int margin = ScaleForDpi(20, receipt_dpi_);
  receipt_popup_ = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE |
                                    WS_EX_LAYERED | WS_EX_TRANSPARENT,
                                    kClass, L"", WS_POPUP,
                                    monitor.rcWork.right - width - margin,
                                    monitor.rcWork.bottom - height - margin,
                                    width, height, nullptr, nullptr, cls.hInstance, this);
  if (!receipt_popup_) return true;
  SetLayeredWindowAttributes(receipt_popup_, 0, 245, LWA_ALPHA);
  ShowWindow(receipt_popup_, SW_SHOWNOACTIVATE);
  SetWindowPos(receipt_popup_, HWND_TOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
  receipt_timer_id_ = SetTimer(receipt_popup_, kReceiptPopupTimerId,
                               kReceiptPopupDurationMs, nullptr);
  if (receipt_timer_id_ == 0) {
    DestroyWindow(receipt_popup_);
    receipt_popup_ = nullptr;
    return true;
  }
  return true;
}

void ClipboardSyncBridge::ShowClipboardNotification(const std::string& device_name,
                                                     const std::string& text, const std::string& locale) {
  if (!IsWindow(window_)) return;
  const bool chinese = locale == "zh" || (locale == "system" &&
      PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_CHINESE);
  receipt_title_ = chinese ? L"剪贴板已同步" : L"Clipboard synced";
  if (!device_name.empty()) {
    auto name = Wide(device_name);
    if (name.size() > 40) name.resize(40);
    receipt_title_ += L"  ·  " + name;
  }
  receipt_preview_ = Wide(text);
  // The popup has limited space; keep the first part readable and make
  // truncation explicit. The actual clipboard contents are never truncated.
  if (receipt_preview_.size() > 140) {
    size_t end = 140;
    if (receipt_preview_[end - 1] >= 0xD800 && receipt_preview_[end - 1] <= 0xDBFF) --end;
    receipt_preview_.resize(end);
    receipt_preview_ += L"…";
  }
  const bool newNotification = ShowReceiptPopup();
  NOTIFYICONDATAW icon{};
  icon.cbSize = sizeof(icon);
  icon.hWnd = window_;
  icon.uID = 0x52;
  if (!tray_icon_added_) {
    icon.uFlags = NIF_ICON | NIF_TIP;
    icon.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
    wcscpy_s(icon.szTip, L"RemoteSend");
    tray_icon_added_ = Shell_NotifyIconW(NIM_ADD, &icon) == TRUE;
  }
  // The custom popup is the single notification surface. Avoid a second
  // shell balloon whose lifetime is controlled by Windows and may be reset.
  if (newNotification) {
    // FLASHW_TIMERNOFG would blink until the window gains focus, ignoring
    // uCount. Use a finite three-flash taskbar hint instead.
    FLASHWINFO flash{sizeof(FLASHWINFO), window_, FLASHW_TRAY, 3, 0};
    FlashWindowEx(&flash);
  }
}
