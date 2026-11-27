import 'package:flutter_test/flutter_test.dart';
import 'package:sandalbarunofb/main.dart';

void main() {
  testWidgets('App loads Login screen when unauthenticated', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text(storeName), findsOneWidget);
    expect(find.text('Masuk'), findsOneWidget);
  });
}
