import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/reasoning_panel.dart';

import '../../helpers/async/widget_test_animation.dart';

Widget _wrap(String content, {bool isStreaming = false}) {
  return MaterialApp(
    home: Scaffold(
      body: ReasoningPanel(content: content, isStreaming: isStreaming),
    ),
  );
}

void main() {
  testWidgets('展开完成后内容变高立即生效，收起中再次展开从当前高度继续', (tester) async {
    Widget panel(bool visible, double height) => MaterialApp(
      home: Center(
        child: AppExpandTransition(
          visible: visible,
          builder: (_) => SizedBox(height: height, width: 100),
        ),
      ),
    );
    double height() => tester.getSize(find.byType(AppExpandTransition)).height;
    await tester.pumpWidget(panel(false, 40));
    await tester.pumpWidget(panel(true, 40));
    await tester.pumpAndSettle();
    expect(height(), 40);
    await tester.pumpWidget(panel(true, 120));
    expect(height(), 120);
    await tester.pumpWidget(panel(false, 120));
    await tester.pump(AppAnimations.panelTransition ~/ 2);
    final midway = height();
    expect(midway, inExclusiveRange(0, 120));
    await tester.pumpWidget(panel(true, 120));
    expect(height(), midway);
    await tester.pumpAndSettle();
    expect(height(), 120);
  });

  group('ReasoningPanel 语义', () {
    testWidgets('展开后流式推理连续更新，收起后内容不可见', (tester) async {
      await tester.pumpWidget(_wrap('第一段', isStreaming: true));
      await tester.tap(find.text('深度思考'));
      await tester.pump();
      await pumpStreamMarkdownRefresh(tester);

      expect(find.text('第一段'), findsOneWidget);

      await tester.pumpWidget(_wrap('第一段第二段', isStreaming: true));
      await pumpStreamMarkdownRefresh(tester);
      expect(find.text('第一段第二段'), findsOneWidget);
      expect(find.text('· 6 字'), findsOneWidget);

      await tester.pumpWidget(_wrap('hello world', isStreaming: true));
      await pumpStreamMarkdownRefresh(tester);
      expect(find.text('· 2 字'), findsOneWidget);

      await tester.tap(find.text('深度思考'));
      await tester.pumpAndSettle();
      expect(find.text('hello world'), findsNothing);
    });
  });
}
