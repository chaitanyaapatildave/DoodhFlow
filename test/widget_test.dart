import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:doodhdiary/main.dart';

void main() {
  testWidgets('DoodhFlow startup shows the splash branding',
      (WidgetTester tester) async {
    await tester.pumpWidget(const DoodhFlowApp());

    expect(find.text('DoodhFlow'), findsOneWidget);
    expect(find.text('Smart Milk. Simple Management.'), findsOneWidget);

    // Unmount before the splash timer fires so the test doesn't navigate to
    // LoginScreen (which needs a real Firebase instance). The splash guards
    // its navigation with `mounted`, so letting the timer elapse is safe.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
}
