#ifndef RUNNER_MCAST_PLUGIN_H_
#define RUNNER_MCAST_PLUGIN_H_

#include <flutter/flutter_engine.h>
#include <windows.h>
#include <shellapi.h>

constexpr const wchar_t kMcastActivateMsgName[] =
    L"MCAST_PC_ACTIVATE_INSTANCE_8E92C4A1";

// Registers the zero-copy DXGI shared texture and detached window MethodChannel
// (`mcast/pc_window`) on the given Flutter engine and top-level runner HWND.
void RegisterMcastPlugin(flutter::FlutterEngine* engine, HWND hwnd);

// Forwards dropped file paths from WM_DROPFILES to Flutter via `onFilesDropped`.
void HandleMcastDropFiles(HDROP hdrop);

// Handles WM_CLOSE close-to-tray interception, tray icon clicks/menu, and TaskbarCreated.
// Returns true if the message was handled and `*result` should be returned immediately.
bool HandleMcastWindowMessage(HWND hwnd,
                              UINT message,
                              WPARAM wparam,
                              LPARAM lparam,
                              LRESULT* result);

// Removes the system tray icon and releases plugin resources before window teardown.
void CleanupMcastPlugin();

#endif  // RUNNER_MCAST_PLUGIN_H_
