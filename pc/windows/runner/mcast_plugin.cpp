#include "mcast_plugin.h"
#include "resource.h"

#include <commdlg.h>
#include <dwmapi.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <flutter_plugin_registrar.h>
#include <flutter_texture_registrar.h>
#include <shellapi.h>
#include <shlobj.h>

#include <cstdint>
#include <cstdlib>
#include <memory>
#include <mutex>
#include <string>
#include <variant>
#include <vector>

namespace {

using FrameCallbackFn = void (*)(uintptr_t shared_handle,
                                 uint32_t width,
                                 uint32_t height,
                                 uintptr_t user_data);
using SetFrameCallbackFn = void (*)(void* controller_ptr,
                                    FrameCallbackFn cb,
                                    uintptr_t user_data);

constexpr UINT kWmTrayIcon = WM_APP + 101;
constexpr UINT kTrayIconId = 1;
constexpr UINT kTrayCmdShow = 1001;
constexpr UINT kTrayCmdExit = 1002;

struct McastPluginState {
  HWND hwnd = nullptr;
  FlutterDesktopTextureRegistrarRef registrar = nullptr;
  int64_t texture_id = -1;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel;

  bool close_to_tray = false;
  bool hidden_in_tray = false;
  bool force_close = false;
  bool tray_added = false;
  bool is_english = false;
  bool is_landscape = false;
  bool has_portrait_pos = false;
  int portrait_x = 0;
  int portrait_y = 0;
  bool moved_in_landscape = false;
  int last_frame_w = 0;
  int last_frame_h = 0;
  bool in_size_move = false;
  int size_move_start_x = 0;
  int size_move_start_y = 0;
  bool always_on_top = false;
  int window_mode = 0;  // 0 = normal, 1 = maximized, 2 = fullscreen
  bool has_normal_pos = false;
  int normal_x = 0;
  int normal_y = 0;
  HICON tray_icon = nullptr;
  UINT taskbar_created_msg = 0;
  UINT activate_instance_msg = 0;

  std::mutex mu;
  FlutterDesktopGpuSurfaceDescriptor descriptor{};
  bool has_frame = false;
  void* controller_ptr = nullptr;
  SetFrameCallbackFn set_frame_cb = nullptr;

  ~McastPluginState() {
    if (tray_added && hwnd) {
      NOTIFYICONDATAW nid{};
      nid.cbSize = sizeof(nid);
      nid.hWnd = hwnd;
      nid.uID = kTrayIconId;
      Shell_NotifyIconW(NIM_DELETE, &nid);
      tray_added = false;
    }
    if (tray_icon) {
      DestroyIcon(tray_icon);
      tray_icon = nullptr;
    }
    if (set_frame_cb && controller_ptr) {
      set_frame_cb(controller_ptr, nullptr, 0);
    }
    if (registrar && texture_id >= 0) {
      FlutterDesktopTextureRegistrarUnregisterExternalTexture(
          registrar, texture_id, nullptr, nullptr);
      texture_id = -1;
    }
  }
};

std::unique_ptr<McastPluginState> g_state;

void RemoveTrayIcon(McastPluginState* st) {
  if (!st || !st->tray_added || !st->hwnd) return;
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = st->hwnd;
  nid.uID = kTrayIconId;
  Shell_NotifyIconW(NIM_DELETE, &nid);
  st->tray_added = false;
}

void EnsureTrayIcon(McastPluginState* st) {
  if (!st || !st->hwnd || st->tray_added) return;
  if (!st->tray_icon) {
    HINSTANCE hinst = GetModuleHandleW(nullptr);
    int sm_x = GetSystemMetrics(SM_CXSMICON);
    int sm_y = GetSystemMetrics(SM_CYSMICON);
    st->tray_icon = static_cast<HICON>(LoadImageW(
        hinst, MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON, sm_x, sm_y,
        LR_DEFAULTCOLOR));
  }
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = st->hwnd;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  nid.uCallbackMessage = kWmTrayIcon;
  nid.hIcon = st->tray_icon;
  wcsncpy_s(nid.szTip, L"MCAST", _TRUNCATE);
  if (Shell_NotifyIconW(NIM_ADD, &nid)) {
    st->tray_added = true;
  }
}

void NotifyTrayVisibility(McastPluginState* st, bool hidden) {
  if (st && st->channel) {
    st->channel->InvokeMethod(
        "onTrayVisibilityChanged",
        std::make_unique<flutter::EncodableValue>(hidden));
  }
}

void HideToTray(McastPluginState* st) {
  if (!st || !st->hwnd) return;
  EnsureTrayIcon(st);
  st->hidden_in_tray = true;
  ShowWindow(st->hwnd, SW_HIDE);
  NotifyTrayVisibility(st, true);
}

void RestoreFromTray(McastPluginState* st) {
  if (!st || !st->hwnd) return;
  st->hidden_in_tray = false;
  ShowWindow(st->hwnd, SW_SHOW);
  ShowWindow(st->hwnd, SW_RESTORE);
  SetForegroundWindow(st->hwnd);
  RemoveTrayIcon(st);
  NotifyTrayVisibility(st, false);
}

void ShowTrayMenu(McastPluginState* st) {
  if (!st || !st->hwnd) return;
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  AppendMenuW(menu, MF_STRING, kTrayCmdShow,
              st->is_english ? L"Show Window" : L"\u663E\u793A\u4E3B\u7A97\u53E3");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kTrayCmdExit,
              st->is_english ? L"Exit MCAST" : L"\u9000\u51FA MCAST");

  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(st->hwnd);
  UINT cmd = static_cast<UINT>(TrackPopupMenu(
      menu, TPM_RIGHTBUTTON | TPM_RETURNCMD | TPM_NONOTIFY, pt.x, pt.y, 0,
      st->hwnd, nullptr));
  PostMessage(st->hwnd, WM_NULL, 0, 0);
  DestroyMenu(menu);

