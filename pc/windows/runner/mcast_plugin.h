#ifndef RUNNER_MCAST_PLUGIN_H_
#define RUNNER_MCAST_PLUGIN_H_

#include <flutter/flutter_engine.h>
#include <windows.h>
#include <shellapi.h>

// Registers the zero-copy DXGI shared texture and detached window MethodChannel
// (`mcast/pc_window`) on the given Flutter engine and top-level runner HWND.
void RegisterMcastPlugin(flutter::FlutterEngine* engine, HWND hwnd);

// Forwards dropped file paths from WM_DROPFILES to Flutter via `onFilesDropped`.
void HandleMcastDropFiles(HDROP hdrop);

#endif  // RUNNER_MCAST_PLUGIN_H_
