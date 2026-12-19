// ignore: deprecated_member_use // Flutter 3.50 沿用 SDK 内置 Material
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:loopway_app/theme/loopway_theme.dart';

void main() {
  testWidgets('圈途深色主题可渲染品牌文字', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: LoopwayTheme.dark,
        home: const Scaffold(body: Center(child: Text('圈途'))),
      ),
    );
    expect(find.text('圈途'), findsOneWidget);
    expect(LoopwayTheme.dark.scaffoldBackgroundColor, LoopwayColors.page);
  });
}