  if (cmd == kTrayCmdShow) {
    RestoreFromTray(st);
  } else if (cmd == kTrayCmdExit) {
    st->force_close = true;
    RemoveTrayIcon(st);
    PostMessage(st->hwnd, WM_CLOSE, 0, 0);
  }
}

const FlutterDesktopGpuSurfaceDescriptor* AcquireGpuSurface(size_t /*width*/,
                                                            size_t /*height*/,
                                                            void* user_data) {
  auto* st = reinterpret_cast<McastPluginState*>(user_data);
  if (!st) return nullptr;
  std::lock_guard<std::mutex> lock(st->mu);
  if (!st->has_frame) return nullptr;
  return &st->descriptor;
}

void OnNativeFrame(uintptr_t shared_handle,
                   uint32_t width,
                   uint32_t height,
                   uintptr_t user_data) {
  auto* st = reinterpret_cast<McastPluginState*>(user_data);
  if (!st || !st->registrar || st->texture_id < 0) {
    return;
  }
  {
    std::lock_guard<std::mutex> lock(st->mu);
    if (shared_handle == 0 || width == 0 || height == 0) {
      st->has_frame = false;
      st->descriptor.handle = nullptr;
      st->descriptor.width = 0;
      st->descriptor.height = 0;
      st->descriptor.visible_width = 0;
      st->descriptor.visible_height = 0;
    } else {
      st->descriptor.struct_size = sizeof(FlutterDesktopGpuSurfaceDescriptor);
      st->descriptor.handle = reinterpret_cast<void*>(shared_handle);
      st->descriptor.width = width;
      st->descriptor.height = height;
      st->descriptor.visible_width = width;
      st->descriptor.visible_height = height;
      st->descriptor.format = kFlutterDesktopPixelFormatBGRA8888;
      st->descriptor.release_callback = nullptr;
      st->descriptor.release_context = nullptr;
      st->has_frame = true;
    }
  }
  FlutterDesktopTextureRegistrarMarkExternalTextureFrameAvailable(
      st->registrar, st->texture_id);
}

int GetInt(const flutter::EncodableMap& map, const char* key, int fallback = 0) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return fallback;
  if (auto* v = std::get_if<int32_t>(&it->second)) return *v;
  if (auto* v64 = std::get_if<int64_t>(&it->second)) return static_cast<int>(*v64);
  if (auto* vd = std::get_if<double>(&it->second)) return static_cast<int>(*vd);
  return fallback;
}

double GetDouble(const flutter::EncodableMap& map,
                 const char* key,
                 double fallback = 0.0) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return fallback;
  if (auto* vd = std::get_if<double>(&it->second)) return *vd;
  if (auto* v = std::get_if<int32_t>(&it->second)) return static_cast<double>(*v);
  if (auto* v64 = std::get_if<int64_t>(&it->second)) return static_cast<double>(*v64);
  return fallback;
}

bool GetBool(const flutter::EncodableMap& map, const char* key, bool fallback = false) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return fallback;
  if (auto* v = std::get_if<bool>(&it->second)) return *v;
  return fallback;
}

int64_t GetInt64(const flutter::EncodableMap& map, const char* key, int64_t fallback = 0) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return fallback;
  if (auto* v64 = std::get_if<int64_t>(&it->second)) return *v64;
  if (auto* v32 = std::get_if<int32_t>(&it->second)) return static_cast<int64_t>(*v32);
  return fallback;
}

std::string GetString(const flutter::EncodableMap& map, const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return std::string();
  if (auto* s = std::get_if<std::string>(&it->second)) return *s;
  return std::string();
}

std::string WideToUtf8(const std::wstring& w) {
  if (w.empty()) return std::string();
  int need = WideCharToMultiByte(CP_UTF8, 0, w.c_str(),
                                 static_cast<int>(w.size()), nullptr, 0,
                                 nullptr, nullptr);
  if (need <= 0) return std::string();
  std::string out(static_cast<size_t>(need), '\0');
  WideCharToMultiByte(CP_UTF8, 0, w.c_str(), static_cast<int>(w.size()),
                      out.data(), need, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty()) return std::wstring();
  int need = MultiByteToWideChar(CP_UTF8, 0, s.c_str(),
                                 static_cast<int>(s.size()), nullptr, 0);
  if (need <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(need), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()),
                      out.data(), need);
  return out;
}

