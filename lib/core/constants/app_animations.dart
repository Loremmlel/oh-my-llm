import 'package:flutter/animation.dart';

/// 应用统一的 UI 动画时长与曲线。
///
/// 仅收纳跨组件复用的同语义动画参数；防抖/节流等业务间隔
/// 由各 controller 自行命名，不在此处统一。
final class AppAnimations {
  const AppAnimations._();

  /// 快速 UI 过渡：配色高亮、图标旋转、选中态、按钮显隐等。
  static const Duration quickTransition = Duration(milliseconds: 167);

  /// 局部内容切换：面板展开/收起、工具栏模式切换、分段视图切换等。
  static const Duration panelTransition = Duration(milliseconds: 220);

  /// 顶层壳内页面切换：保持侧栏与底栏静止，仅过渡内容区。
  static const Duration pageTransition = Duration(milliseconds: 240);

  /// 舒缓收尾的标准减速曲线，用于进入、展开与位置过渡。
  static const Curve standardCurve = Curves.easeOutCubic;

  /// 对称平滑曲线，用于尺寸变化与交叉过渡。
  static const Curve emphasizedCurve = Curves.easeInOutCubic;
}
