import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:oh_my_llm/app/router/app_router.dart';
import 'package:oh_my_llm/features/settings/application/worldbooks/world_books_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/worldbooks/world_book.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/worldbooks/world_book_editor.dart';

import '../../../helpers/fixtures.dart';
import '../../../helpers/test_harness.dart';

void main() {
  testWidgets('世界书从独立页签创建、排序停用并持久保存，删除明确确认', (tester) async {
    SharedPreferences.setMockInitialValues({'settings.tab.last_index': 6});
    final preferences = await SharedPreferences.getInstance();
    final router = createAppRouter(
      initialLocation: '/settings',
      videoPlayerBindingsFactory: () => throw StateError('本测试不打开视频'),
    );
    addTearDown(router.dispose);
    await pumpTestApp(tester, preferences: preferences, router: router);
    await tester.tap(find.text('新增世界书'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(AppTextField, '世界书名称'), '群岛');
    await tester.tap(find.text('新增条目'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(AppTextField, '标题'), '世界');
    await tester.enterText(
      find.widgetWithText(AppTextField, '正文'),
      '城市之间由帆船联系。',
    );
    await tester.tap(find.text('新增条目'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(AppTextField, '标题'), '人物');
    await tester.enterText(find.widgetWithText(AppTextField, '正文'), '人物设定');
    await tester.tap(find.text('启用条目'));
    await tester.tap(find.byTooltip('上移'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('2 个条目 · 1 个启用'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.text('新增世界书')),
    );
    final book = container.read(worldBooksProvider).single;
    expect(book.entries.map((entry) => entry.title), ['人物', '世界']);
    expect(book.entries.first.enabled, isFalse);
    await tester.tap(find.byTooltip('编辑 群岛'));
    await tester.pumpAndSettle();
    expect(find.text('人物设定'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('世界书操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除 群岛'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已有聊天记录保留'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(container.read(worldBooksProvider), isEmpty);
    expect(find.textContaining('还没有世界书'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏编辑失败保留正文，取消返回保护未保存修改', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/edit'),
              child: const Text('编辑'),
            ),
          ),
        ),
        GoRoute(
          path: '/edit',
          builder: (_, _) => WorldBookEditor(
            initialValue: TestFixtures.worldBook(
              entries: const [
                WorldBookEntry(id: 'entry', title: '规则', content: '原文'),
              ],
            ),
            onSubmit: (_) async => throw StateError('保存失败测试'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await pumpTestApp(
      tester,
      router: router,
      preferences: await SharedPreferences.getInstance(),
      viewportSize: const Size(390, 760),
    );
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(AppTextField, '正文'), '修改正文');
    final editableFinder = find.descendant(
      of: find.widgetWithText(AppTextField, '正文'),
      matching: find.byType(EditableText),
    );
    final originalState = tester.state<EditableTextState>(editableFinder);
    final originalSize = tester.getSize(editableFinder);
    const selectedValue = TextEditingValue(
      text: '修改正文',
      selection: TextSelection(baseOffset: 1, extentOffset: 3),
    );
    tester.testTextInput.updateEditingValue(selectedValue);
    for (final bottom in [360.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: bottom);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.state<EditableTextState>(editableFinder),
        same(originalState),
      );
      expect(originalState.widget.focusNode.hasFocus, isTrue);
      expect(originalState.widget.controller.value, selectedValue);
      expect(tester.getSize(editableFinder).width, originalSize.width);
      final render = originalState.renderEditable;
      final caret = render.getLocalRectForCaret(selectedValue.selection.extent);
      expect(
        render.localToGlobal(caret.bottomRight).dy,
        lessThan(760 - bottom),
      );
      expect(render.localToGlobal(caret.topLeft).dy, greaterThan(56));
    }
    tester.view.resetViewInsets();
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(find.textContaining('保存失败测试'), findsOneWidget);
    expect(find.text('修改正文'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的修改？'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消').last);
    await tester.pumpAndSettle();
    expect(find.text('修改正文'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃修改'));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('移动端进入世界书编辑页与切换长正文条目时不误聚焦也不强制跳底', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final longContent1 = List.generate(
      80,
      (i) => '条目一第 $i 行设定正文内容。',
    ).join('\n');
    final longContent2 = List.generate(
      80,
      (i) => '条目二第 $i 行设定正文内容。',
    ).join('\n');
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/edit'),
              child: const Text('打开世界书'),
            ),
          ),
        ),
        GoRoute(
          path: '/edit',
          builder: (_, _) => WorldBookEditor(
            initialValue: TestFixtures.worldBook(
              entries: [
                WorldBookEntry(id: 'e1', title: '条目一', content: longContent1),
                WorldBookEntry(id: 'e2', title: '条目二', content: longContent2),
              ],
            ),
            onSubmit: (_) async {},
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await pumpTestApp(
      tester,
      router: router,
      preferences: await SharedPreferences.getInstance(),
      viewportSize: const Size(390, 760),
    );

    await tester.tap(find.text('打开世界书'));
    await tester.pumpAndSettle();

    final scrollView = find.byKey(
      const ValueKey('settings-form-dialog-outer-scroll-view'),
    );
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: scrollView, matching: find.byType(Scrollable)).first,
    );
    final contentField = find.widgetWithText(AppTextField, '正文');
    final contentEditable = find.descendant(
      of: contentField,
      matching: find.byType(EditableText),
    );
    final contentState = tester.state<EditableTextState>(contentEditable);

    expect(contentState.widget.focusNode.hasFocus, isFalse);
    expect(scrollable.position.pixels, 0);

    // 点击随内容增高的正文静态标签，不抢焦点也不滚动。
    await tester.tap(find.text('正文'));
    await tester.pumpAndSettle();
    expect(contentState.widget.focusNode.hasFocus, isFalse);
    expect(scrollable.position.pixels, 0);

    // 非点击聚焦到多行正文时，无效选区应落到开头而不是跳到文末。
    contentState.widget.focusNode.requestFocus();
    await tester.pumpAndSettle();
    expect(contentState.widget.focusNode.hasFocus, isTrue);
    expect(contentState.widget.controller.selection.baseOffset, 0);

    // 滚动后通过紧凑下拉框切换条目：不应把焦点回弹到正文，且滚动位置回到顶部。
    scrollable.position.jumpTo(400);
    await tester.pump();
    scrollable.position.jumpTo(0);
    await tester.pump();
    await tester.tap(find.text('1. 条目一'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2. 条目二').last);
    await tester.pumpAndSettle();

    expect(contentState.widget.focusNode.hasFocus, isFalse);
    expect(scrollable.position.pixels, 0);
    expect(find.textContaining('条目二第 0 行'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