flutter::EncodableList PickFilesDialog(HWND hwnd) {
  std::vector<wchar_t> buf(65536, L'\0');
  OPENFILENAMEW ofn{};
  ofn.lStructSize = sizeof(ofn);
  ofn.hwndOwner = hwnd;
  ofn.lpstrFilter = L"All Files (*.*)\0*.*\0\0";
  ofn.lpstrFile = buf.data();
  ofn.nMaxFile = static_cast<DWORD>(buf.size());
  ofn.Flags = OFN_ALLOWMULTISELECT | OFN_EXPLORER | OFN_FILEMUSTEXIST |
              OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
  flutter::EncodableList out;
  if (!GetOpenFileNameW(&ofn)) {
    return out;
  }
  const wchar_t* p = buf.data();
  std::wstring first(p);
  if (first.empty()) return out;
  p += first.size() + 1;
  if (*p == L'\0') {
    out.emplace_back(WideToUtf8(first));
    return out;
  }
  while (*p != L'\0') {
    std::wstring name(p);
    std::wstring full = first;
    if (!full.empty() && full.back() != L'\\' && full.back() != L'/') {
      full.push_back(L'\\');
    }
    full += name;
    DWORD attrs = GetFileAttributesW(full.c_str());
    if (attrs != INVALID_FILE_ATTRIBUTES &&
        (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
      out.emplace_back(WideToUtf8(full));
    }
    p += name.size() + 1;
  }
  return out;
}

void ApplyRegions(HWND hwnd, const flutter::EncodableMap& args) {
  auto it = args.find(flutter::EncodableValue("rects"));
  if (it == args.end()) return;
  auto* list = std::get_if<flutter::EncodableList>(&it->second);
  if (!list || list->empty()) {
    SetWindowRgn(hwnd, nullptr, TRUE);
    return;
  }

  UINT dpi = GetDpiForWindow(hwnd);
  double scale = dpi / 96.0;
  double radius = GetDouble(args, "radius", 0.0) * scale;
  int diam = static_cast<int>(radius * 2.0 + 0.5);

  HRGN combined = nullptr;
  for (const auto& item : *list) {
    auto* r = std::get_if<flutter::EncodableMap>(&item);
    if (!r) continue;
    int x = static_cast<int>(GetDouble(*r, "x") * scale + 0.5);
    int y = static_cast<int>(GetDouble(*r, "y") * scale + 0.5);
    int w = static_cast<int>(GetDouble(*r, "w") * scale + 0.5);
    int h = static_cast<int>(GetDouble(*r, "h") * scale + 0.5);
    if (w <= 0 || h <= 0) continue;
    HRGN part = (radius <= 0.5)
                    ? CreateRectRgn(x, y, x + w, y + h)
                    : CreateRoundRectRgn(x, y, x + w, y + h, diam, diam);
    if (!combined) {
      combined = part;
    } else {
      CombineRgn(combined, combined, part, RGN_OR);
      DeleteObject(part);
    }
  }
  SetWindowRgn(hwnd, combined, TRUE);
}

}  // namespace

