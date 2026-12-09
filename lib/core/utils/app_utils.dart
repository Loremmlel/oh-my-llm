import 'dart:math';

import 'package:characters/characters.dart';

/// 格式化为 YYYY-MM-DD。
String formatDateOnly(DateTime dt) =>
    '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

/// 格式化为 YYYY-MM-DD HH:mm。
String formatDateTime(DateTime dt) =>
    '${formatDateOnly(dt)} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

/// 把长文本截断为适合列表显示的摘要。
///
/// 先将换行替换为空格并去除首尾空白；空内容时返回 [emptyText]。
///
/// 截断以 Unicode 字符（grapheme cluster）为单位，避免在 surrogate pair
/// 中间切断导致产出含孤立代理对的无效字符串。
String summarizeText(
  String content, {
  int maxLength = 30,
  String emptyText = '',
}) {
  final normalized = content.trim().replaceAll('\n', ' ');
  if (normalized.isEmpty) return emptyText;
  final characters = normalized.characters;
  if (characters.length <= maxLength) return normalized;
  return '${characters.take(maxLength).toString()}...';
}

/// 加密安全的随机数源，用于生成 ID 后缀，避免可预测碰撞。
final Random _random = Random.secure();

/// 生成一个业务实体 ID。
///
/// 格式为 `{微秒时间戳}-{随机十六进制后缀}`，例如：
/// `1714220012345678-a3f9c012`
///
/// 时间戳保证单机单线程的有序性，随机后缀降低同一微秒内并发碰撞的概率。
String generateEntityId() {
  final timestamp = DateTime.now().microsecondsSinceEpoch;
  // JS 位移按 32 位截断；显式上界保持 Web 预览与原生的随机范围一致。
  final suffix = _random.nextInt(0x100000000).toRadixString(16);
  return '$timestamp-$suffix';
}
