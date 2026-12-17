import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/features/favorites/presentation/widgets/favorite_collection_tile.dart';

import 'favorites_screen_test_helpers.dart';

/// 定位指定名称收藏夹的卡片。
Finder _tileOf(String name) {
  return find.ancestor(
    of: find.text(name),
    matching: find.byType(FavoriteCollectionTile),
  );
}

/// 打开指定名称收藏夹卡片的溢出菜单。
Future<void> _openTileMenu(WidgetTester tester, String name) async {
  await tester.tap(
    find.descendant(of: _tileOf(name), matching: find.byIcon(Icons.more_vert)),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('收藏夹右键与长按都在触点打开菜单，取消后不进入收藏夹', (tester) async {
    await setUpFavoritesScreen(
      tester,
      seed: (db) => seedCollection(db, id: 'col-menu', name: '菜单测试'),
    );
    final tile = find.byKey(const ValueKey('col-menu'));
    final point = tester.getTopLeft(tile) + const Offset(32, 70);
    for (final mouse in [true, false]) {
      if (mouse) {
        await tester.tapAt(
          point,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
      } else {
        await tester.longPressAt(point);
      }
      await tester.pumpAndSettle();
      expect(find.text('重命名'), findsOneWidget);
      expect(find.text('删除收藏夹'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('重命名'), findsNothing);
      expect(tile, findsOneWidget);
    }
  });

  testWidgets('收藏夹重命名拒绝保留名，修正后卡片更新', (tester) async {
    await setUpFavoritesScreen(
      tester,
      seed: (db) {
        seedCollection(db, id: 'col-1', name: '旧名称');
      },
    );

    await _openTileMenu(tester, '旧名称');
    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();

    // 对话框预填原名称。
    expect(find.text('旧名称'), findsWidgets);
    await tester.enterText(find.byType(TextField), '未分类');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pump();
    expect(find.text('该名称被系统收藏夹保留'), findsOneWidget);
    expect(find.text('旧名称'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '新名称');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(find.text('新名称'), findsOneWidget);
    expect(find.text('旧名称'), findsNothing);
  });

  testWidgets('空收藏夹删除取消后保留，再确认后卡片消失', (tester) async {
    await setUpFavoritesScreen(
      tester,
      seed: (db) {
        seedCollection(db, id: 'col-gone', name: '待删除的收藏夹');
      },
    );

    await _openTileMenu(tester, '待删除的收藏夹');
    expect(find.text('重命名'), findsOneWidget);
    expect(find.text('删除收藏夹'), findsOneWidget);
    await tester.tap(find.text('删除收藏夹'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(find.text('待删除的收藏夹'), findsOneWidget);

    await _openTileMenu(tester, '待删除的收藏夹');
    await tester.tap(find.text('删除收藏夹'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(find.text('待删除的收藏夹'), findsNothing);
    expect(find.text('未分类'), findsOneWidget);
  });

  testWidgets('空库仍显示置顶的系统未分类收藏夹卡片', (tester) async {
    await setUpFavoritesScreen(tester);

    expect(find.text('未分类'), findsOneWidget);
    expect(find.text('系统'), findsOneWidget);
    expect(find.text('0 项收藏'), findsOneWidget);
  });

  testWidgets('新建收藏夹拒绝保留名，取消不创建，重开保存后可按 Enter 打开', (tester) async {
    await setUpFavoritesScreen(tester);
    final router = GoRouter.of(
      tester.element(find.byType(FavoriteCollectionTile)),
    );

    await tester.tap(find.byTooltip('新建收藏夹'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '未分类');
    await tester.tap(find.widgetWithText(FilledButton, '创建'));
    await tester.pump();
    expect(find.text('该名称被系统收藏夹保留'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(find.text('未分类'), findsOneWidget);
    await tester.tap(find.byTooltip('新建收藏夹'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '旅行计划');
    await tester.tap(find.widgetWithText(FilledButton, '创建'));
    await tester.pumpAndSettle();

    // 新卡片出现在总览中，且没有自动打开空收藏夹。
    expect(find.text('旅行计划'), findsOneWidget);
    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/favorites',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.text('重命名'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    // 关闭菜单后 Enter 仍打开原先聚焦的卡片。
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      startsWith('/favorites/collections/'),
    );
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('旅行计划')),
      findsOneWidget,
    );
  });
}
