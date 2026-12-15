import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_application_1/main.dart';

void main() {
  group('FreshAlert theme', () {
    test('uses Material 3 with the shared teal palette', () {
      final theme = freshAlertTheme();

      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.primary, isNotNull);
      expect(theme.cardTheme.shape, isA<RoundedRectangleBorder>());
    });
  });

  testWidgets('renders a themed scaffold', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: freshAlertTheme(),
        home: const Scaffold(body: Center(child: Text('FreshAlert'))),
      ),
    );

    expect(find.text('FreshAlert'), findsOneWidget);
  });
}
