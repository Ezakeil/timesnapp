import 'package:flutter_test/flutter_test.dart';
import 'package:anti_fraud_timestamp_camera/main.dart' as app;

void main() {
  testWidgets('app starts', (WidgetTester tester) async {
    app.main();
    await tester.pumpAndSettle();
    expect(find.text('Camera viewport placeholder'), findsOneWidget);
  });
}
