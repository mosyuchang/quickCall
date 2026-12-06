import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickCall/main.dart';

void main() {
  testWidgets('App renders the home page', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    expect(find.text('quickCall'), findsOneWidget);
    expect(find.text('Flutter project is ready'), findsOneWidget);
  });
}
