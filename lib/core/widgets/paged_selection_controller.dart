import 'package:flutter/services.dart';

class PagedSelectionController {
  final ids = <String>{};
  String? anchor;
  bool requested = false;
  bool get active => requested || ids.isNotEmpty;
  bool get handlesTap =>
      active ||
      HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isShiftPressed;
  void clear() {
    requested = false;
    ids.clear();
    anchor = null;
  }

  void toggle(String id) {
    if (!ids.remove(id)) ids.add(id);
    anchor = id;
  }

  void selectRange(String target, List<String> page) {
    final from = page.indexOf(anchor ?? ''), to = page.indexOf(target);
    if (from < 0 || to < 0) {
      ids.add(target);
      return;
    }
    ids.addAll(
      page.getRange(from < to ? from : to, (from > to ? from : to) + 1),
    );
  }

  void selectPage(List<String> page) {
    if (page.isEmpty) return;
    ids.addAll(page);
    anchor = null;
  }

  bool handleKey(
    KeyEvent event, {
    required VoidCallback selectAll,
    required VoidCallback clearSelection,
    required VoidCallback delete,
  }) {
    if (event is! KeyDownEvent) return false;
    if (HardwareKeyboard.instance.isControlPressed &&
        event.logicalKey == LogicalKeyboardKey.keyA) {
      selectAll();
      return true;
    }
    if (active && event.logicalKey == LogicalKeyboardKey.escape) {
      clearSelection();
      return true;
    }
    if (active && event.logicalKey == LogicalKeyboardKey.delete) {
      delete();
      return true;
    }
    return false;
  }
}
