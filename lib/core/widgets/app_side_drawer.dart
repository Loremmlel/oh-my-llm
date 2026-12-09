import 'package:material_ui/material_ui.dart';

import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';

/// 页面辅助内容共用的右侧抽屉，窄屏为遮罩关闭保留可点击区域。
class AppSideDrawer extends StatelessWidget {
  const AppSideDrawer({
    required this.title,
    required this.child,
    this.width = AppContentWidths.navigationDrawer,
    this.headerActions = const [],
    super.key,
  });

  final String title;
  final Widget child;
  final double width;
  final List<Widget> headerActions;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Drawer(
        backgroundColor: Scaffold.of(context).hasEndDrawer
            ? null
            : Theme.of(context).colorScheme.surfaceContainer,
        shape: Scaffold.of(context).hasEndDrawer
            ? null
            : const RoundedRectangleBorder(),
        elevation: 0,
        width: width.clamp(
          0,
          (constraints.maxWidth -
                  (Scaffold.of(context).hasEndDrawer
                      ? AppInteractionSizes.minimumHitTarget
                      : 0))
              .clamp(0, double.infinity),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (Scaffold.of(context).hasEndDrawer)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.xxs,
                    AppSpacing.xxs,
                    AppSpacing.xxs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ...headerActions,
                      IconButton(
                        tooltip: '关闭侧栏',
                        onPressed: () => Scaffold.of(context).closeEndDrawer(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}
