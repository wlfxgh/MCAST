import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mcast_shared/mcast_shared.dart';

typedef _CreateC = Pointer<Void> Function();
typedef _CreateD = Pointer<Void> Function();
typedef _DestroyC = Void Function(Pointer<Void>);
typedef _DestroyD = void Function(Pointer<Void>);
typedef _StartC = Void Function(Pointer<Void>);
typedef _StartD = void Function(Pointer<Void>);
typedef _SetStateCbC = Void Function(Pointer<Void>, Pointer<NativeFunction<Void Function(IntPtr)>>, IntPtr);
typedef _SetStateCbD = void Function(Pointer<Void>, Pointer<NativeFunction<Void Function(IntPtr)>>, int);
typedef _SnapshotC = Pointer<Utf8> Function(Pointer<Void>);
typedef _SnapshotD = Pointer<Utf8> Function(Pointer<Void>);
typedef _FreeStrC = Void Function(Pointer<Utf8>);
typedef _FreeStrD = void Function(Pointer<Utf8>);
typedef _SendBufC = Void Function(Pointer<Void>, Pointer<Uint8>, IntPtr);
typedef _SendBufD = void Function(Pointer<Void>, Pointer<Uint8>, int);
typedef _ToggleOptC = Void Function(Pointer<Void>, Uint32);
typedef _ToggleOptD = void Function(Pointer<Void>, int);
typedef _SetBoolC = Void Function(Pointer<Void>, Bool);
typedef _SetBoolD = void Function(Pointer<Void>, bool);
typedef _SetU16C = Void Function(Pointer<Void>, Uint16);
typedef _SetU16D = void Function(Pointer<Void>, int);
typedef _SetU16PairC = Void Function(Pointer<Void>, Uint16, Uint16);
typedef _SetU16PairD = void Function(Pointer<Void>, int, int);
typedef _SwitchChC = Void Function(Pointer<Void>, Uint8);
typedef _SwitchChD = void Function(Pointer<Void>, int);
typedef _VoidOpC = Void Function(Pointer<Void>);
typedef _VoidOpD = void Function(Pointer<Void>);
typedef _UnpairC = Void Function(Pointer<Void>, Pointer<Utf8>);
typedef _UnpairD = void Function(Pointer<Void>, Pointer<Utf8>);
typedef _CancelFileC = Void Function(Pointer<Void>, Uint32);
typedef _CancelFileD = void Function(Pointer<Void>, int);

