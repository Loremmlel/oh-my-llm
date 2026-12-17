import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble_provider.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble_stack.dart';

void main() {
  testWidgets('退出时保留上一帧内容，立即屏蔽点击、焦点和语义，结束后卸载', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var presses = 0;
    Widget app(bool visible) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: AppPresence(
            visible: visible,
            builder: (_) => TextButton(
              focusNode: focus,
              onPressed: () => presses++,
              child: Text(visible ? '立即处理' : '已清空'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    focus.requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(find.semantics.byLabel('立即处理').evaluate(), hasLength(1));
    await tester.pumpWidget(app(false));
    await tester.pump(AppAnimations.overlayExit ~/ 2);
    expect(find.text('立即处理'), findsOneWidget);
    expect(focus.canRequestFocus, isFalse);
    expect(focus.hasFocus, isFalse);
    expect(find.semantics.byLabel('立即处理').evaluate(), isEmpty);
    await tester.tapAt(tester.getCenter(find.text('立即处理')));
    expect(presses, 0);
    await tester.pumpAndSettle();
    expect(find.text('立即处理'), findsNothing);
  });

  testWidgets('末条通知向右退出，中途补入并关闭另一条不会丢失或复活通知', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Stack(children: [NotificationBubbleStack()])),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NotificationBubbleStack)),
    );
    final notifier = container.read(notificationBubblesProvider.notifier);
    void dismissFirst() =>
        notifier.dismiss(container.read(notificationBubblesProvider).first.id);
    notifier.show(message: '第一条');
    await tester.pumpAndSettle();
    final first = find.text('第一条');
    final x = tester.getCenter(first).dx;
    dismissFirst();
    await tester.pump();
    await tester.pump(AppAnimations.overlayExit ~/ 2);
    expect(tester.getCenter(first).dx, greaterThan(x));
    expect(find.semantics.byLabel('信息通知：第一条').evaluate(), isEmpty);
    notifier.show(message: '第二条');
    await tester.pump();
    await tester.pump(AppAnimations.overlayEnter ~/ 4);
    dismissFirst();
    notifier.show(message: '第三条');
    await tester.pumpAndSettle();
    expect(first, findsNothing);
    expect(find.text('第二条'), findsNothing);
    expect(find.text('第三条'), findsOneWidget);
    notifier.show(message: '第四条');
    notifier.show(message: '第五条');
    await tester.pumpAndSettle();
    notifier.dismiss(container.read(notificationBubblesProvider)[1].id);
    notifier.show(message: '第六条');
    await tester.pumpAndSettle();
    expect(find.text('第四条'), findsNothing);
    expect(find.text('第五条'), findsOneWidget);
    expect(find.text('第六条'), findsOneWidget);
    dismissFirst();
    dismissFirst();
    dismissFirst();
    await tester.pumpAndSettle();
    expect(find.text('第三条'), findsNothing);
  });
}
