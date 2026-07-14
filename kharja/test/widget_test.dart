import 'package:flutter_test/flutter_test.dart';
import 'package:kharja/main.dart';

void main() {
  testWidgets('App should render', (WidgetTester tester) async {
    await tester.pumpWidget(const KharjaApp());
    expect(find.text('Kharja'), findsOneWidget);
  });
}
