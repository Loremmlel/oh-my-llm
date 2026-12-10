import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_constants.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_text_input_dialog.dart';

/// 收藏夹编辑对话框的用途。
enum EditCollectionDialogMode {
  /// 新建收藏夹；确认按钮为"创建"。
  create,

  /// 重命名既有收藏夹；确认按钮为"保存"，输入框预填原名称。
  rename,
}

/// 新建与重命名共用的收藏夹名称编辑对话框。
///
/// 校验在对话框内联完成：空白名称、系统保留名"未分类"都以 inline 错误
/// 提示且不关闭对话框；只有合法名称才会 pop 返回给调用方执行 mutation。
class EditCollectionDialog extends StatelessWidget {
  const EditCollectionDialog({required this.mode, this.initialName, super.key});
  final EditCollectionDialogMode mode;
  final String? initialName;
  @override
  Widget build(BuildContext context) => AppTextInputDialog(
    title: mode == EditCollectionDialogMode.create ? '新建收藏夹' : '重命名收藏夹',
    decoration: const InputDecoration(
      labelText: '收藏夹名称',
      isDense: true,
      border: OutlineInputBorder(),
    ),
    confirmLabel: mode == EditCollectionDialogMode.create ? '创建' : '保存',
    initialValue: initialName ?? '',
    validator: (name) {
      if (name.isEmpty) return '请输入收藏夹名称';
      if (name == AppReservedEntities.uncategorizedFavoriteCollectionName) {
        return '该名称被系统收藏夹保留';
      }
      return null;
    },
  );
}
