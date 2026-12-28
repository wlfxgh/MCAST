#ifndef RUNNER_MCAST_PLUGIN_H_
#define RUNNER_MCAST_PLUGIN_H_

#include <flutter/flutter_engine.h>
#include <windows.h>

// Registers the zero-copy DXGI shared texture and detached window MethodChannel
// (`mcast/pc_window`) on the given Flutter engine and top-level runner HWND.
void RegisterMcastPlugin(flutter::FlutterEngine* engine, HWND hwnd);

#endif  // RUNNER_MCAST_PLUGIN_H_
