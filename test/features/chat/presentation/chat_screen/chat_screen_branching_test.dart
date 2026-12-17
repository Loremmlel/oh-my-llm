import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/features/chat/application/generation/chat_generation_lifecycle.dart';
import 'package:oh_my_llm/features/chat/domain/chat_error_messages.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/messages/bubble/chat_message_bubble.dart';

import 'chat_screen_test_helpers.dart';

void main() {
  testWidgets('重试回复显示新版本，通过上一版本入口可恢复原回复', (tester) async {
    final fakeClient = FakeChatGenerationClient()
      ..enqueueChunks(['首次回复'])
      ..enqueueChunks(['重试后回复']);

    await pumpChatScreen(tester, fakeClient: fakeClient);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );

    await sendMessage(tester, '测试重试分支');
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '保留兄弟版本用例首轮生成完成',
    );

    await tester.tap(find.byTooltip('重试回复'));
    await tester.pump();
    expect(enteringMessageOffsets(tester), [8.0], reason: '仅新的助手版本入场');
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '保留兄弟版本用例重试生成完成',
    );
    expect(find.textContaining('重试后回复'), findsWidgets);
    expect(find.textContaining('首次回复'), findsNothing);
    expect(find.text('2/2'), findsOneWidget);
    expect(fakeClient.lastRequestMessages.map((message) => message.content), [
      '测试重试分支',
    ]);

    await tester.tap(find.byTooltip('上一版本'));
    // 树版本切换是同步状态变更，单帧渲染即可。
    await tester.pump();

    expect(find.textContaining('首次回复'), findsWidgets);
    expect(enteringMessageOffsets(tester), isEmpty);
  });

  testWidgets('失败请求显示内联错误，重试恢复后不残留空的兄弟版本', (tester) async {
    final fakeClient = FakeChatGenerationClient()
      ..enqueueError(LlmException('HTTP 503: unavailable'))
      ..enqueueChunks(['重试恢复成功']);

    await pumpChatScreen(tester, fakeClient: fakeClient);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );

    await sendMessage(tester, '先触发一次错误');
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.failed,
      description: '错误请求进入失败终态',
    );

    expect(find.textContaining('HTTP 503: unavailable'), findsWidgets);
    expect(find.textContaining(ChatErrorMessages.emptyReply), findsNothing);
    expect(find.text('2/2'), findsNothing);

    final retry = find.byTooltip('重试回复').last;
    await tester.ensureVisible(retry);
    await tester.pump();
    expect(retry.hitTestable(), findsOneWidget);
    await tester.tap(retry);
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '错误恢复重试生成完成',
    );

    expect(find.textContaining('重试恢复成功'), findsWidgets);
    expect(find.text('2/2'), findsNothing);
  });

  testWidgets('编辑用户消息提交新分支，切回旧版可恢复原后续对话', (tester) async {
    final fakeClient = FakeChatGenerationClient()
      ..enqueueChunks(['原始回复一'])
      ..enqueueChunks(['原始回复二'])
      ..enqueueChunks(['编辑后回复一']);

    await pumpChatScreen(tester, fakeClient: fakeClient);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );

    await sendMessage(tester, '原始用户1');
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '根分支用例首轮生成完成',
    );
    await sendMessage(tester, '原始用户2');
    expect(enteringMessageOffsets(tester), unorderedEquals([8.0, 4.0]));
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '根分支用例第二轮生成完成',
    );
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ChatMessageBubble, '原始用户1'),
        matching: find.byTooltip('编辑消息'),
      ),
    );
    await tester.pumpAndSettle();
    await sendMessage(tester, '编辑后的用户1');
    expect(enteringMessageOffsets(tester), unorderedEquals([8.0, 4.0]));
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '根分支编辑后重算完成',
    );

    expect(find.textContaining('编辑后的用户1'), findsWidgets);
    expect(find.textContaining('编辑后回复一'), findsWidgets);
    expect(find.textContaining('原始用户2'), findsNothing);
    expect(find.text('2/2'), findsOneWidget);

    await tester.tap(find.byTooltip('上一版本'));
    // 树版本切换是同步状态变更，单帧渲染即可。
    await tester.pump();

    expect(find.textContaining('原始用户1'), findsWidgets);
    expect(find.textContaining('原始用户2'), findsWidgets);
    expect(find.textContaining('原始回复二'), findsWidgets);
    expect(enteringMessageOffsets(tester), isEmpty, reason: '切回较长的旧分支不重播');
  });

  testWidgets('删除当前分支保留旧回复，再删除全部版本清空所有回复', (tester) async {
    final fakeClient = FakeChatGenerationClient()
      ..enqueueChunks(['首次回复'])
      ..enqueueChunks(['重试后回复'])
      ..enqueueChunks(['再次重试回复']);

    await pumpChatScreen(tester, fakeClient: fakeClient);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );
    await sendMessage(tester, '测试删除弹窗');
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '删除场景首轮生成完成',
    );
    await tester.tap(find.byTooltip('重试回复'));
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '删除场景重试生成完成',
    );
    await tester.tap(find.byTooltip('消息操作').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除消息'));
    await tester.pumpAndSettle();

    expect(find.text('删除哪个范围？'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '删除当前分支'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '删除全部版本'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '删除当前分支'));
    await tester.pumpAndSettle();

    expect(find.textContaining('首次回复'), findsWidgets);
    expect(find.textContaining('重试后回复'), findsNothing);
    expect(find.text('1/1'), findsNothing);
    await tester.tap(find.byTooltip('重试回复'));
    await waitForChatGeneration(
      tester,
      container,
      (state) => state.generation?.phase == ChatGenerationPhase.succeeded,
      description: '删除旧分支后再次生成兄弟版本',
    );
    expect(find.text('2/2'), findsOneWidget);
    await tester.tap(find.byTooltip('消息操作').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除消息'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '删除全部版本'));
    await tester.pumpAndSettle();

    expect(find.textContaining('首次回复'), findsNothing);
    expect(find.textContaining('重试后回复'), findsNothing);
    expect(find.textContaining('再次重试回复'), findsNothing);
    expect(find.textContaining('测试删除弹窗'), findsWidgets);
  });

  testWidgets('空回复显示空回复提示', (tester) async {
    final fakeClient = FakeChatGenerationClient()
      // 空字符串 chunk 触发空回复路径（anyChunkYielded=true + content 为空）
      ..enqueueChunks(['']);

    await pumpChatScreen(tester, fakeClient: fakeClient);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );

    await sendMessage(tester, '触发空回复');
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.emptyReply,
      description: '空回复进入空回复终态',
    );

    expect(find.textContaining(ChatErrorMessages.emptyReply), findsOneWidget);
  });
}
