import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_help_button.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_dialog_actions.dart';

class _SettingsFormDialogScope extends InheritedWidget {
  const _SettingsFormDialogScope({
    required this.onResetScrollToTop,
    required super.child,
  });

  final VoidCallback onResetScrollToTop;

  static _SettingsFormDialogScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SettingsFormDialogScope>();

  @override
  bool updateShouldNotify(covariant _SettingsFormDialogScope oldWidget) =>
      onResetScrollToTop != oldWidget.onResetScrollToTop;
}

/// 设置页表单对话框与独立编辑页的统一壳层。
class SettingsFormDialogScaffold extends StatefulWidget {
  const SettingsFormDialogScaffold({
    required this.title,
    required this.formKey,
    required this.child,
    required this.isSaving,
    required this.onSubmit,
    this.helpText,
    this.errorText,
    this.fullPage = false,
    this.canPopPage = true,
    this.onRequestLeave,
    this.width = 720,
    this.submitLabel = '保存',
    this.savingLabel = '保存中...',
    this.submitEnabled = true,
    this.shouldScrollContent = _alwaysScrollContent,
    super.key,
  });

  static bool _alwaysScrollContent(BoxConstraints _) => true;

  /// 将外层表单滚动视口复位到顶部（切换条目等场景使用）。
  static void resetScrollToTop(BuildContext context) {
    _SettingsFormDialogScope.maybeOf(context)?.onResetScrollToTop();
  }

  /// 清空当前编辑页焦点作用域的子焦点历史，并把焦点停在作用域本身。
  ///
  /// 下拉菜单等弹窗路由退栈瞬间，原页面里的子焦点暂时不是 primaryFocus，
  /// 直接 `unfocus()` 会提前返回并留下旧历史；先标记子焦点再以 `scope` 方式
  /// 释放，可在同一微任务内清空历史而不触发文本框获焦回调。
  static void clearFocus(BuildContext context, {bool resetScroll = false}) {
    final scope = FocusScope.of(context);
    final child = scope.focusedChild;
    if (child != null && child.canRequestFocus) {
      child.requestFocus();
      child.unfocus(disposition: UnfocusDisposition.scope);
    } else {
      scope.requestScopeFocus();
    }
    if (resetScroll) {
      resetScrollToTop(context);
    }
  }

  final String title;
  final bool fullPage;
  final bool canPopPage;
  final VoidCallback? onRequestLeave;
  final String? helpText;
  final String? errorText;
  final GlobalKey<FormState> formKey;
  final Widget child;
  final bool isSaving;
  final Future<void> Function() onSubmit;
  final double width;
  final String submitLabel;
  final String savingLabel;
  final bool submitEnabled;
  final bool Function(BoxConstraints constraints) shouldScrollContent;

  @override
  State<SettingsFormDialogScaffold> createState() =>
      _SettingsFormDialogScaffoldState();
}

class _SettingsFormDialogScaffoldState
    extends State<SettingsFormDialogScaffold> {
  final ScrollController _outerScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.fullPage) {
      // 独立编辑页进入时不继承上一页的输入焦点，避免移动端立即弹出软键盘或强制滚动。
      FocusManager.instance.primaryFocus?.unfocus(
        disposition: UnfocusDisposition.scope,
      );
    }
  }

  @override
  void dispose() {
    _outerScrollController.dispose();
    super.dispose();
  }

  void _resetScrollToTop() {
    if (_outerScrollController.hasClients &&
        _outerScrollController.offset > 0) {
      _outerScrollController.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 保存期间阻止 system Back 与 barrier tap 关闭对话框（取消/保存按钮
    // 已禁用，避免提交中的表单被意外卸载）；保存完成后 isSaving 恢复 false，
    // 路由回到可正常关闭状态。独立页面同时支持未保存修改拦截。
    return _SettingsFormDialogScope(
      onResetScrollToTop: _resetScrollToTop,
      child: AppDialogActions(
        onSubmit: (widget.isSaving || !widget.submitEnabled)
            ? null
            : widget.onSubmit,
        child: PopScope<void>(
          canPop: !widget.isSaving && (!widget.fullPage || widget.canPopPage),
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && !widget.isSaving) {
              widget.onRequestLeave?.call();
            }
          },
          child: widget.fullPage
              ? Scaffold(
                  // 正文内部的滚动视口也必须避让键盘，否则滚到末尾仍会被遮住。
                  resizeToAvoidBottomInset: true,
                  appBar: AppBar(
                    title: widget.helpText == null
                        ? Text(widget.title)
                        : AppHelpTitle(
                            title: widget.title,
                            message: widget.helpText!,
                          ),
                    actions: [
                      TextButton(
                        onPressed: widget.isSaving
                            ? null
                            : () => Navigator.of(context).maybePop(),
                        child: const Text('取消'),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 16),
                        child: FilledButton(
                          onPressed: (widget.isSaving || !widget.submitEnabled)
                              ? null
                              : widget.onSubmit,
                          child: Text(
                            widget.isSaving
                                ? widget.savingLabel
                                : widget.submitLabel,
                          ),
                        ),
                      ),
                    ],
                  ),
                  body: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.errorText != null)
                            _buildErrorBanner(context),
                          Expanded(child: LayoutBuilder(builder: _buildForm)),
                        ],
                      ),
                    ),
                  ),
                )
              : _buildAlertDialog(context),
        ),
      ),
    );
  }

  Widget _buildErrorBanner(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      widget.errorText!,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );

  Widget _buildAlertDialog(BuildContext context) {
    return AlertDialog(
      title: widget.helpText == null
          ? Text(widget.title)
          : AppHelpTitle(title: widget.title, message: widget.helpText!),
      content: SizedBox(
        width: widget.width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.errorText != null) _buildErrorBanner(context),
            Flexible(child: LayoutBuilder(builder: _buildForm)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: widget.isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: (widget.isSaving || !widget.submitEnabled)
              ? null
              : widget.onSubmit,
          child: Text(
            widget.isSaving ? widget.savingLabel : widget.submitLabel,
          ),
        ),
      ],
    );
  }

  Widget _buildForm(BuildContext context, BoxConstraints constraints) {
    // 键盘改变可用高度时只切换约束，避免增删滚动容器卸载输入框、关闭输入法。
    // 手机始终由表单滚动，键盘开合不切换正文滚动归属或重置正文滚动位置。
    final scrollContent =
        widget.shouldScrollContent(constraints) ||
        (widget.fullPage &&
            constraints.maxWidth < AppBreakpoints.formMasterDetail);
    return Form(
      key: widget.formKey,
      child: SingleChildScrollView(
        key: const ValueKey('settings-form-dialog-outer-scroll-view'),
        controller: _outerScrollController,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: scrollContent ? double.infinity : constraints.maxHeight,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
