import 'package:flutter_test/flutter_test.dart';
import 'package:mcast_mobile/main.dart';

void main() {
  testWidgets('renders MCAST mobile shell', (tester) async {
    await tester.pumpWidget(const McastMobileApp());
    expect(find.text('MCAST'), findsOneWidget);
    expect(find.text('连接电脑'), findsOneWidget);
  });
}
