import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/messages/bubble/chat_message_bubble.dart';

import '../../../../../../helpers/fixtures.dart';

final _longReply = [
  'First paragraph',
  '**Second paragraph**',
  'Third paragraph',
  for (var i = 0; i < 80; i++) 'Paragraph number $i',
  'Last paragraph',
].join('\n\n');

Future<void> _pumpLongReply(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChatMessageBubble(
              message: TestFixtures.assistantMessage(
                id: 'long',
                content: _longReply,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('长回复的触控选择菜单可从首屏全选到未加载的末段', (tester) async {
    await _pumpLongReply(tester);
    final end = find.text('Last paragraph', findRichText: true);
    expect(end, findsNothing);
    await tester.longPress(find.text('First paragraph', findRichText: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(end, findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('长回复跨段拖选和全选复制覆盖未滚到的段落，复制消息保留 Markdown', (tester) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      if (call.method == 'Clipboard.getData') return {'text': copied};
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _pumpLongReply(tester);
    expect(find.text('Last paragraph', findRichText: true), findsNothing);
    final first = find.text('First paragraph', findRichText: true);
    final third = find.text('Third paragraph', findRichText: true);
    final start = tester.getTopLeft(first) + const Offset(6, 10);
    final end = tester.getTopLeft(third) + const Offset(100, 10);
    final mouse = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveTo(end);
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pump();
    expect(copied, contains('paragraph\nSecond paragraph\nThird'));
    expect(copied, isNot(contains('Last paragraph')));
    expect(find.text('Last paragraph', findRichText: true), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    // 两次快捷键之间可能没有新帧。
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Last paragraph', findRichText: true), findsOneWidget);
    expect(copied, _longReply.replaceAll('**', '').replaceAll('\n\n', '\n'));
    await tester.ensureVisible(find.byTooltip('复制消息'));
    await tester.tap(find.byTooltip('复制消息'));
    await tester.pumpAndSettle();
    expect(copied, _longReply);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('长用户消息先提供展开入口，再提供整条消息操作', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChatMessageBubble(
              message: TestFixtures.userMessage(
                id: 'long-user',
                content: '${'正文\n' * 24}最后一行',
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('最后一行'), findsNothing);
    final controls = tester.semantics
        .simulatedAccessibilityTraversal()
        .map((node) => node.label)
        .where((label) => label == '展开全文' || label.contains('复制'));
    expect(controls.first, '展开全文');
    await tester.ensureVisible(find.text('展开全文'));
    await tester.tap(find.text('展开全文'));
    await tester.pump();
    expect(find.text('收起内容'), findsOneWidget);
    expect(find.textContaining('最后一行'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