void HandleMcastDropFiles(HDROP hdrop) {
  UINT count = DragQueryFileW(hdrop, 0xFFFFFFFF, nullptr, 0);
  flutter::EncodableList list;
  for (UINT i = 0; i < count; ++i) {
    UINT len = DragQueryFileW(hdrop, i, nullptr, 0);
    if (len == 0) continue;
    std::wstring path(len, L'\0');
    if (DragQueryFileW(hdrop, i, path.data(), len + 1) > 0) {
      DWORD attrs = GetFileAttributesW(path.c_str());
      if (attrs != INVALID_FILE_ATTRIBUTES &&
          (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
        list.emplace_back(WideToUtf8(path));
      }
    }
  }
  DragFinish(hdrop);
  if (g_state && g_state->channel && !list.empty()) {
    g_state->channel->InvokeMethod(
        "onFilesDropped", std::make_unique<flutter::EncodableValue>(list));
  }
}

void RegisterMcastPlugin(flutter::FlutterEngine* engine, HWND hwnd) {
  g_state = std::make_unique<McastPluginState>();
  g_state->hwnd = hwnd;
  g_state->taskbar_created_msg = RegisterWindowMessageW(L"TaskbarCreated");
  g_state->activate_instance_msg = RegisterWindowMessageW(kMcastActivateMsgName);
  DragAcceptFiles(hwnd, TRUE);
  FlutterDesktopPluginRegistrarRef plugin_ref =
      engine->GetRegistrarForPlugin("McastPlugin");
  g_state->registrar = FlutterDesktopRegistrarGetTextureRegistrar(plugin_ref);

  McastPluginState* raw = g_state.get();
  FlutterDesktopTextureInfo info{};
  info.type = kFlutterDesktopGpuSurfaceTexture;
  info.gpu_surface_config.struct_size = sizeof(FlutterDesktopGpuSurfaceTextureConfig);
  info.gpu_surface_config.type = kFlutterDesktopGpuSurfaceTypeDxgiSharedHandle;
  info.gpu_surface_config.callback = &AcquireGpuSurface;
  info.gpu_surface_config.user_data = raw;
  g_state->texture_id =
      FlutterDesktopTextureRegistrarRegisterExternalTexture(g_state->registrar, &info);

  g_state->channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          engine->messenger(), "mcast/pc_window",
          &flutter::StandardMethodCodec::GetInstance());

  g_state->channel->SetMethodCallHandler(
      [raw](const flutter::MethodCall<flutter::EncodableValue>& call,
            std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        const auto& method = call.method_name();
        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());

        if (method == "attachFrameCallback" && args) {
          uintptr_t ctrl_addr = static_cast<uintptr_t>(GetInt64(*args, "controllerPtr"));
          HMODULE dll = GetModuleHandleW(L"mcast_pc_native.dll");
          if (!dll) {
            dll = LoadLibraryW(L"mcast_pc_native.dll");
          }
          if (dll && ctrl_addr != 0) {
            auto fn = reinterpret_cast<SetFrameCallbackFn>(
                GetProcAddress(dll, "mcast_pc_set_frame_callback"));
            if (fn) {
              raw->controller_ptr = reinterpret_cast<void*>(ctrl_addr);
              raw->set_frame_cb = fn;
              fn(raw->controller_ptr, &OnNativeFrame, reinterpret_cast<uintptr_t>(raw));
            }
          }
          result->Success(flutter::EncodableValue(raw->texture_id));
          return;
        }

        if (method == "setRegions" && args) {
          ApplyRegions(raw->hwnd, *args);
          result->Success();
          return;
        }

        if (method == "startDrag") {
          if (raw->window_mode != 0) {
            result->Success();
            return;
          }
          RECT before{};
          GetWindowRect(raw->hwnd, &before);
          ReleaseCapture();
          SendMessage(raw->hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          RECT after{};
          GetWindowRect(raw->hwnd, &after);
          if (raw->is_landscape &&
              (std::abs(after.left - before.left) > 2 ||
               std::abs(after.top - before.top) > 2)) {
            raw->moved_in_landscape = true;
          }
          result->Success();
          return;
        }

        if (method == "setBounds" && args) {
          if (raw->window_mode != 0) {
            result->Success();
            return;
          }
          UINT dpi = GetDpiForWindow(raw->hwnd);
          double scale = dpi / 96.0;
          int w = static_cast<int>(GetInt(*args, "w", 520) * scale + 0.5);
          int h = static_cast<int>(GetInt(*args, "h", 860) * scale + 0.5);
          int frame_w = static_cast<int>(GetInt(*args, "frameW", GetInt(*args, "w", 520)) * scale + 0.5);
          int frame_h = static_cast<int>(GetInt(*args, "frameH", GetInt(*args, "h", 860)) * scale + 0.5);
          std::string orient = GetString(*args, "orientation");
          bool center = GetBool(*args, "center", false);
          HMONITOR mon = MonitorFromWindow(raw->hwnd, MONITOR_DEFAULTTONEAREST);
          MONITORINFO mi{};
          mi.cbSize = sizeof(mi);
          GetMonitorInfo(mon, &mi);
          int workW = mi.rcWork.right - mi.rcWork.left;
          int workH = mi.rcWork.bottom - mi.rcWork.top;
          if (w > workW) w = workW;
          if (h > workH) h = workH;

          if (IsIconic(raw->hwnd)) {
            WINDOWPLACEMENT wp{};
            wp.length = sizeof(wp);
            if (GetWindowPlacement(raw->hwnd, &wp)) {
              wp.rcNormalPosition.right = wp.rcNormalPosition.left + w;
              wp.rcNormalPosition.bottom = wp.rcNormalPosition.top + h;
              SetWindowPlacement(raw->hwnd, &wp);
            }
            raw->last_frame_w = frame_w;
            raw->last_frame_h = frame_h;
            if (orient == "landscape") {
              raw->is_landscape = true;
            } else if (orient == "portrait" || orient == "idle") {
              raw->is_landscape = false;
            }
            result->Success();
            return;
          }

          RECT cur{};
          GetWindowRect(raw->hwnd, &cur);
          int x = 0;
          int y = 0;
          MONITORINFO target_mi = mi;
          if (center) {
            x = mi.rcWork.left + (workW - w) / 2;
            y = mi.rcWork.top + (workH - h) / 2;
            if (!orient.empty()) {
              raw->is_landscape = (orient == "landscape");
              raw->has_portrait_pos = false;
              raw->moved_in_landscape = false;
            }
          } else if (orient == "landscape" && !raw->is_landscape) {
            raw->portrait_x = cur.left;
            raw->portrait_y = cur.top;
            raw->has_portrait_pos = true;
            raw->moved_in_landscape = false;
            int prev_fw = raw->last_frame_w > 0 ? raw->last_frame_w : (cur.right - cur.left);
            int prev_fh = raw->last_frame_h > 0 ? raw->last_frame_h : (cur.bottom - cur.top);
            int cx = cur.left + prev_fw / 2;
            int cy = cur.top + prev_fh / 2;
            x = cx - frame_w / 2;
            y = cy - frame_h / 2;
            if (x + w > target_mi.rcWork.right) x = target_mi.rcWork.right - w;
            if (x < target_mi.rcWork.left) x = target_mi.rcWork.left;
            if (y + h > target_mi.rcWork.bottom) y = target_mi.rcWork.bottom - h;
            if (y < target_mi.rcWork.top) y = target_mi.rcWork.top;
            raw->is_landscape = true;
          } else if ((orient == "portrait" || orient == "idle") && raw->is_landscape) {
            if (raw->has_portrait_pos && !raw->moved_in_landscape) {
              x = raw->portrait_x;
              y = raw->portrait_y;
              POINT pt{x + w / 2, y + h / 2};
              HMONITOR mon_p = MonitorFromPoint(pt, MONITOR_DEFAULTTONEAREST);
              MONITORINFO restored_mi{};
              restored_mi.cbSize = sizeof(restored_mi);
              if (GetMonitorInfo(mon_p, &restored_mi)) {
                target_mi = restored_mi;
              }
              int targetW = target_mi.rcWork.right - target_mi.rcWork.left;
              int targetH = target_mi.rcWork.bottom - target_mi.rcWork.top;
              if (w > targetW) w = targetW;
              if (h > targetH) h = targetH;
              if (x + w > target_mi.rcWork.right) x = target_mi.rcWork.right - w;
              if (x < target_mi.rcWork.left) x = target_mi.rcWork.left;
              if (y + h > target_mi.rcWork.bottom) y = target_mi.rcWork.bottom - h;
              if (y < target_mi.rcWork.top) y = target_mi.rcWork.top;
            } else {
              int prev_fw = raw->last_frame_w > 0 ? raw->last_frame_w : (cur.right - cur.left);
              int prev_fh = raw->last_frame_h > 0 ? raw->last_frame_h : (cur.bottom - cur.top);
              int cx = cur.left + prev_fw / 2;
              int cy = cur.top + prev_fh / 2;
              x = cx - frame_w / 2;
              y = cy - frame_h / 2;
              if (x + w > target_mi.rcWork.right) x = target_mi.rcWork.right - w;
              if (x < target_mi.rcWork.left) x = target_mi.rcWork.left;
              if (y + h > target_mi.rcWork.bottom) y = target_mi.rcWork.bottom - h;
              if (y < target_mi.rcWork.top) y = target_mi.rcWork.top;
            }
            raw->is_landscape = false;
            raw->has_portrait_pos = false;
            raw->moved_in_landscape = false;
          } else {
            x = cur.left;
            y = cur.top;
            if (x + w > target_mi.rcWork.right) x = target_mi.rcWork.right - w;
            if (x < target_mi.rcWork.left) x = target_mi.rcWork.left;
            if (y + h > target_mi.rcWork.bottom) y = target_mi.rcWork.bottom - h;
            if (y < target_mi.rcWork.top) y = target_mi.rcWork.top;
            if (orient == "idle" || orient == "portrait") {
              raw->is_landscape = false;
            } else if (orient == "landscape") {
              raw->is_landscape = true;
            }
          }
          SetWindowPos(raw->hwnd, nullptr, x, y, w, h,
                       SWP_NOZORDER | SWP_NOACTIVATE);
          raw->last_frame_w = frame_w;
          raw->last_frame_h = frame_h;
          result->Success();
          return;
        }

        if (method == "getWorkAreaHeight") {
          HMONITOR mon = MonitorFromWindow(raw->hwnd, MONITOR_DEFAULTTONEAREST);
          MONITORINFO mi{};
          mi.cbSize = sizeof(mi);
          GetMonitorInfo(mon, &mi);
          UINT dpi = GetDpiForWindow(raw->hwnd);
          double scale = dpi / 96.0;
          double logical_h = (mi.rcWork.bottom - mi.rcWork.top) / scale;
          result->Success(flutter::EncodableValue(logical_h));
          return;
        }

        if (method == "getWorkAreaSize") {
          HMONITOR mon = MonitorFromWindow(raw->hwnd, MONITOR_DEFAULTTONEAREST);
          MONITORINFO mi{};
          mi.cbSize = sizeof(mi);
          GetMonitorInfo(mon, &mi);
          UINT dpi = GetDpiForWindow(raw->hwnd);
          double scale = dpi / 96.0;
          flutter::EncodableMap map;
          map[flutter::EncodableValue("w")] =
              flutter::EncodableValue((mi.rcWork.right - mi.rcWork.left) / scale);
          map[flutter::EncodableValue("h")] =
              flutter::EncodableValue((mi.rcWork.bottom - mi.rcWork.top) / scale);
          result->Success(flutter::EncodableValue(map));
          return;
        }

        if (method == "getResizeContext") {
          POINT pt{};
          GetCursorPos(&pt);
          RECT rc{};
          GetWindowRect(raw->hwnd, &rc);
          UINT dpi = GetDpiForWindow(raw->hwnd);
          double scale = dpi / 96.0;
          HMONITOR mon = MonitorFromWindow(raw->hwnd, MONITOR_DEFAULTTONEAREST);
          MONITORINFO mi{};
          mi.cbSize = sizeof(mi);
          GetMonitorInfo(mon, &mi);
          flutter::EncodableMap map;
          map[flutter::EncodableValue("cursorX")] =
              flutter::EncodableValue(static_cast<int>(pt.x));
          map[flutter::EncodableValue("cursorY")] =
              flutter::EncodableValue(static_cast<int>(pt.y));
          map[flutter::EncodableValue("winX")] =
              flutter::EncodableValue(static_cast<int>(rc.left));
          map[flutter::EncodableValue("winY")] =
              flutter::EncodableValue(static_cast<int>(rc.top));
          map[flutter::EncodableValue("scale")] =
              flutter::EncodableValue(scale);
          map[flutter::EncodableValue("workLeft")] =
              flutter::EncodableValue(static_cast<int>(mi.rcWork.left));
          map[flutter::EncodableValue("workTop")] =
              flutter::EncodableValue(static_cast<int>(mi.rcWork.top));
          map[flutter::EncodableValue("workRight")] =
              flutter::EncodableValue(static_cast<int>(mi.rcWork.right));
          map[flutter::EncodableValue("workBottom")] =
              flutter::EncodableValue(static_cast<int>(mi.rcWork.bottom));
          result->Success(flutter::EncodableValue(map));
          return;
        }

        if (method == "getCursorPos") {
          POINT pt{};
          GetCursorPos(&pt);
          flutter::EncodableMap map;
          map[flutter::EncodableValue("x")] =
              flutter::EncodableValue(static_cast<int>(pt.x));
          map[flutter::EncodableValue("y")] =
              flutter::EncodableValue(static_cast<int>(pt.y));
          result->Success(flutter::EncodableValue(map));
          return;
        }

        if (method == "setExactFrame" && args) {
          if (raw->window_mode != 0 || IsIconic(raw->hwnd)) {
            result->Success();
            return;
          }
          UINT dpi = GetDpiForWindow(raw->hwnd);
          double scale = dpi / 96.0;
          int x = GetInt(*args, "x", 0);
          int y = GetInt(*args, "y", 0);
          int w_phys = static_cast<int>(GetInt(*args, "w", 520) * scale + 0.5);
          int h_phys = static_cast<int>(GetInt(*args, "h", 620) * scale + 0.5);
          int frame_w_phys = static_cast<int>(
              GetInt(*args, "frameW", GetInt(*args, "w", 520)) * scale + 0.5);
          int frame_h_phys = static_cast<int>(
              GetInt(*args, "frameH", GetInt(*args, "h", 620)) * scale + 0.5);
          HMONITOR mon = MonitorFromWindow(raw->hwnd, MONITOR_DEFAULTTONEAREST);
          MONITORINFO mi{};
          mi.cbSize = sizeof(mi);
          GetMonitorInfo(mon, &mi);
          int workW = mi.rcWork.right - mi.rcWork.left;
          int workH = mi.rcWork.bottom - mi.rcWork.top;
          if (w_phys > workW) w_phys = workW;
          if (h_phys > workH) h_phys = workH;
          if (x + w_phys > mi.rcWork.right) x = mi.rcWork.right - w_phys;
          if (x < mi.rcWork.left) x = mi.rcWork.left;
          if (y + h_phys > mi.rcWork.bottom) y = mi.rcWork.bottom - h_phys;
          if (y < mi.rcWork.top) y = mi.rcWork.top;
          SetWindowPos(raw->hwnd, nullptr, x, y, w_phys, h_phys,
                       SWP_NOZORDER | SWP_NOACTIVATE);
          ApplyRegions(raw->hwnd, *args);
          raw->last_frame_w = frame_w_phys;
          raw->last_frame_h = frame_h_phys;
          result->Success();
          return;
        }

        if (method == "setWindowMode" && args) {
          std::string mode = GetString(*args, "mode");
          HMONITOR mon = MonitorFromWindow(raw->hwnd, MONITOR_DEFAULTTONEAREST);
          MONITORINFO mi{};
          mi.cbSize = sizeof(mi);
          GetMonitorInfo(mon, &mi);
          UINT dpi = GetDpiForWindow(raw->hwnd);
          double scale = dpi / 96.0;

          if (mode == "maximized") {
            if (raw->window_mode == 0 && !IsIconic(raw->hwnd)) {
              RECT cur{};
              GetWindowRect(raw->hwnd, &cur);
              raw->normal_x = cur.left;
              raw->normal_y = cur.top;
              raw->has_normal_pos = true;
            }
            SetWindowRgn(raw->hwnd, nullptr, TRUE);
            int workW = mi.rcWork.right - mi.rcWork.left;
            int workH = mi.rcWork.bottom - mi.rcWork.top;
            SetWindowPos(raw->hwnd,
                         raw->always_on_top ? HWND_TOPMOST : HWND_NOTOPMOST,
                         mi.rcWork.left, mi.rcWork.top, workW, workH,
                         SWP_FRAMECHANGED | SWP_SHOWWINDOW);
            raw->window_mode = 1;
            flutter::EncodableMap map;
            map[flutter::EncodableValue("w")] =
                flutter::EncodableValue(workW / scale);
            map[flutter::EncodableValue("h")] =
                flutter::EncodableValue(workH / scale);
            result->Success(flutter::EncodableValue(map));
            return;
          }

          if (mode == "fullscreen") {
            if (raw->window_mode == 0 && !IsIconic(raw->hwnd)) {
              RECT cur{};
              GetWindowRect(raw->hwnd, &cur);
              raw->normal_x = cur.left;
              raw->normal_y = cur.top;
              raw->has_normal_pos = true;
            }
            SetWindowRgn(raw->hwnd, nullptr, TRUE);
            int monW = mi.rcMonitor.right - mi.rcMonitor.left;
            int monH = mi.rcMonitor.bottom - mi.rcMonitor.top;
            SetWindowPos(raw->hwnd,
                         raw->always_on_top ? HWND_TOPMOST : HWND_TOP,
                         mi.rcMonitor.left, mi.rcMonitor.top, monW, monH,
                         SWP_FRAMECHANGED | SWP_SHOWWINDOW);
            raw->window_mode = 2;
            flutter::EncodableMap map;
            map[flutter::EncodableValue("w")] =
                flutter::EncodableValue(monW / scale);
            map[flutter::EncodableValue("h")] =
                flutter::EncodableValue(monH / scale);
            result->Success(flutter::EncodableValue(map));
            return;
          }

          if (mode == "normal") {
            int w = static_cast<int>(GetInt(*args, "w", 520) * scale + 0.5);
            int h = static_cast<int>(GetInt(*args, "h", 620) * scale + 0.5);
            int frame_w = static_cast<int>(
                GetInt(*args, "frameW", GetInt(*args, "w", 520)) * scale + 0.5);
            int frame_h = static_cast<int>(
                GetInt(*args, "frameH", GetInt(*args, "h", 620)) * scale + 0.5);
            std::string orient = GetString(*args, "orientation");
            int x = 0;
            int y = 0;
            if ((orient == "portrait" || orient == "idle") &&
                raw->has_portrait_pos && !raw->moved_in_landscape) {
              x = raw->portrait_x;
              y = raw->portrait_y;
              raw->has_portrait_pos = false;
              raw->moved_in_landscape = false;
            } else if (raw->has_normal_pos) {
              x = raw->normal_x;
              y = raw->normal_y;
            } else {
              int workW = mi.rcWork.right - mi.rcWork.left;
              int workH = mi.rcWork.bottom - mi.rcWork.top;
              x = mi.rcWork.left + (workW - w) / 2;
              y = mi.rcWork.top + (workH - h) / 2;
            }
            POINT pt{x + w / 2, y + h / 2};
            HMONITOR mon_p = MonitorFromPoint(pt, MONITOR_DEFAULTTONEAREST);
            MONITORINFO target_mi = mi;
            MONITORINFO resolved_mi{};
            resolved_mi.cbSize = sizeof(resolved_mi);
            if (GetMonitorInfo(mon_p, &resolved_mi)) {
              target_mi = resolved_mi;
            }
            int targetW = target_mi.rcWork.right - target_mi.rcWork.left;
            int targetH = target_mi.rcWork.bottom - target_mi.rcWork.top;
            if (w > targetW) w = targetW;
            if (h > targetH) h = targetH;
            if (x + w > target_mi.rcWork.right) x = target_mi.rcWork.right - w;
            if (x < target_mi.rcWork.left) x = target_mi.rcWork.left;
            if (y + h > target_mi.rcWork.bottom) y = target_mi.rcWork.bottom - h;
            if (y < target_mi.rcWork.top) y = target_mi.rcWork.top;
            SetWindowPos(raw->hwnd,
                         raw->always_on_top ? HWND_TOPMOST : HWND_NOTOPMOST,
                         x, y, w, h, SWP_FRAMECHANGED | SWP_NOACTIVATE);
            ApplyRegions(raw->hwnd, *args);
            raw->window_mode = 0;
            raw->has_normal_pos = false;
            raw->last_frame_w = frame_w;
            raw->last_frame_h = frame_h;
            if (orient == "landscape") {
              raw->is_landscape = true;
            } else if (orient == "portrait" || orient == "idle") {
              raw->is_landscape = false;
            }
            result->Success();
            return;
          }

          result->Success();
          return;
        }

        if (method == "setAlwaysOnTop" && args) {
          bool on = GetBool(*args, "on", false);
          raw->always_on_top = on;
          SetWindowPos(raw->hwnd, on ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                       SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
          result->Success();
          return;
        }

        if (method == "setCloseToTray" && args) {
          raw->close_to_tray = GetBool(*args, "on", false);
          result->Success();
          return;
        }

        if (method == "setLanguage" && args) {
          raw->is_english = GetBool(*args, "en", false);
          result->Success();
          return;
        }

        if (method == "hideToTray") {
          HideToTray(raw);
          result->Success();
          return;
        }

        if (method == "showFromTray") {
          RestoreFromTray(raw);
          result->Success();
          return;
        }

        if (method == "minimize") {
          ShowWindow(raw->hwnd, SW_MINIMIZE);
          result->Success();
          return;
        }

        if (method == "close") {
          raw->force_close = true;
          RemoveTrayIcon(raw);
          PostMessage(raw->hwnd, WM_CLOSE, 0, 0);
          result->Success();
          return;
        }

        if (method == "pickFiles") {
          flutter::EncodableList files = PickFilesDialog(raw->hwnd);
          result->Success(flutter::EncodableValue(files));
          return;
        }

        if (method == "getUpdateDownloadDir") {
          std::wstring base;
          PWSTR pw = nullptr;
          if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Downloads, 0, nullptr, &pw)) && pw) {
            base = pw;
            CoTaskMemFree(pw);
          } else {
            wchar_t profile[MAX_PATH]{};
            DWORD n = GetEnvironmentVariableW(L"USERPROFILE", profile, MAX_PATH);
            if (n > 0 && n < MAX_PATH) {
              base = std::wstring(profile) + L"\\Downloads";
            }
          }
          if (!base.empty()) {
            if (base.back() != L'\\' && base.back() != L'/') {
              base.push_back(L'\\');
            }
            base += L"MCAST";
            SHCreateDirectoryExW(raw->hwnd, base.c_str(), nullptr);
          }
          result->Success(flutter::EncodableValue(WideToUtf8(base)));
          return;
        }

        if (method == "getSystemProxy") {
          std::wstring proxy;
          DWORD enabled = 0;
          DWORD enabled_sz = sizeof(enabled);
          if (RegGetValueW(
                  HKEY_CURRENT_USER,
                  L"Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings",
                  L"ProxyEnable", RRF_RT_REG_DWORD, nullptr, &enabled,
                  &enabled_sz) == ERROR_SUCCESS &&
              enabled == 1) {
            wchar_t buf[512]{};
            DWORD buf_sz = sizeof(buf);
            if (RegGetValueW(
                    HKEY_CURRENT_USER,
                    L"Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings",
                    L"ProxyServer", RRF_RT_REG_SZ, nullptr, buf,
                    &buf_sz) == ERROR_SUCCESS) {
              proxy = buf;
            }
          }
          result->Success(flutter::EncodableValue(WideToUtf8(proxy)));
          return;
        }

        if (method == "launchInstaller" && args) {
          bool ok = false;
          std::string path = GetString(*args, "path");
          std::wstring wpath = Utf8ToWide(path);
          if (wpath.size() >= 4) {
            auto lower_ascii = [](wchar_t c) -> wchar_t {
              return (c >= L'A' && c <= L'Z') ? static_cast<wchar_t>(c + 32) : c;
            };
            size_t len = wpath.size();
            bool is_exe = lower_ascii(wpath[len - 4]) == L'.' &&
                          lower_ascii(wpath[len - 3]) == L'e' &&
                          lower_ascii(wpath[len - 2]) == L'x' &&
                          lower_ascii(wpath[len - 1]) == L'e';
            DWORD attrs = GetFileAttributesW(wpath.c_str());
            if (is_exe && attrs != INVALID_FILE_ATTRIBUTES &&
                (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
              HINSTANCE h = ShellExecuteW(raw->hwnd, L"open", wpath.c_str(),
                                          nullptr, nullptr, SW_SHOWNORMAL);
              ok = reinterpret_cast<intptr_t>(h) > 32;
            }
          }
          result->Success(flutter::EncodableValue(ok));
          return;
        }

        if (method == "revealFile" && args) {
          auto it = args->find(flutter::EncodableValue("path"));
          if (it != args->end()) {
            if (auto* s = std::get_if<std::string>(&it->second)) {
              std::wstring wpath = Utf8ToWide(*s);
              if (!wpath.empty()) {
                std::wstring params = L"/select,\"" + wpath + L"\"";
                ShellExecuteW(raw->hwnd, L"open", L"explorer.exe",
                              params.c_str(), nullptr, SW_SHOWNORMAL);
              }
            }
          }
          result->Success();
          return;
        }

        if (method == "openFolder" && args) {
          auto it = args->find(flutter::EncodableValue("path"));
          if (it != args->end()) {
            if (auto* s = std::get_if<std::string>(&it->second)) {
              std::wstring wpath = Utf8ToWide(*s);
              if (!wpath.empty()) {
                SHCreateDirectoryExW(raw->hwnd, wpath.c_str(), nullptr);
                ShellExecuteW(raw->hwnd, L"open", wpath.c_str(), nullptr,
                              nullptr, SW_SHOWNORMAL);
              }
            }
          }
          result->Success();
          return;
        }

        if (method == "openSystemSettings" && args) {
          auto it = args->find(flutter::EncodableValue("page"));
          if (it != args->end()) {
            if (auto* s = std::get_if<std::string>(&it->second)) {
              if (*s == "firewall") {
                ShellExecuteW(raw->hwnd, L"open", L"control.exe",
                              L"/name Microsoft.WindowsFirewall /page pageConfigureApps",
                              nullptr, SW_SHOWNORMAL);
              } else if (*s == "wifi") {
                ShellExecuteW(raw->hwnd, L"open", L"ms-settings:network-wifi",
                              nullptr, nullptr, SW_SHOWNORMAL);
              } else if (*s == "bluetooth") {
                ShellExecuteW(raw->hwnd, L"open", L"ms-settings:bluetooth",
                              nullptr, nullptr, SW_SHOWNORMAL);
              }
            }
          }
          result->Success();
          return;
        }

        if (method == "openUrl" && args) {
          auto it = args->find(flutter::EncodableValue("url"));
          if (it != args->end()) {
            if (auto* s = std::get_if<std::string>(&it->second)) {
              if (s->rfind("https://", 0) == 0 || s->rfind("http://", 0) == 0) {
                std::wstring wurl = Utf8ToWide(*s);
                if (!wurl.empty()) {
                  ShellExecuteW(raw->hwnd, L"open", wurl.c_str(), nullptr,
                                nullptr, SW_SHOWNORMAL);
                }
              }
            }
          }
          result->Success();
          return;
        }

        result->NotImplemented();
      });
}