/// Thin Dart FFI binding over `mcast_pc_native.dll`.
class PcBridge {
  PcBridge._(DynamicLibrary lib)
      : _create = lib.lookupFunction<_CreateC, _CreateD>('mcast_pc_create'),
        _destroy = lib.lookupFunction<_DestroyC, _DestroyD>('mcast_pc_destroy'),
        _start = lib.lookupFunction<_StartC, _StartD>('mcast_pc_start'),
        _setStateCb = lib.lookupFunction<_SetStateCbC, _SetStateCbD>('mcast_pc_set_state_callback'),
        _snapshot = lib.lookupFunction<_SnapshotC, _SnapshotD>('mcast_pc_snapshot_json'),
        _freeStr = lib.lookupFunction<_FreeStrC, _FreeStrD>('mcast_pc_free_string'),
        _sendControl = lib.lookupFunction<_SendBufC, _SendBufD>('mcast_pc_send_control'),
        _sendMove = lib.lookupFunction<_SendBufC, _SendBufD>('mcast_pc_send_move'),
        _toggleOption = lib.lookupFunction<_ToggleOptC, _ToggleOptD>('mcast_pc_toggle_option'),
        _setAlwaysOnTop = lib.lookupFunction<_SetBoolC, _SetBoolD>('mcast_pc_set_always_on_top'),
        _setSwapNavKeys = lib.lookupFunction<_SetBoolC, _SetBoolD>('mcast_pc_set_swap_nav_keys'),
        _setCloseToTray = lib.lookupFunction<_SetBoolC, _SetBoolD>('mcast_pc_set_close_to_tray'),
        _setRememberWindowSize = lib.lookupFunction<_SetBoolC, _SetBoolD>('mcast_pc_set_remember_window_size'),
        _setWindowIdleSize = lib.lookupFunction<_SetU16PairC, _SetU16PairD>('mcast_pc_set_window_idle_size'),
        _setWindowLiveLong = lib.lookupFunction<_SetU16C, _SetU16D>('mcast_pc_set_window_live_long'),
        _resetWindowSize = lib.lookupFunction<_VoidOpC, _VoidOpD>('mcast_pc_reset_window_size'),
        _setThemeMode = lib.lookupFunction<_SwitchChC, _SwitchChD>('mcast_pc_set_theme_mode'),
        _setThemeStyle = lib.lookupFunction<_SwitchChC, _SwitchChD>('mcast_pc_set_theme_style'),
        _setLanguage = lib.lookupFunction<_SwitchChC, _SwitchChD>('mcast_pc_set_language'),
        _setResolution = lib.lookupFunction<_SetU16C, _SetU16D>('mcast_pc_set_resolution'),
        _setTransportMode = lib.lookupFunction<_SwitchChC, _SwitchChD>('mcast_pc_set_transport_mode'),
        _setFileOnly = lib.lookupFunction<_SetBoolC, _SetBoolD>('mcast_pc_set_file_only'),
        _requestStartCast = lib.lookupFunction<_VoidOpC, _VoidOpD>('mcast_pc_request_start_cast'),
        _setHotspot = lib.lookupFunction<_SetBoolC, _SetBoolD>('mcast_pc_set_hotspot'),
        _switchChannel = lib.lookupFunction<_SwitchChC, _SwitchChD>('mcast_pc_switch_channel'),
        _dismissNotice = lib.lookupFunction<_VoidOpC, _VoidOpD>('mcast_pc_dismiss_notice'),
        _pullClipboard = lib.lookupFunction<_VoidOpC, _VoidOpD>('mcast_pc_pull_clipboard'),
        _syncClipboardOut = lib.lookupFunction<_VoidOpC, _VoidOpD>('mcast_pc_sync_clipboard_out'),
        _disconnect = lib.lookupFunction<_VoidOpC, _VoidOpD>('mcast_pc_disconnect'),
        _unpairPeer = lib.lookupFunction<_UnpairC, _UnpairD>('mcast_pc_unpair_peer'),
        _sendFile = lib.lookupFunction<_UnpairC, _UnpairD>('mcast_pc_send_file'),
        _cancelFile = lib.lookupFunction<_CancelFileC, _CancelFileD>('mcast_pc_cancel_file'),
        _exportLogs = lib.lookupFunction<_SnapshotC, _SnapshotD>('mcast_pc_export_logs') {
    _ptr = _create();
    _stateCallable = NativeCallable<Void Function(IntPtr)>.listener(_onNativeState);
    _setStateCb(_ptr, _stateCallable!.nativeFunction, 0);
  }

