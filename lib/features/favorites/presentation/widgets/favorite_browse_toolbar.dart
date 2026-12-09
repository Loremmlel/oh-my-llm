import 'package:material_ui/material_ui.dart';

import 'package:oh_my_llm/core/constants/app_breakpoints.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_dropdown_field.dart';

import 'package:oh_my_llm/features/favorites/domain/models/collection.dart';

/// 收藏夹导航与批量选择共用一行；窄屏让下拉弹性收缩，大字号或极窄时换行。
class FavoriteBrowseToolbar extends StatelessWidget {
  const FavoriteBrowseToolbar({
    required this.collections,
    required this.collectionId,
    required this.onCollectionChanged,
    required this.onSelect,
    super.key,
  });

  final List<FavoriteCollection> collections;
  final String collectionId;
  final ValueChanged<String> onCollectionChanged;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final dropdown = Semantics(
      label: '收藏夹',
      child: AppDropdownField<String>(
        fillWidth: true,
        initialValue: collections.any((c) => c.id == collectionId)
            ? collectionId
            : null,
        isExpanded: true,
        decoration: const InputDecoration(
          hintText: '选择收藏夹',
          isDense: true,
          contentPadding: EdgeInsets.symmetric(
            horizontal: 10,
            vertical: AppSpacing.xs,
          ),
        ),
        items: [
          for (final c in collections)
            DropdownMenuItem(
              value: c.id,
              child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (id) {
          if (id != null && id != collectionId) onCollectionChanged(id);
        },
      ),
    );
    final selectButton = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, AppInteractionSizes.standardVisualControl),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xxs,
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onSelect,
      icon: const Icon(Icons.checklist, size: 18),
      label: const Text('批量选择'),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final allowWrap = constraints.maxWidth < 260 || textScale > 1.3;
        if (allowWrap) {
          return SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: constraints.maxWidth < 220
                      ? constraints.maxWidth
                      : 216,
                  child: dropdown,
                ),
                selectButton,
              ],
            ),
          );
        }
        if (constraints.maxWidth < AppBreakpoints.formActions) {
          return Row(
            children: [
              Expanded(child: dropdown),
              const SizedBox(width: AppSpacing.xs),
              selectButton,
            ],
          );
        }
        return Row(
          children: [
            SizedBox(width: 224, child: dropdown),
            const SizedBox(width: AppSpacing.sm),
            selectButton,
          ],
        );
      },
    );
  }
}