bool HandleMcastWindowMessage(HWND hwnd,
                              UINT message,
                              WPARAM /*wparam*/,
                              LPARAM lparam,
                              LRESULT* result) {
  if (!g_state || g_state->hwnd != hwnd) return false;

  if (g_state->activate_instance_msg != 0 &&
      message == g_state->activate_instance_msg) {
    if (g_state->hidden_in_tray) {
      RestoreFromTray(g_state.get());
    } else {
      if (IsIconic(hwnd)) {
        ShowWindow(hwnd, SW_RESTORE);
      } else {
        ShowWindow(hwnd, SW_SHOW);
      }
      SetForegroundWindow(hwnd);
      BringWindowToTop(hwnd);
    }
    if (result) *result = 0;
    return true;
  }

  if (message == WM_ENTERSIZEMOVE) {
    RECT cur{};
    GetWindowRect(hwnd, &cur);
    g_state->size_move_start_x = cur.left;
    g_state->size_move_start_y = cur.top;
    g_state->in_size_move = true;
    return false;
  }

  if (message == WM_EXITSIZEMOVE) {
    if (g_state->in_size_move) {
      g_state->in_size_move = false;
      RECT after{};
      GetWindowRect(hwnd, &after);
      if (g_state->is_landscape &&
          (std::abs(after.left - g_state->size_move_start_x) > 2 ||
           std::abs(after.top - g_state->size_move_start_y) > 2)) {
        g_state->moved_in_landscape = true;
      }
    }
    return false;
  }

  if (message == WM_CLOSE) {
    if (!g_state->force_close && g_state->close_to_tray) {
      HideToTray(g_state.get());
      if (result) *result = 0;
      return true;
    }
    RemoveTrayIcon(g_state.get());
    return false;
  }

  if (message == kWmTrayIcon) {
    UINT evt = LOWORD(static_cast<DWORD_PTR>(lparam));
    if (evt == WM_LBUTTONUP || evt == WM_LBUTTONDBLCLK) {
      RestoreFromTray(g_state.get());
    } else if (evt == WM_RBUTTONUP || evt == WM_CONTEXTMENU) {
      ShowTrayMenu(g_state.get());
    }
    if (result) *result = 0;
    return true;
  }

  if (g_state->taskbar_created_msg != 0 &&
      message == g_state->taskbar_created_msg && g_state->hidden_in_tray) {
    g_state->tray_added = false;
    EnsureTrayIcon(g_state.get());
    if (result) *result = 0;
    return true;
  }

  return false;
}

void CleanupMcastPlugin() {
  g_state.reset();
}
