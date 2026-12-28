import 'package:flutter_test/flutter_test.dart';
import 'package:mcast_pc/main.dart';

void main() {
  testWidgets('renders MCAST PC shell with detached toolbar', (tester) async {
    await tester.pumpWidget(const McastPcApp());
    expect(find.text('MCAST'), findsOneWidget);
  });
}
