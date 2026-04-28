import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gardening_app/main.dart';

void main() {
  testWidgets('shows auth screen when logged out', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: GardeningApp()));

    expect(find.text('Login / Register'), findsOneWidget);
    expect(find.text('Layout'), findsNothing);
  });
}
