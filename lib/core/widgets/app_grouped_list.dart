import 'package:material_ui/material_ui.dart';

/// 按标题分组的延迟构建列表。
class AppGroupedList<T extends Object> extends StatelessWidget {
  const AppGroupedList({
    required this.groups,
    required this.itemBuilder,
    this.scrollController,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  final Iterable<({String title, List<T> items})> groups;
  final Widget Function(BuildContext, T) itemBuilder;
  final ScrollController? scrollController;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final rows = <({String? title, T? item})>[
      for (final group in groups) ...[
        (title: group.title, item: null),
        for (final item in group.items) (title: null, item: item),
      ],
    ];
    return ListView.builder(
      controller: scrollController,
      padding: padding,
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        if (row.title case final title?) {
          return Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 8),
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          );
        }
        return itemBuilder(context, row.item!);
      },
    );
  }
}
