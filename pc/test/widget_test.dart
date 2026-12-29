import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcast_pc/main.dart';
import 'package:mcast_pc/ui/about_popover.dart';
import 'package:mcast_pc/ui/file_popover.dart';
import 'package:mcast_pc/ui/floating_toolbar.dart';
import 'package:mcast_pc/ui/info_popover.dart';
import 'package:mcast_pc/ui/phone_frame.dart';
import 'package:mcast_pc/ui/settings_popover.dart';
import 'package:mcast_shared/mcast_shared.dart';

void main() {
  testWidgets('renders MCAST PC shell with detached toolbar', (tester) async {
    await tester.pumpWidget(const McastPcApp());
    expect(find.text('MCAST'), findsOneWidget);
  });

  testWidgets('top telemetry ticker displays all chips at narrow width without overflow', (tester) async {
    const snap = McastSnapshot(
      phase: 'streaming',
      streaming: true,
      linkFreq: 5180,
      linkOwner: 'pc',
      mbps: 12.3,
      fps: 60.0,
      rttMs: 14.0,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PhoneFrame(
              snapshot: snap,
              textureId: -1,
              width: 360,
              height: 620,
              onStartDrag: () {},
              onMinimize: () {},
              onClose: () {},
              onBack: () {},
              onHome: () {},
              onRecents: () {},
              onControl: (_) {},
              onMove: (_) {},
              onSyncClipboardOut: () {},
              onSwitchChannel: (_) {},
              onDismissNotice: () {},
              onSetTransportMode: (_) {},
              onToggleHotspot: (_) {},
            ),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('5G CH36'), findsOneWidget);
    expect(find.text('12.3 Mbps'), findsOneWidget);
    expect(find.text('60 fps · 14 ms'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Ensure ticker and scroll controller dispose cleanly.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('file popover renders active and completed transfers', (tester) async {
    const snap = McastSnapshot(
      phase: 'streaming',
      streaming: true,
      downloadDir: r'C:\Users\demo\Downloads\MCAST',
      transfers: [
        McastFileTransfer(
          id: 1,
          name: 'report.pdf',
          size: 4096,
          done: 2048,
          incoming: false,
          status: 'transferring',
        ),
        McastFileTransfer(
          id: 2,
          name: 'photo.jpg',
          size: 8192,
          done: 8192,
          incoming: true,
          status: 'done',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: FilePopover(
              snapshot: snap,
              onClose: () {},
              onPickFiles: () {},
              onOpenFolder: () {},
              onCancelFile: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('文件传输'), findsOneWidget);
    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('photo.jpg'), findsOneWidget);
    expect(find.text('已接收'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('about popover displays version and triggers releases callback', (tester) async {
    var releasesTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: AboutPopover(
              onClose: () {},
              onOpenReleases: () => releasesTapped = true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('v0.3.0'), findsOneWidget);
    expect(find.text('前往发布页'), findsOneWidget);
    expect(find.text('wlfxgh'), findsNothing);
    expect(find.text('MIT License'), findsNothing);
    await tester.tap(find.text('前往发布页'));
    await tester.pump();
    expect(releasesTapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('floating toolbar adapts cleanly to tall and short window heights', (tester) async {
    for (final h in const [760.0, 340.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: FloatingToolbar(
                snapshot: const McastSnapshot(),
                height: h,
                infoOpen: false,
                settingsOpen: false,
                filesOpen: false,
                aboutOpen: false,
                onToggleAudio: () {},
                onPullClipboard: () {},
                onToggleFiles: () {},
                onTogglePin: () {},
                onToggleInfo: () {},
                onToggleSettings: () {},
                onToggleAbout: () {},
                onDisconnect: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('idle frame switches transport modes and displays LAN IPs', (tester) async {
    int? pickedMode;
    const snap = McastSnapshot(
      phase: 'scanning',
      transportMode: McastTransportMode.lan,
      localIps: ['192.168.0.103'],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PhoneFrame(
              snapshot: snap,
              textureId: -1,
              width: 440,
              height: 620,
              onStartDrag: () {},
              onMinimize: () {},
              onClose: () {},
              onBack: () {},
              onHome: () {},
              onRecents: () {},
              onControl: (_) {},
              onMove: (_) {},
              onSyncClipboardOut: () {},
              onSwitchChannel: (_) {},
              onDismissNotice: () {},
              onSetTransportMode: (m) => pickedMode = m,
              onToggleHotspot: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('192.168.0.103'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pc-mode-2')));
    await tester.pump();
    expect(pickedMode, McastTransportMode.hotspot);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hotspot mode displays credentials and triggers start/stop callbacks', (tester) async {
    bool? lastToggle;
    const idleHotspot = McastSnapshot(
      phase: 'scanning',
      transportMode: McastTransportMode.hotspot,
      hotspotActive: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PhoneFrame(
              snapshot: idleHotspot,
              textureId: -1,
              width: 440,
              height: 620,
              onStartDrag: () {},
              onMinimize: () {},
              onClose: () {},
              onBack: () {},
              onHome: () {},
              onRecents: () {},
              onControl: (_) {},
              onMove: (_) {},
              onSyncClipboardOut: () {},
              onSwitchChannel: (_) {},
              onDismissNotice: () {},
              onSetTransportMode: (_) {},
              onToggleHotspot: (on) => lastToggle = on,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pc-hotspot-start')));
    await tester.pump();
    expect(lastToggle, isTrue);

    const activeHotspot = McastSnapshot(
      phase: 'scanning',
      transportMode: McastTransportMode.hotspot,
      hotspotActive: true,
      hotspotSsid: 'MCAST-HOTSPOT',
      hotspotPass: 'PASS5678',
      hotspotIp: '192.168.137.1',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PhoneFrame(
              snapshot: activeHotspot,
              textureId: -1,
              width: 440,
              height: 620,
              onStartDrag: () {},
              onMinimize: () {},
              onClose: () {},
              onBack: () {},
              onHome: () {},
              onRecents: () {},
              onControl: (_) {},
              onMove: (_) {},
              onSyncClipboardOut: () {},
              onSwitchChannel: (_) {},
              onDismissNotice: () {},
              onSetTransportMode: (_) {},
              onToggleHotspot: (on) => lastToggle = on,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('MCAST-HOTSPOT'), findsOneWidget);
    expect(find.text('PASS5678'), findsOneWidget);
    expect(find.text('192.168.137.1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pc-hotspot-stop')));
    await tester.pump();
    expect(lastToggle, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings popover toggles close-to-tray behavior and frame tooltip reflects it', (tester) async {
    bool? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SettingsPopover(
              snapshot: const McastSnapshot(closeToTray: false),
              onClose: () {},
              onToggleOption: (_) {},
              onToggleSwapNavKeys: () {},
              onSetCloseToTray: (on) => picked = on,
              onSetThemeMode: (_) {},
              onSetResolution: (_) {},
              onSetTransportMode: (_) {},
              onPullClipboard: () {},
              onSwitchChannel: (_) {},
              onUnpairPeer: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('关闭按钮行为'), findsOneWidget);
    expect(find.text('直接退出'), findsOneWidget);
    expect(find.text('收起到托盘'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('close-behavior-tray')));
    await tester.tap(find.byKey(const ValueKey('close-behavior-tray')));
    await tester.pump();
    expect(picked, isTrue);
    await tester.ensureVisible(find.byKey(const ValueKey('close-behavior-exit')));
    await tester.tap(find.byKey(const ValueKey('close-behavior-exit')));
    await tester.pump();
    expect(picked, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PhoneFrame(
              snapshot: const McastSnapshot(closeToTray: true),
              textureId: -1,
              width: 440,
              height: 620,
              onStartDrag: () {},
              onMinimize: () {},
              onClose: () {},
              onBack: () {},
              onHome: () {},
              onRecents: () {},
              onControl: (_) {},
              onMove: (_) {},
              onSyncClipboardOut: () {},
              onSwitchChannel: (_) {},
              onDismissNotice: () {},
              onSetTransportMode: (_) {},
              onToggleHotspot: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('收起到托盘'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings popover switches theme modes and all PC panels render in dark theme', (tester) async {
    int? pickedTheme;
    const snap = McastSnapshot(
      phase: 'scanning',
      transportMode: McastTransportMode.lan,
      localIps: ['192.168.1.100'],
      themeMode: McastThemeMode.dark,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: mcastTheme(),
        darkTheme: mcastDarkTheme(),
        themeMode: ThemeMode.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                PhoneFrame(
                  snapshot: snap,
                  textureId: -1,
                  width: 440,
                  height: 620,
                  onStartDrag: () {},
                  onMinimize: () {},
                  onClose: () {},
                  onBack: () {},
                  onHome: () {},
                  onRecents: () {},
                  onControl: (_) {},
                  onMove: (_) {},
                  onSyncClipboardOut: () {},
                  onSwitchChannel: (_) {},
                  onDismissNotice: () {},
                  onSetTransportMode: (_) {},
                  onToggleHotspot: (_) {},
                ),
                FloatingToolbar(
                  snapshot: snap,
                  height: 620,
                  infoOpen: false,
                  settingsOpen: true,
                  filesOpen: false,
                  aboutOpen: false,
                  onToggleAudio: () {},
                  onPullClipboard: () {},
                  onToggleFiles: () {},
                  onTogglePin: () {},
                  onToggleInfo: () {},
                  onToggleSettings: () {},
                  onToggleAbout: () {},
                  onDisconnect: () {},
                ),
                SettingsPopover(
                  snapshot: snap,
                  onClose: () {},
                  onToggleOption: (_) {},
                  onToggleSwapNavKeys: () {},
                  onSetCloseToTray: (_) {},
                  onSetThemeMode: (m) => pickedTheme = m,
                  onSetResolution: (_) {},
                  onSetTransportMode: (_) {},
                  onPullClipboard: () {},
                  onSwitchChannel: (_) {},
                  onUnpairPeer: (_) {},
                ),
                InfoPopover(snapshot: snap, onClose: () {}),
                FilePopover(
                  snapshot: snap,
                  onClose: () {},
                  onPickFiles: () {},
                  onOpenFolder: () {},
                  onCancelFile: (_) {},
                ),
                AboutPopover(onClose: () {}, onOpenReleases: () {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('主题模式'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pc-theme-1')));
    await tester.pump();
    expect(pickedTheme, McastThemeMode.light);
    await tester.tap(find.byKey(const ValueKey('pc-theme-2')));
    await tester.pump();
    expect(pickedTheme, McastThemeMode.dark);
    await tester.tap(find.byKey(const ValueKey('pc-theme-0')));
    await tester.pump();
    expect(pickedTheme, McastThemeMode.system);
    expect(tester.takeException(), isNull);
  });
}