  static PcBridge? tryOpen() {
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final candidate = '$exeDir${Platform.pathSeparator}mcast_pc_native.dll';
      final lib = File(candidate).existsSync()
          ? DynamicLibrary.open(candidate)
          : DynamicLibrary.open('mcast_pc_native.dll');
      return PcBridge._(lib);
    } catch (_) {
      return null;
    }
  }

  final _CreateD _create;
  final _DestroyD _destroy;
  final _StartD _start;
  final _SetStateCbD _setStateCb;
  final _SnapshotD _snapshot;
  final _FreeStrD _freeStr;
  final _SendBufD _sendControl;
  final _SendBufD _sendMove;
  final _ToggleOptD _toggleOption;
  final _SetBoolD _setAlwaysOnTop;
  final _SetBoolD _setSwapNavKeys;
  final _SetBoolD _setCloseToTray;
  final _SetBoolD _setRememberWindowSize;
  final _SetU16PairD _setWindowIdleSize;
  final _SetU16D _setWindowLiveLong;
  final _VoidOpD _resetWindowSize;
  final _SwitchChD _setThemeMode;
  final _SwitchChD _setThemeStyle;
  final _SwitchChD _setLanguage;
  final _SetU16D _setResolution;
  final _SwitchChD _setTransportMode;
  final _SetBoolD _setFileOnly;
  final _VoidOpD _requestStartCast;
  final _SetBoolD _setHotspot;
  final _SwitchChD _switchChannel;
  final _VoidOpD _dismissNotice;
  final _VoidOpD _pullClipboard;
  final _VoidOpD _syncClipboardOut;
  final _VoidOpD _disconnect;
  final _UnpairD _unpairPeer;
  final _UnpairD _sendFile;
  final _CancelFileD _cancelFile;
  final _SnapshotD _exportLogs;

  late final Pointer<Void> _ptr;
  NativeCallable<Void Function(IntPtr)>? _stateCallable;
  final _controller = StreamController<McastSnapshot>.broadcast();
  bool _disposed = false;

  int get pointerAddress => _ptr.address;
  Stream<McastSnapshot> get stream => _controller.stream;

  void start() {
    if (_disposed) return;
    _start(_ptr);
    _onNativeState(0);
  }

  void _onNativeState(int _) {
    if (_disposed) return;
    final snap = snapshot();
    if (!_controller.isClosed) {
      _controller.add(snap);
    }
  }

  McastSnapshot snapshot() {
    if (_disposed) return const McastSnapshot();
    final cstr = _snapshot(_ptr);
    if (cstr == nullptr) return const McastSnapshot();
    try {
      final raw = cstr.toDartString();
      return McastSnapshot.fromJsonString(raw);
    } finally {
      _freeStr(cstr);
    }
  }

  void _sendBytes(_SendBufD fn, Uint8List bytes) {
    if (_disposed || bytes.isEmpty) return;
    final p = malloc<Uint8>(bytes.length);
    try {
      p.asTypedList(bytes.length).setAll(0, bytes);
      fn(_ptr, p, bytes.length);
    } finally {
      malloc.free(p);
    }
  }

  void sendControl(Uint8List bytes) => _sendBytes(_sendControl, bytes);
  void sendMove(Uint8List bytes) => _sendBytes(_sendMove, bytes);

  void toggleOption(int bit) {
    if (!_disposed) _toggleOption(_ptr, bit);
  }

  void setAlwaysOnTop(bool on) {
    if (!_disposed) _setAlwaysOnTop(_ptr, on);
  }

  void setSwapNavKeys(bool on) {
    if (!_disposed) _setSwapNavKeys(_ptr, on);
  }

  void setCloseToTray(bool on) {
    if (!_disposed) _setCloseToTray(_ptr, on);
  }

  void setRememberWindowSize(bool on) {
    if (!_disposed) _setRememberWindowSize(_ptr, on);
  }

  void setWindowIdleSize(int w, int h) {
    if (!_disposed) _setWindowIdleSize(_ptr, w, h);
  }

  void setWindowLiveLong(int longEdge) {
    if (!_disposed) _setWindowLiveLong(_ptr, longEdge);
  }

  void resetWindowSize() {
    if (!_disposed) _resetWindowSize(_ptr);
  }

  void setThemeMode(int mode) {
    if (!_disposed) _setThemeMode(_ptr, mode);
  }

  void setThemeStyle(int style) {
    if (!_disposed) _setThemeStyle(_ptr, style);
  }

  void setLanguage(int lang) {
    if (!_disposed) _setLanguage(_ptr, lang);
  }

  void setResolution(int maxShort) {
    if (!_disposed) _setResolution(_ptr, maxShort);
  }

  void setTransportMode(int mode) {
    if (!_disposed) _setTransportMode(_ptr, mode);
  }

  void setFileOnly(bool on) {
    if (!_disposed) _setFileOnly(_ptr, on);
  }

  void requestStartCast() {
    if (!_disposed) _requestStartCast(_ptr);
  }

  void setHotspot(bool on) {
    if (!_disposed) _setHotspot(_ptr, on);
  }

  void switchChannel(int mode) {
    if (!_disposed) _switchChannel(_ptr, mode);
  }

  void dismissNotice() {
    if (!_disposed) _dismissNotice(_ptr);
  }

  void pullClipboard() {
    if (!_disposed) _pullClipboard(_ptr);
  }

  void syncClipboardOut() {
    if (!_disposed) _syncClipboardOut(_ptr);
  }

  void disconnect() {
    if (!_disposed) _disconnect(_ptr);
  }

  void unpairPeer(String shortHex) {
    if (_disposed) return;
    final p = shortHex.toNativeUtf8();
    try {
      _unpairPeer(_ptr, p);
    } finally {
      malloc.free(p);
    }
  }

  void sendFile(String path) {
    if (_disposed || path.isEmpty) return;
    final p = path.toNativeUtf8();
    try {
      _sendFile(_ptr, p);
    } finally {
      malloc.free(p);
    }
  }

  void cancelFile(int id) {
    if (!_disposed) _cancelFile(_ptr, id);
  }

  String? exportLogs() {
    if (_disposed) return null;
    final cstr = _exportLogs(_ptr);
    if (cstr == nullptr) return null;
    try {
      return cstr.toDartString();
    } finally {
      _freeStr(cstr);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _setStateCb(_ptr, nullptr, 0);
    _stateCallable?.close();
    _destroy(_ptr);
    _controller.close();
  }
}
