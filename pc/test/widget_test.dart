import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcast_pc/main.dart';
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
}
