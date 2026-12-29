import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcast_pc/main.dart';
import 'package:mcast_pc/ui/about_popover.dart';
import 'package:mcast_pc/ui/file_popover.dart';
import 'package:mcast_pc/ui/floating_toolbar.dart';
import 'package:mcast_pc/ui/phone_frame.dart';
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

    expect(find.text('v0.2.0'), findsOneWidget);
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
}
