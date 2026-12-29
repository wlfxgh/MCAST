import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcast_mobile/main.dart';

void main() {
  testWidgets('renders MCAST mobile shell', (tester) async {
    await tester.pumpWidget(const McastMobileApp());
    expect(find.text('MCAST'), findsOneWidget);
    expect(find.text('连接电脑'), findsOneWidget);
  });

  testWidgets(
    'built-in numeric keypad enters, edits, clears, submits, and cancels pairing code',
    (tester) async {
      const methodChannel = MethodChannel('mcast/mobile');
      const eventChannel = MethodChannel('mcast/mobile_events');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      final submittedCodes = <String>[];
      var disconnectCalls = 0;

      messenger.setMockMethodCallHandler(methodChannel, (call) async {
        switch (call.method) {
          case 'getState':
            return <String, Object>{
              'state': 2,
              'status': '请输入电脑上显示的配对码',
              'stats': '',
              'controlEnabled': true,
              'audioGranted': true,
              'pairIdShort': '',
            };
          case 'submitPairCode':
            final args = call.arguments as Map<Object?, Object?>;
            submittedCodes.add(args['code'] as String);
            return null;
          case 'disconnect':
            disconnectCalls++;
            return null;
          default:
            return null;
        }
      });
      messenger.setMockMethodCallHandler(eventChannel, (call) async => null);

      addTearDown(() {
        messenger.setMockMethodCallHandler(methodChannel, null);
        messenger.setMockMethodCallHandler(eventChannel, null);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final viewport in const [Size(360, 640), Size(423, 986)]) {
        submittedCodes.clear();
        disconnectCalls = 0;
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(const McastMobileApp(key: ValueKey('app')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // System IME must never be needed for pairing code input.
        expect(find.byType(TextField), findsNothing);
        expect(find.text('0/6'), findsOneWidget);

        // Enter 962629
        for (final d in const ['9', '6', '2', '6', '2', '9']) {
          await tester.ensureVisible(find.byKey(ValueKey('keypad-$d')));
          await tester.tap(find.byKey(ValueKey('keypad-$d')));
          await tester.pump();
        }
        expect(find.text('6/6'), findsOneWidget);

        // Backspace -> 5/6, then 0 -> 6/6
        await tester.tap(find.byKey(const ValueKey('keypad-backspace')));
        await tester.pump();
        expect(find.text('5/6'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('keypad-0')));
        await tester.pump();
        expect(find.text('6/6'), findsOneWidget);

        // Clear -> 0/6, submitting when incomplete does nothing
        await tester.tap(find.byKey(const ValueKey('keypad-clear')));
        await tester.pump();
        expect(find.text('0/6'), findsOneWidget);

        await tester.ensureVisible(find.byKey(const ValueKey('pair-submit')));
        await tester.tap(find.byKey(const ValueKey('pair-submit')));
        await tester.pump();
        expect(submittedCodes, isEmpty);

        // Enter 123456 and submit
        for (final d in const ['1', '2', '3', '4', '5', '6']) {
          await tester.ensureVisible(find.byKey(ValueKey('keypad-$d')));
          await tester.tap(find.byKey(ValueKey('keypad-$d')));
          await tester.pump();
        }
        await tester.ensureVisible(find.byKey(const ValueKey('pair-submit')));
        await tester.tap(find.byKey(const ValueKey('pair-submit')));
        await tester.pump();
        expect(submittedCodes, ['123456']);

        // Cancel calls disconnect
        await tester.ensureVisible(find.byKey(const ValueKey('pair-cancel')));
        await tester.tap(find.byKey(const ValueKey('pair-cancel')));
        await tester.pump();
        expect(disconnectCalls, 1);

        // Mount fresh widget before testing the next viewport size.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    },
  );

  testWidgets('mobile about dialog shows releases button and opens URL', (tester) async {
    const methodChannel = MethodChannel('mcast/mobile');
    const eventChannel = MethodChannel('mcast/mobile_events');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    String? openedUrl;
    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      if (call.method == 'getState') {
        return <String, Object>{
          'state': 0,
          'status': '未连接',
          'stats': '',
          'controlEnabled': true,
          'audioGranted': true,
          'pairIdShort': '',
          'fileStatus': '',
        };
      }
      if (call.method == 'openUrl') {
        final args = call.arguments as Map<Object?, Object?>;
        openedUrl = args['url'] as String?;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(eventChannel, (call) async => null);

    addTearDown(() {
      messenger.setMockMethodCallHandler(methodChannel, null);
      messenger.setMockMethodCallHandler(eventChannel, null);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    tester.view.physicalSize = const Size(423, 986);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(const McastMobileApp());
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('mobile-about-btn')));
    await tester.tap(find.byKey(const ValueKey('mobile-about-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('v0.3.0'), findsOneWidget);
    expect(find.text('前往发布页'), findsOneWidget);
    expect(find.text('wlfxgh'), findsNothing);
    expect(find.text('MIT License'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mobile-open-releases')));
    await tester.pump();
    expect(openedUrl, 'https://github.com/wlfxgh/MCAST/releases');
  });

  testWidgets('mobile transport mode switcher and built-in IPv4 keypad work without TextField', (tester) async {
    const methodChannel = MethodChannel('mcast/mobile');
    const eventChannel = MethodChannel('mcast/mobile_events');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    int mode = 0;
    String manualIp = '';
    final calledMethods = <String>[];

    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      calledMethods.add(call.method);
      switch (call.method) {
        case 'getState':
          return <String, Object>{
            'state': 0,
            'status': '未连接',
            'stats': '',
            'controlEnabled': true,
            'audioGranted': true,
            'pairIdShort': '',
            'fileStatus': '',
            'transportMode': mode,
            'manualIp': manualIp,
            'hotspotActive': false,
            'hotspotSsid': '',
            'hotspotPass': '',
            'hotspotError': '',
          };
        case 'setTransportMode':
          mode = (call.arguments as Map<Object?, Object?>)['mode'] as int;
          return null;
        case 'setManualIp':
          manualIp = (call.arguments as Map<Object?, Object?>)['ip'] as String;
          return null;
        default:
          return null;
      }
    });
    messenger.setMockMethodCallHandler(eventChannel, (call) async => null);

    addTearDown(() {
      messenger.setMockMethodCallHandler(methodChannel, null);
      messenger.setMockMethodCallHandler(eventChannel, null);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    tester.view.physicalSize = const Size(423, 986);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(const McastMobileApp());
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('mobile-mode-1')));
    await tester.tap(find.byKey(const ValueKey('mobile-mode-1')));
    await tester.pump();
    expect(mode, 1);

    // Remount with LAN mode state returned by mock native side.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(const McastMobileApp());
    await tester.pump();

    expect(find.text('自动发现'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('mobile-manual-ip-btn')));
    await tester.tap(find.byKey(const ValueKey('mobile-manual-ip-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Must never depend on system IME TextField.
    expect(find.byType(TextField), findsNothing);

    // Invalid IP rejected first.
    for (final ch in '999.1.1.1'.split('')) {
      final k = ch == '.' ? 'ip-key-dot' : 'ip-key-$ch';
      await tester.tap(find.byKey(ValueKey(k)));
      await tester.pump();
    }
    await tester.tap(find.byKey(const ValueKey('ip-confirm')));
    await tester.pump();
    expect(find.text('请输入有效的 IPv4 地址'), findsOneWidget);
    expect(manualIp, '');

    // Clear and enter valid IPv4 192.168.0.103
    for (int i = 0; i < 9; i++) {
      await tester.tap(find.byKey(const ValueKey('ip-key-backspace')));
    }
    await tester.pump();
    for (final ch in '192.168.0.103'.split('')) {
      final k = ch == '.' ? 'ip-key-dot' : 'ip-key-$ch';
      await tester.tap(find.byKey(ValueKey(k)));
      await tester.pump();
    }
    expect(find.text('格式有效'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ip-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(manualIp, '192.168.0.103');
  });

  testWidgets('mobile hotspot mode displays credentials and toggles hotspot', (tester) async {
    const methodChannel = MethodChannel('mcast/mobile');
    const eventChannel = MethodChannel('mcast/mobile_events');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    var hotspotActive = false;
    final calls = <String>[];

    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      calls.add(call.method);
      if (call.method == 'getState') {
        return <String, Object>{
          'state': 0,
          'status': '未连接',
          'stats': '',
          'controlEnabled': true,
          'audioGranted': true,
          'pairIdShort': '',
          'fileStatus': '',
          'transportMode': 2,
          'manualIp': '',
          'hotspotActive': hotspotActive,
          'hotspotSsid': hotspotActive ? 'AndroidShare_1234' : '',
          'hotspotPass': hotspotActive ? 'mcast9999' : '',
          'hotspotError': '',
        };
      }
      return null;
    });
    messenger.setMockMethodCallHandler(eventChannel, (call) async => null);

    addTearDown(() {
      messenger.setMockMethodCallHandler(methodChannel, null);
      messenger.setMockMethodCallHandler(eventChannel, null);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    tester.view.physicalSize = const Size(423, 986);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(const McastMobileApp());
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('mobile-hotspot-start')));
    await tester.tap(find.byKey(const ValueKey('mobile-hotspot-start')));
    await tester.pump();
    expect(calls, contains('startHotspot'));

    hotspotActive = true;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(const McastMobileApp());
    await tester.pump();
    expect(find.text('AndroidShare_1234'), findsOneWidget);
    expect(find.text('mcast9999'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('mobile-hotspot-stop')));
    await tester.tap(find.byKey(const ValueKey('mobile-hotspot-stop')));
    await tester.pump();
    expect(calls, contains('stopHotspot'));
  });

  testWidgets('mobile theme switcher toggles light/dark/system and renders dark mode cleanly', (tester) async {
    const methodChannel = MethodChannel('mcast/mobile');
    const eventChannel = MethodChannel('mcast/mobile_events');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    final setThemes = <int>[];
    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      if (call.method == 'getState') {
        return <String, Object>{
          'state': 0,
          'status': '未连接',
          'stats': '',
          'controlEnabled': true,
          'audioGranted': true,
          'pairIdShort': '',
          'fileStatus': '',
          'transportMode': 1,
          'manualIp': '',
          'themeMode': 0,
          'hotspotActive': false,
          'hotspotSsid': '',
          'hotspotPass': '',
          'hotspotError': '',
        };
      }
      if (call.method == 'setThemeMode') {
        setThemes.add((call.arguments as Map<Object?, Object?>)['mode'] as int);
      }
      return null;
    });
    messenger.setMockMethodCallHandler(eventChannel, (call) async => null);

    addTearDown(() {
      messenger.setMockMethodCallHandler(methodChannel, null);
      messenger.setMockMethodCallHandler(eventChannel, null);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    tester.view.physicalSize = const Size(423, 986);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(const McastMobileApp());
    await tester.pump();

    expect(find.text('外观主题'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('mobile-theme-1')));
    await tester.tap(find.byKey(const ValueKey('mobile-theme-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mobile-theme-2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // Also open built-in IPv4 keypad in dark mode and ensure zero exceptions.
    await tester.ensureVisible(find.byKey(const ValueKey('mobile-manual-ip-btn')));
    await tester.tap(find.byKey(const ValueKey('mobile-manual-ip-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('手动输入电脑 IP'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ip-clear-auto')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.ensureVisible(find.byKey(const ValueKey('mobile-theme-0')));
    await tester.tap(find.byKey(const ValueKey('mobile-theme-0')));
    await tester.pump();

    expect(setThemes, [1, 2, 0]);
    expect(tester.takeException(), isNull);
  });
}
