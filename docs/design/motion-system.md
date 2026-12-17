# 动效系统评估与下一阶段改造

日期：2026-12-16；源码复核：2026-12-17。§1–4 记录改造前的基线（提交 `6606eb9b`），文件链接指向当前实现。§5–8 记录目标和验收，取舍见 [§10](#10-已确认决策)。已实现的规则见 [DESIGN.md](../../DESIGN.md) 的“动效与交互”一节。

复核环境为本机 Flutter 3.50.2（[CI](../../.github/workflows/ci.yml) 固定 3.50.1），依赖按 [pubspec.lock](../../pubspec.lock) 中的 `go_router 18.2.0` 和 `material_ui 1.13.0` 检查。以下源码分析不代替实机观感与性能测量。

## 1. 结论

当前动效处于**“有骨架、缺章法”的半统一状态**：数值与少量共享组件已经集中，但缺少语义规范、退出动效、框架控件收口、减少动效链路和性能验收，因此局部仍呈现各处临时实现的观感。

已经做对的部分：

- 时长与曲线集中在 `AppAnimations`，`lib/` 内约 67 处引用，功能代码几乎不手写动画时长。
- 有共享过渡组件：`AppEntranceTransition`、`AppSurfaceReveal`／`AppSurfaceScrimTransition`、`AppSelectableSurface`、`AppScrollToLatestButton`。
- 性能意识明确：大面积切换用零 `saveLayer` 的同色遮罩揭示；保活分支用 `TickerMode` 停掉非活跃页面的动画；侧栏收放只改可见宽度避免表单换行；消息列表固定 `cacheExtent`，避免输入区高度动画放大布局开销。
- 平台入口基本到位：Android 使用预测性返回转场、`PopScope` 与 `enableOnBackInvokedCallback`；Windows 翻译鼠标后退侧键；拖拽重排按指针类型区分“按下即拖”和“长按拖”。

主要缺口：

1. **没有语义规范**。Token 只给数值，没有规定场景、进入／退出的不对称关系和位移距离。`shortMovement`、`fadeTransition` 没有语义注释；`pageTransition` 名为“壳内页面切换”，实际只用于程序滚动。
2. **只有进入，没有退出**。`AppEntranceTransition` 只处理出现，“回到最新”、错误提示、子运行条和多选复选框消失时都是硬切。
3. **框架控件的默认动效没有收口**。`ExpansionTile` 200ms `easeIn`、`PopupMenuButton` 300ms、`MenuAnchor` 默认即时显示、`TabBarView` 300ms `ease`、Windows 子页 `FadeForwards` 450ms，与自有的 167／220ms 体系并存。
4. **减少动效链路不完整**。只有 3 个共享组件和壳层侧栏显式检查 `disableAnimations`。其余隐式动画、程序滚动、图片缩放和通知气泡缺少统一处理。系统信号依赖平台和引擎，应用内没有减少动效设置。
5. **平台适配仅限路由与手势**。Windows 子页沿用 Android U 的横向 `FadeForwards`；Windows 鼠标滚轮没有平滑滚动；全局 `NoSplash` 让 Android 触控只剩按压色块，没有涟漪。
6. **没有动效性能验收**。没有 profile 场景和帧预算，流式内容外包 `AnimatedSize` 这类高风险用法也没有被规则排除。

## 2. 现状盘点

### 2.1 基础设施

| 层 | 现状 | 位置 |
| --- | --- | --- |
| Token | 5 档时长、2 条曲线，缺少退出曲线 | [app_layout_tokens.dart](../../lib/core/constants/app_layout_tokens.dart#L40-L64) |
| 入场 | `TweenAnimationBuilder` + `Opacity` + `Transform`，只进入，检查 `disableAnimations` | [app_entrance_transition.dart](../../lib/core/widgets/app_entrance_transition.dart#L144) |
| 内容切换 | 同色遮罩淡出 + 6px 落位，旧子树立即卸载 | [app_entrance_transition.dart](../../lib/core/widgets/app_entrance_transition.dart#L184) |
| 选中态 | 167ms 背景色插值，终点为同色零透明，避免灰色过渡 | [app_selectable_surface.dart](../../lib/core/widgets/app_selectable_surface.dart) |
| 顶层切换 | `IndexedStack` + `AppSurfaceReveal`；非活跃分支屏蔽指针、焦点、语义与 Ticker | [app_shell_branch.dart](../../lib/app/shell/app_shell_branch.dart) |
| 工作侧栏 | `AnimationController` 220ms + `emphasizedCurve`，`Align.widthFactor` 裁切 | [shell_navigation_frame.dart](../../lib/app/shell/shell_navigation_frame.dart#L96-L142) |
| 子路由 | Android `PredictiveBackPageTransitionsBuilder`；Windows `FadeForwardsPageTransitionsBuilder` | [app_theme.dart](../../lib/app/theme/app_theme.dart#L140)、[app_material_route.dart](../../lib/app/router/app_material_route.dart) |
| 通知 | `AnimatedList` 配置进入 300ms、退出 200ms；首条直接挂载，清空时直接卸载，非末条退出补间方向有误 | [notification_bubble_stack.dart](../../lib/core/widgets/notification_bubble/notification_bubble_stack.dart) |
| 程序滚动 | Chat 240ms，两处曲线不同；Agent“回到最新”直接 `jumpTo` | [chat_scroll_controller.dart](../../lib/features/chat/presentation/chat_scroll_controller.dart#L125-L168)、[agent_transcript.dart](../../lib/features/agent/presentation/agent_transcript.dart#L189-L198) |
| 触控反馈 | 全局 `NoSplash`；只有重排开始时调用 `selectionClick` | [app_theme.dart](../../lib/app/theme/app_theme.dart#L156) |

应用直接声明的隐式动画和切换组件共 29 处，分布于 20 个文件：`AnimatedSize` 12、`AnimatedContainer` 6、`AnimatedRotation` 3、`AnimatedSwitcher` 2、`AnimatedOpacity` 2、`TweenAnimationBuilder` 2、`AnimatedScale` 和 `AnimatedDefaultTextStyle` 各 1。其中 `AppEntranceTransition` 已在构建前判断减少动效。通知的 `AnimatedList` 另计，插入与移除由列表控制器驱动。

### 2.2 Token 的实际用途

| Token | 值 | 注释语义 | 实际使用 | 问题 |
| --- | --- | --- | --- | --- |
| `quickTransition` | 167ms | 快速状态切换 | 选中态、图标、chevron、入场、壳层切换 | 合理 |
| `panelTransition` | 220ms | 局部内容切换 | 侧栏、输入区折叠、消息展开、设置子项 | 合理 |
| `pageTransition` | 240ms | 壳内页面切换 | 只用于 Chat 程序滚动；壳层切换实际用 167ms | 名不副实 |
| `shortMovement` | 200ms | 无 | 通知退出、图片双击缩放、设置标签 `ensureVisible` | 与 167／220 语义重叠 |
| `fadeTransition` | 300ms | 无 | 通知进入、视频控件显隐 | 实为覆盖层专用 |
| `standardCurve` | `easeOutCubic` | 进入、展开、位移 | 大部分场景 | 合理 |
| `emphasizedCurve` | `easeInOutCubic` | 尺寸、交叉过渡 | 侧栏、输入区折叠 | 合理；缺少退出曲线 |

### 2.3 绕开 Token 或重复实现

- [notification_bubble_stack.dart](../../lib/core/widgets/notification_bubble/notification_bubble_stack.dart) 手写 3 处 `Curves.easeOut`／`easeIn`。
- [chat_scroll_controller.dart](../../lib/features/chat/presentation/chat_scroll_controller.dart#L139) 同一文件的两次滚动分别用 `easeOut` 和 `easeOutCubic`。
- [draggable_settings_tab_bar.dart](../../lib/features/settings/presentation/widgets/shared/draggable_settings_tab_bar.dart#L95-L100) 手写 `Curves.easeOut`。
- [image_viewer_page.dart](../../lib/features/media/presentation/pages/image_viewer_page.dart#L281-L330) 双击缩放直接使用控制器的线性值插值矩阵。
- [宽屏设置导航](../../lib/features/settings/presentation/widgets/shared/settings_workspace.dart#L78-L98) 与[窄屏标签](../../lib/features/settings/presentation/widgets/shared/draggable_settings_tab_bar.dart#L131-L149) 的 `proxyDecorator` 仅取主题的方式不同，共享同一套拖起投影即可。

## 3. 问题清单

按后果排序。每条给出触发场景和最小修法。

### 3.1 性能与正确性

| # | 问题 | 触发场景 | 最小修法 |
| --- | --- | --- | --- |
| 1 | [推理面板](../../lib/core/widgets/reasoning_panel.dart#L120) 的 `AnimatedSize` 在间歇性换行时会重启 167ms 高度追赶，可能暂时裁切底部并增加布局开销 | 流式生成中展开“深度思考” | 控制器驱动 `SizeTransition`，只在切换时动画，展开后内容增长即时跟随 |
| 2 | [“回到最新”](../../lib/features/chat/presentation/widgets/messages/chat_messages_panel.dart#L220) 消失时硬切，且[自动追底](../../lib/features/chat/presentation/chat_scroll_controller.dart#L105) 依赖按钮显隐 | 末条下沿刚超出视口时来回滚动，再发送消息 | `AppPresence` 处理显隐，按钮独享 1.05／1.01 迟滞，追底用独立的 1.01 判定（§6.4） |
| 3 | Windows 子页使用 `FadeForwards`：450ms，新页从右侧滑入，旧页左移 25% 宽度。在 1440px 窗口中旧页位移约 360px，属于移动端隐喻，也明显长于应用其他动效 | 打开预设编辑、收藏详情、媒体页等 `appMaterialRoute` 子页 | Windows 改用复用 `AppSurfaceScrimTransition` 的短距上移淡入（§6.3） |
| 4 | 减少动效只覆盖少数组件，应用内无开关 | 系统未上报减少动效，用户希望减少移动和缩放 | 合并系统信号与应用偏好，按动画机制分别处理（§5.4、§6.2） |
| 5 | 图片双击缩放为线性运动，且不响应减少动效 | 媒体页双击图片 | 用 `standardCurve` 变换控制器进度，时长改为 `panelTransition` |
| 5a | [通知栈](../../lib/core/widgets/notification_bubble/notification_bubble_stack.dart#L51-L60) 清空时提前卸载；移除动画从 1 到 0，现有位移和透明度补间又反转一次 | 关闭唯一通知，或在多条通知中关闭一条 | 保持列表挂载到退出完成，按移除动画的真实方向驱动位移和淡出（§6.3） |

本机 SDK 的 `rendering/animated_size.dart` 中，`_layoutStable` 发现高度变化会调用 `_restartAnimation()` 并进入 `changed`。下一次布局尺寸不变就回到 `stable`，连续变化则进入 `unstable`，直接跟随尺寸，变化期间仍会重启 ticker，稳定后停止。同行追加 token 通常不改变高度，下一次换行才可能重新触发追赶。

### 3.2 一致性

| # | 问题 | 现状 | 修法 |
| --- | --- | --- | --- |
| 6 | 展开收起有多套实现 | `ExpansionTile`、推理面板的 `AnimatedSize` + `AnimatedRotation`、[Agent 记录](../../lib/features/agent/presentation/agent_transcript.dart#L314-L338) 的条件挂载 + `AppEntranceTransition`、设置子项 `AnimatedSize` | 流式和复杂内容用 `AppExpandTransition`，小而稳定的内容允许保留 `AnimatedSize`；`ExpansionTile` 通过主题对齐 220ms |
| 7 | 菜单打开节奏不一 | `PopupMenuButton`／`showMenu` 300ms；`material_ui 1.13.0` 的 `MenuAnchor` 默认 `animated: false`，仅启用后才是进入 500ms、退出 150ms | 收藏菜单改为统一的弹出菜单，保留触点定位、菜单键与 Shift+F10 |
| 8 | 设置宽屏左侧是纵向分类，右侧却是横向 `TabBarView` 300ms `ease` 滑动，空间方向与导航方向矛盾 | [settings_workspace.dart](../../lib/features/settings/presentation/widgets/shared/settings_workspace.dart#L46-L66) | 宽屏改用 `AppSurfaceReveal` 原地切换；窄屏保留横滑与手势，并把 `TabController.animationDuration` 对齐 token |
| 9 | 程序滚动不按距离计算时长 | Chat 240ms 动画；Agent 直接跳；设置标签 200ms | 共用时长策略，区分可测距离和未布局目标，减少动效时直接跳（§6.4） |
| 10 | 新消息直接出现 | 发送、编辑分叉重发、手动重新生成 | 只对当前会话中新建且位于可见路径末尾的节点播放一次入场（§6.5） |

### 3.3 平台体验

| # | 问题 | 说明 | 方向 |
| --- | --- | --- | --- |
| 11 | Android 无涟漪 | `NoSplash` 符合安静风格，但 Android 用户依赖涟漪确认触点；按压色块与选中态暖灰接近，触屏下容易混淆 | 仅 Android 恢复弱化的 `InkRipple`，Windows 保持 `NoSplash`（§6.3） |
| 12 | Windows 滚轮离散跳动 | Flutter 每格滚轮直接跳转，长文阅读不如 Edge／WinUI 顺滑 | **不做**。主阅读面是 `ScrollablePositionedList` 的双列表结构，没有统一的 `ScrollPosition` 可供平滑累积，改造成本与风险都高于收益；见 §9 |

## 4. 平台适配评估

| 交互 | Windows 习惯 | Android 习惯 | 现状 | 评价 |
| --- | --- | --- | --- | --- |
| 返回 | Esc、鼠标侧键，即时生效 | 预测性返回手势，可预览 | Android 预测性返回、`PopScope` 已接入；Windows 已接鼠标侧键；弹窗支持 Esc | 良好 |
| 子页转场 | 短促淡入，位移小 | 系统 FadeForwards／预测性返回 | Windows 沿用 Android 转场 | **不符合**，改为短距上移淡入 |
| 顶层切换 | 原地淡入 | fade-through | 两端共用 167ms 遮罩揭示 | 良好 |
| 侧栏／抽屉 | 常驻侧栏收放 | 抽屉 | 宽屏 220ms 收放；窄屏关闭边缘拖开，避免与系统返回手势冲突 | 良好 |
| 重排 | 按下即拖 | 长按拖 + 触感 | 按指针类型区分，开始时 `selectionClick` | 良好 |
| 点击反馈 | 悬停 + 按压色 | 涟漪 | 全平台 `NoSplash` | 部分，Android 恢复弱化涟漪 |
| 悬停 | 必需 | 无 | `InkWell` 悬停；锚点条悬停展开，触屏用长按 | 良好 |
| 次级操作 | 右键菜单 | 长按菜单 | 历史、收藏有右键；其余依赖“更多”按钮 | 可补齐 |
| 滚动 | 滚轮平滑，滚动条常显 | 惯性 + 拉伸回弹 | 框架默认：Windows 有滚动条、滚轮离散；Android 拉伸回弹 | 部分，滚轮平滑不做 |
| 减少动效 | 系统“动画效果”开关 | 移除动画／缩放 | 应用只收到框架传递的布尔信号，无本地开关 | 新增设备偏好，保留 Android 系统转场 |
| 软键盘 | — | IME 动画同步避让 | `adjustResize` + Scaffold 避让 | 良好 |
| 视频 | 光标闲置隐藏、滚轮 | 双击快进、手势 | 桌面／移动交互控制器分离 | 良好 |

## 5. 动效规范（目标）

### 5.1 语义分级

| 档位 | Token | 时长 | 曲线 | 场景 |
| --- | --- | --- | --- | --- |
| 即时 | — | 0 | — | 输入回显、流式正文追加、拖拽与滚动跟手、键盘焦点移动 |
| 微 | `quickTransition` | 167ms | `standardCurve` | 颜色与选中态、图标替换、chevron 旋转、小控件显隐 |
| 局部 | `panelTransition` | 220ms | 尺寸用 `emphasizedCurve`，位移用 `standardCurve` | 展开收起、侧栏、输入区折叠、内容区原地切换 |
| 覆盖层进入 | `overlayEnter`（新增） | 250ms | `standardCurve` | 通知、浮动按钮、视频控件 |
| 覆盖层退出 | `overlayExit`（新增） | 150ms | `exitCurve`（新增，`easeInCubic`） | 同上消失 |
| 子路由 | 平台 builder | Windows 进入 250ms、返回 167ms；Android 跟随系统 | Windows 用 `standardCurve`；Android 跟随系统 | 下钻页面 |
| 程序滚动 | `scrollDuration(distance)`（新增） | 200–450ms | `standardCurve` | 回到最新、跳到锚点、`ensureVisible` |

规则：

- 浮层与独立元素退出约为进入的 2/3，用加速曲线离场。侧栏、折叠面板等可逆空间开合允许对称时长。
- 辅助位移使用固定逻辑像素，微动效 4–8px，局部 ≤ 24px，不按整页比例移动。侧栏、抽屉、拖拽及实际空间结构变化按自身几何尺寸或手势距离处理。
- 移除 `shortMovement`、`fadeTransition`、`pageTransition`，迁移到上表对应档位。

### 5.2 空间模型

- 顶层目的地之间没有层级关系，由 `AppSurfaceReveal` 在原地揭示新内容，最多 6px 落位。
- 层级下钻：Android 遵循系统转场与预测性返回；Windows 新页从下方 16px 上移并从同色底面揭示，返回时由下层页面以 6px 揭示重新出现，节奏更快。不做整页缩放，避免大窗口中衬线正文在动画期间发虚。
- 展开从触发点方向生长，固定 `topCenter`；侧栏沿自身边缘收放；通知从停靠边进出。
- 同一次操作只有一个主动效。发送或编辑重发时，助手占位与用户消息同帧出现，降低占位动效强度（§6.5）。

### 5.3 打断与可达

- 同一对象的可逆状态变化允许新输入打断，并从当前值继续。连续切换不同页面或会话时，允许重新揭示新内容。
- 动画期间不阻塞输入；路由转场除外。正在退出的元素立即屏蔽指针、焦点和语义。
- 状态不能只靠动效表达：选中、展开、错误必须同时有静态样式和语义。

### 5.4 减少动效

“其它设置 → 显示 → 减少动效”关闭时跟随框架上报的系统信号，开启时始终减少应用可控动效。两者取或，不覆盖系统无障碍选择。继续显示传达任务状态的进度指示器，保留跟手操作。

| 类型 | 生效方式 |
| --- | --- |
| 隐式动画和切换组件 | 经 `AppAnimations.resolve(context, duration)` 取时长，减少时为零。已有直接显示终态的短路可保留。 |
| 内容尺寸变化 | 小块稳定内容统一用 [AppAnimatedSize](../../lib/core/widgets/app_entrance_transition.dart#L330)。Flutter 3.50.2 的 `RenderAnimatedSize` 在零时长下可能于布局中同步触发 `markNeedsLayout`。解析到零时长直接显示子树，切换包装层时保留输入状态。 |
| 显式控制器和列表 | Flutter 的 `AnimationController` 读取 `SemanticsBinding.instance.disableAnimations`，应用覆写的 `MediaQuery` 不会改写该值。侧栏、揭示、显隐、展开、图片缩放及 Windows 路由显式检查 `MediaQuery.disableAnimationsOf(context)`，直接采用终态。通知插入和移除显式传零时长。 |
| 程序滚动 | Chat、Agent 走 `jumpTo`，保留原目标和对齐方式。禁止给 [ItemScrollController.scrollTo](../../third_party/scrollable_positioned_list/lib/src/scrollable_positioned_list.dart#L266) 传零时长。设置标签的 `Scrollable.ensureVisible` 使用其支持的零时长即时定位。 |
| Android 系统转场 | 保留 `PredictiveBackPageTransitionsBuilder`，由系统无障碍设置和框架决定效果。应用开关不接管 Android 路由、预测性返回进度或取消手势。 |

框架自带转场与反馈仅在已有配置入口明确接入时承诺响应应用开关。Windows 暂不额外读取原生动画开关。

### 5.5 性能预算

- 以 60fps（每帧约 16.7ms）为体验目标。Profile 模式下 UI、Raster 各自 P90 ≤ 8ms 是优化目标，记录连续掉帧和最差帧；实机基线完成后再确定硬性验收线。120Hz 设备按同机同场景对比基线。
- 优先动画 transform、opacity 和颜色。`Opacity`／`FadeTransition` 只用于小部件；大面积淡入使用同色遮罩或路由快照。
- `AnimatedSize` 不得包裹流式内容、虚拟列表和长 Markdown；这类内容用 `SizeTransition` 只动画切换过程。
- 不对 `IndexedStack`、保活页面或整页做 `FadeTransition`。
- 持续动画只在可见且活跃时运行；`AnimatedBuilder` 通过 `child` 复用静态子树，避免逐帧重建。

## 6. 目标架构

沿用现有文件与命名，按阶段扩展共享组件。

```text
lib/core/constants/app_layout_tokens.dart   # AppAnimations：语义 token、解析函数、滚动时长
lib/core/widgets/app_entrance_transition.dart
  AppPresence            # P1：进入 + 退出，退出期间屏蔽交互
  AppEntranceTransition  # 保留：仅入场，移除时立即卸载
  AppSurfaceReveal       # 保留：原地内容切换
  AppExpandTransition    # P1：SizeTransition 驱动，内容增长即时跟随
lib/core/widgets/app_reorder_proxy.dart     # P0：共享重排浮起装饰
lib/app/theme/app_page_transitions.dart     # P2：Windows 上移揭示转场 + 平台映射
lib/app/router/app_material_route.dart      # P2：分支根页参与返回揭示
lib/app/theme/app_theme.dart                # P2：按平台选择 splashFactory
lib/app/app.dart                            # P0：builder 中合并减少动效来源
```

### 6.1 Token 与解析

```dart
final class AppAnimations {
  static const Duration quickTransition = Duration(milliseconds: 167);
  static const Duration panelTransition = Duration(milliseconds: 220);
  static const Duration overlayEnter = Duration(milliseconds: 250);
  static const Duration overlayExit = Duration(milliseconds: 150);

  static const Curve standardCurve = Curves.easeOutCubic;
  static const Curve emphasizedCurve = Curves.easeInOutCubic;
  static const Curve exitCurve = Curves.easeInCubic;

  /// 减少动效时返回零时长，隐式动画据此直接到达终态。
  static Duration resolve(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

  /// 按视口距离取 200–450ms，无法测量时沿用 240ms。
  static Duration scrollDuration([double? viewports]) => ...;
}
```

仅在支持零时长的动画入口使用 `resolve`，显式控制器和程序滚动按 §5.4 处理。业务防抖、计时器、通知停留时间和媒体控制超时不参与迁移。优先通过调用点检索和现有测试验证，不新增工具门禁。

### 6.2 减少动效接线

在 [OhMyLlmApp.build](../../lib/app/app.dart) 内订阅本地偏好，`MaterialApp.builder` 读取上游 `MediaQuery`，仅覆写 `disableAnimations = media.disableAnimations || reduceMotion`。覆盖 Navigator 和同级的 `NotificationBubbleStack`，保留 `MaterialUiCompatibilityBridge` 及 Windows 返回适配，避免在延迟执行的 builder 中对外层 `WidgetRef` 调用 `watch`。

在 settings 的 `application/preferences/` 复用 [VersionedJsonSettingsController](../../lib/features/settings/application/preferences/versioned_json_settings_controller.dart) 与 [VersionedJsonStore](../../lib/core/persistence/versioned_json_store.dart)，独立存储布尔字段 `reduceMotion`，默认 `false`，写入成功才发布。读取失败回退默认值，保存失败保留原值并提示。与已参与交换的字号设置分开，不注册到 [SettingsTransferSection](../../lib/features/settings/application/transfer/settings_transfer_coordinator_provider.dart)，不进入导入、导出和局域网同步。

入口在[其它设置的“显示”分组](../../lib/features/settings/presentation/widgets/tabs/other_settings_tab.dart#L33)内，使用两态开关。说明关闭时跟随系统、开启后减少应用内的位移、缩放、展开和自动滚动，Android 系统转场仍由系统控制。

### 6.3 共享组件

#### P1 显隐与展开

- **`AppPresence`**：输入 `visible`，进入用 `overlayEnter`／`standardCurve`，退出用 `overlayExit`／`exitCurve`。退出期间保留子树，并包 `IgnorePointer`、`ExcludeFocus`、`ExcludeSemantics`，结束后卸载。Chat 和 Agent 的“回到最新”由常驻显隐组件控制，去掉外层条件卸载和重复入场。内联错误、子运行条、多选复选框按同一原则处理。
- **`AppExpandTransition`**：控制器驱动顶部对齐的 `SizeTransition`，用于推理面板等流式内容，收起完成后卸载，展开后内容增长即时跟随。Agent 记录保留运行中强制可见的行为。小而稳定的设置子项允许保留 `AnimatedSize`。
- 两个组件随 P1 的实际调用方引入。反向操作从当前进度继续；在 `didChangeDependencies` 检查减少动效，启用时将控制器直接置于目标端点，后续输入同样遵守该值。
- **通知退出**：避免空列表分支提前卸载最后一条通知。Flutter 的 `AnimatedList.removeItem` 反向播放，正常退出进度从 1 降到 0；用该值保持透明度从可见到透明，位移从原位向右，避免二次反转。退出副本立即屏蔽指针、焦点和语义。覆盖单条清空、多条移除、进入途中关闭及快速补入。
- **图片双击**：先停止原动画、移除旧监听，再计算双击中心和目标矩阵。减少动效时直接赋目标矩阵，否则从当前矩阵按 `standardCurve` 插值，保留手势缩放和翻页状态。

#### P2 平台与框架控件

- **Windows 子页转场 `AppDesktopPageTransitionsBuilder`**：复用 `AppSurfaceScrimTransition`，避免整页离屏淡入和缩放。进入 250ms，按 `standardCurve` 从下方 16px 落位，同色遮罩淡出，下层保持静止。返回 167ms，上层立即停止绘制并屏蔽交互，下层仅在上层返回时用 `ReverseAnimation(secondaryAnimation)` 驱动 6px 揭示。保持包装层级和子树槽位恒定，只切换驱动值。减少动效时直接显示目标页，检查路由时长及返回交互，避免画面到位后仍等待控制器。
  - **根导航**：[StatefulShellRoute](../../lib/app/router/app_router.dart#L94) 使用 `builder`。锁定版本的 `go_router` 在 `src/builder.dart` 走平台适配，`src/pages/material.dart` 直接导入 `package:material_ui/material_ui.dart`，当前应用下生成 `MaterialPage`。预设编辑、收藏详情、媒体等根导航子页与壳页共用主题转场，无需再包一层 Shell 页面。
  - **分支导航**：保留 [appShellDestinationRoute](../../lib/app/router/app_material_route.dart#L28) 的 `NoTransitionPage` 和零时长主动画。Windows 在分支根页内容内固定包一层，仅监听该页自身的 `ModalRoute.of(context)?.secondaryAnimation`，复用相同的返回揭示。覆盖 [Agent 运行和收藏夹列表](../../lib/app/router/app_router.dart#L162-L204) 返回分支首页。顶层切换仍由外层 `AppSurfaceReveal` 负责，首次挂载和 query 更新不附加主动画。
  - **选择依据**：`delegatedTransition` 由上层提供，依赖路由类型和框架选择。Flutter 的 `_buildFlexibleTransitions` 在收到委托时会把静态代理传给下层 `buildTransitions`，委托返回空值时仍可能保留代理。直接从分支根页自身取真实次动画，可避免依赖回调参数或动态增删包装。分支根页不改成 `MaterialPage`，也不再额外提供 Windows 委托转场。
  - **遮罩底色**：按正在揭示的页面选择。普通页面与[聊天图片预览](../../lib/features/chat/presentation/chat_image_preview_page.dart#L33) 使用主题 `scaffoldBackgroundColor`。浅色画布为 [#F8F7F2](../../lib/app/theme/app_theme.dart#L75)，与[图片查看器](../../lib/features/media/presentation/pages/image_viewer_page.dart#L91)、[视频播放器](../../lib/features/media/presentation/pages/video_player_page.dart#L337) 的黑底不匹配。[Windows 转场](../../lib/app/theme/app_page_transitions.dart) 按 `route.settings.name` 匹配 `AppRouteName.mediaImage`、`mediaVideo`，使用黑色底面与遮罩；[视频资源加载页](../../lib/features/media/presentation/pages/media_route_pages.dart#L126) 同步使用黑底，避免遮罩退去后露出暖白加载帧。无效链接的恢复页保留常规主题。返回按下层页面自身底色揭示。
  - **Android**：保持 `PredictiveBackPageTransitionsBuilder`，不包装。普通导航和可取消的返回手势均交由框架处理。
- **触控反馈**：`AppTheme` 接收显式 `TargetPlatform`，测试可注入，不改全局平台状态。Android 默认用 `InkRipple.splashFactory`，涟漪用 6% 墨色，按压底色用 3% 墨色，实机复核后微调。Windows 和开启减少动效的 Android 使用 `NoSplash`，保留静态按压反馈。
- **框架控件收口**：`expansionTileTheme.expansionAnimationStyle` 对齐局部档。所有 `PopupMenuButton` 和 `showMenu` 通过 `AppAnimations.menuStyle` 统一传入 `popUpAnimationStyle`。当前依赖的弹出菜单路由正反向共用 220ms，反向进度使用翻转的退出曲线。减少动效时展开与菜单均为零时长。对话框与底部表单保持框架默认，不重复包装。
- **设置分类**：宽屏纵向分类使用 `AppSurfaceReveal` 原地切换，保留各分类的编辑与滚动状态；窄屏保留横滑和手势，对齐标签控制器时长。

### 6.4 滚动

Chat 与 Agent 共用时长和减少动效决策，各自保留列表的定位方式。手动滚动应立即打断程序滚动。

- 已知距离时按 `200ms + 60ms × 视口数` 取值，上限 450ms。超过 3 个视口且可精确计算距离时，先跳到距目标约 1 个视口处，再短暂滚动。Chat 的变高虚拟列表遇到未布局锚点，不用消息条数猜距离；沿用 240ms 和列表自身的远距离定位。
- 减少动效时直接 `jumpTo`。保留锚点对齐、[长回复按需挂载和测高](../../lib/features/chat/presentation/widgets/messages/chat_messages_panel.dart#L111)，手动到底须对齐末条下沿。不要直接复用自动定位的 `alignment: 0`。本仓库列表的 [jumpTo](../../third_party/scrollable_positioned_list/lib/src/scrollable_positioned_list.dart#L519-L535) 在跳转时将超出范围的对齐量换算为像素偏移，避免视口变化时放大位移，或在后续滚动开始后再次修正锚点。
- [ChatScrollController](../../lib/features/chat/presentation/chat_scroll_controller.dart#L98-L118) 独立维护无迟滞的 `_isAtBottom`，末条可见且 `itemTrailingEdge <= 1.01` 视为到底，末条在视口外时视为未到底。保留空列表和初次打开的定位逻辑。新一轮是否自动追底只读取旧视口的该值，流式正文增长不触发追底。
- 仅 `showScrollToBottomNotifier` 使用迟滞：末条不可见或下沿 > 1.05 时显示，≤ 1.01 时隐藏，中间保持原显隐状态。先更新 `_isAtBottom`，再按按钮和锚点是否变化决定通知。两次从不同方向滚到 1.03，按钮可不同，追加消息都不得自动追底。
- 窗口尺寸变化前已经贴底、且用户没有滚动时，Chat 在本次布局中按新的滚动上限保留底部留白。连续缩放不重复发起跳转，离底阅读、流式增长和输入区变化保持原有行为。

### 6.5 新消息入场

[局域网接收](../../lib/features/sync/application/sync_client_controller.dart#L277-L365) 只准备和执行设置导入，[交换注册表](../../lib/features/settings/application/transfer/settings_transfer_coordinator_provider.dart) 没有聊天消息树写入。当前不存在向打开会话静默追加消息的同步路径。[切换会话](../../lib/features/chat/application/sessions/chat_sessions_controller.dart#L99-L129) 在读取完整会话后切换活动 ID。因此只在 `ChatMessagesPanel` 维护局部快照，不给 Chat 状态增加动画事件。

- **识别新增节点**：初次挂载和会话 ID 变化时，用 `structureConversation.messageNodes` 全树初始化 `_knownNodeIds`，重置 `_animatedIds` 和本次候选，已有节点静态展示。同一会话仅在消息树结构来源改变时比较新旧 ID，取确实新建且落在当前 `messages` 连续尾部的节点，再更新全树快照。切换到已存在的兄弟分支不会命中，临时错误不在树中。流式正文刷新不扫描全树。
- **覆盖路径**：[发送](../../lib/features/chat/application/sessions/chat_message_actions.dart#L251-L294) 和[编辑用户消息分叉重发](../../lib/features/chat/application/sessions/chat_message_actions.dart#L49-L114) 都创建新用户节点；[手动重新生成](../../lib/features/chat/application/sessions/chat_message_actions.dart#L118-L228) 经 [prepare](../../lib/features/chat/application/sessions/chat_session_generation_host.dart#L165-L202) 新建助手节点，可见路径可能从 `[A, B]` 变为 `[A, C]` 或变短。自动重试复用助手 ID，不重播。
- **强度**：用户消息 8px，同批助手占位 4px，单独重新生成的助手消息 8px。使用阅读画布底色和 `panelTransition`，只动画绘制，不改变高度或干预追底。流式正文即时追加。
- **仅播一次**：[消息面板](../../lib/features/chat/presentation/widgets/messages/chat_messages_panel.dart#L74) 按批次驱动一个 220ms 控制器，同批气泡通过 [AppSurfaceScrimTransition](../../lib/core/widgets/app_entrance_transition.dart#L184) 共享进度。自动追底会在下一帧重新挂载消息，按气泡首次挂载播放会提前结束入场。面板持有进度后，重新挂载能从当前进度继续，结束后滚回也不会重播。
- **状态保留**：以消息 ID 为稳定 key，`_animatedIds` 记录需要保留包装层的气泡，避免下一轮操作重置 Markdown 和折叠状态。新一轮或分支切换清除过期候选，减少动效或页面停用时只更新快照，不补播。无需完成回调或逐帧重建面板。
- Agent 记录暂不接入。若未来同步能直接写入活动消息树，再由本地发送、编辑和重新生成路径提供新增 ID，排除远端写入。

### 6.6 媒体共享元素

- 媒体网格仅让已经解码的缩略图参与 [Hero 转场](../../lib/features/media/presentation/widgets/media_hero.dart)，按媒体相对路径与图片查看器当前页或视频页配对。翻页后按当前路径返回。无匹配项、资源失败或减少动效时，沿用常规路由行为。
- 飞行期间只绘制缩略图，从网格裁切平滑过渡至完整画幅。查看器以黑底占位，原图加载和播放器初始化在原页面继续。不得把播放器或整页复制到浮层。图片和视频缩略图按原比例生成，最长边 256 像素。
- 实机验收关注连续打开、快速返回和播放起步阶段的可感知停顿。对比 UI 与 Raster 的 P90、最差帧和连续超预算情况。允许耗时高于基线，单次 P90 上升不构成否决条件。

## 7. 分阶段计划

| 阶段 | 分支 | 范围 | 验收 |
| --- | --- | --- | --- |
| P0 地基 | `refactor/motion-tokens` | Token 迁移、隐式动画、设备开关及根级接线、共享重排装饰 | 旧 Token 无引用，减少动效时已接入的控件直接到达终态，重启保留偏好，设置交换格式不变 |
| P1 核心正确性 | `fix/motion-correctness` | 随调用方引入 `AppExpandTransition`、`AppPresence`；流式展开、按钮迟滞与追底分离、通知退出、图片缩放曲线、统一滚动决策 | 内容增长即时显示，关闭通知无反向闪现，超长回复可直达末尾，手动滚动不被抢回 |
| P2 平台与一致性 | `refactor/motion-consistency` | Windows 根导航与分支返回、媒体底色、Android 弱涟漪、展开与菜单、设置宽屏原地切换 | 两类返回无硬切，浅色下黑底媒体无暖白闪帧，Android 手势可取消，宽窄布局保留状态 |
| P3 体验增强 | 独立小 PR | Chat 新消息入场、媒体缩略图到查看器的共享元素过渡 | 发送、手动重新生成、编辑分叉各播一次。媒体进出和快速返回流畅，播放器只初始化一次 |

每阶段合入后，把已经成立的规则同步进 DESIGN.md。

### 7.1 P0 实施清单

1. **基础参数**：在 [app_layout_tokens.dart](../../lib/core/constants/app_layout_tokens.dart#L40-L64) 保留 167／220ms 与两条已有曲线，新增 250／150ms、`exitCurve`、`resolve` 和滚动时长计算。删除 `shortMovement`、`fadeTransition`、`pageTransition`，同步迁移全部 7 处直接调用。通知与视频控件按显隐选档，图片双击改用局部档，Chat 两处滚动和设置标签定位改用滚动档。P0 只迁移滚动参数，P1 补距离测量、即时跳转和长回复对齐，不向 `scrollTo` 传零。
2. **本地偏好**：在 `lib/features/settings/application/preferences/` 新增独立布尔偏好，复用版本化存储与串行写入，键名 `settings.motion`，字段 `reduceMotion`。在 `other_settings_tab.dart` 的“显示”分组增加开关和说明，保留字号设置及现有交换注册表。
3. **根级接线**：在 `lib/app/app.dart` 合并系统与本地值，保留原有主题、路由、通知及 Windows 返回处理。系统为真时关闭本地开关不得恢复动画。
4. **组件迁移**：逐项检查 §2.1 的 20 个文件、29 处动画入口，覆盖壳层、共享组件、Chat、Agent、设置、同步和视频控件。统一解析时长，保留已有终态短路。通知列表单独处理插入、移除时长。图片双击、通知退出行为与流式展开改造留在 P1。
5. **重排装饰**：新增 `lib/core/widgets/app_reorder_proxy.dart`，替换 [宽屏设置导航](../../lib/features/settings/presentation/widgets/shared/settings_workspace.dart#L78-L98) 和[窄屏标签](../../lib/features/settings/presentation/widgets/shared/draggable_settings_tab_bar.dart#L131-L149) 的重复装饰。保留投影、主题色、手势和触感；减少动效时直接使用拖起样式。
6. **验证**：检索旧 Token 和遗漏的应用动画参数，检查格式与 diff，执行 `flutter analyze`、导入边界检查和仓库测试脚本。优先补强现有设置、根组件、侧栏和交换测试，验证开关持久化、系统优先及交换隔离。P0 不预建显隐、展开组件，不改平台路由、涟漪或消息入场。

## 8. 验证方案

Profile 场景。设备覆盖：Windows 1080p 与 1440p 窗口；Android 中端机，60Hz 与 120Hz 各一台。

1. Chat、设置、Agent 之间连续切换 10 次。
2. 宽屏工作侧栏连续收放。
3. 打开 200 条以上的长对话，回到最新，并跳到较远锚点。减少动效时检查超长末条对齐、窗口缩放与手动打断。
4. 流式生成中展开、收起“深度思考”。
5. 输入区聚焦从 2 行变到 5 行，并连续输入换行。
6. Windows 分别检查根导航（预设编辑、收藏详情）和分支导航（Agent 运行、收藏夹列表）的进入、返回、快速反向和页面状态。浅色下检查图片、视频加载与播放、聊天图片预览。Android 拖动预测性返回后取消。
7. 连续弹出 4 条通知，关闭中间项、最后一条及尚在进入的通知。
8. 连续发送 3 条消息，对尾部回复重新生成，再编辑较早的用户消息分叉重发，切回旧分支并滚出、滚回。

Android 涟漪另在实机上目视确认：浅色与深色主题下，按压反馈可见，并且不会被误认成选中态。

方法：`flutter run --profile` 配合 DevTools Performance，记录 UI／Raster P90、最差帧和掉帧数。基线与改造后各测一次，结果记入 `docs/audits/`。必要时为场景 3、4 增加 `integration_test` 的 `watchPerformance` 脚本，按需手动运行，不放进 CI。

自动化测试遵循 [test/AGENTS.md](../../test/AGENTS.md)，按阶段优先补强已有用例：

- P0 的 `resolve`、开关合并与设备偏好隔离；
- `AppPresence` 退出期间屏蔽交互；
- `AppExpandTransition` 展开后内容增长即时跟随；
- 同一位置从两侧滚入迟滞区时自动追底判定一致，减少动效时超长末条仍对齐；
- Windows 根导航和分支返回时上层页不再可点，下层参与揭示，子树状态在 push／pop 间保持；
- 新消息入场覆盖发送、编辑分叉和手动重新生成，打开会话、切换分支、流式刷新与滚回不重播。

不做逐组件动效矩阵，不增加播放途中切换减少动效开关的专项测试。

## 9. 非目标

- 不引入 Lottie、Rive 或弹簧物理库；不做装饰性循环、视差和背景动效。
- 不对流式正文做逐字淡入，避免阅读干扰和逐帧重绘。
- 不对列表做逐行错峰入场。
- 不改写 Android 系统转场与预测性返回。
- 不做 Windows 滚轮平滑。Chat 阅读面的 `ScrollablePositionedList` 内部是双列表，远距离定位时会切换主副列表，没有单一 `ScrollPosition` 可以覆写 `pointerScroll` 做累积平滑；强行改造还要维护 fork，并保证不影响触控板惯性，性价比过低。
- 不提供“始终完整动效”选项，不覆盖系统的减少动效。
- 本轮不通过 runner 读取 Windows 系统动画开关，由应用开关覆盖。

## 10. 已确认决策

2026-12-17 确认：

| 问题 | 结论 | 理由 |
| --- | --- | --- |
| Android 点击反馈 | 仅 Android 恢复弱化 `InkRipple`；Windows 保持 `NoSplash` | 保留纸面安静感，同时解决触屏下按压色块与选中态暖灰混淆的问题 |
| Windows 子页转场 | 根导航走主题，分支根保留零时长主动画并监听真实次动画，黑底媒体单独取色 | 避免双重入场、返回硬切及暖白闪帧 |
| 减少动效设置 | “其它设置 → 显示”两态开关，关闭跟随系统，开启减少应用动效，纯本地存储 | 适配设备偏好，不参与设置交换，不覆盖系统无障碍选择 |
| Android 转场 | 保留系统转场与预测性返回，应用开关不接管 | 保留手势进度和取消行为，避免平台手势与自定义转场冲突 |
| 新消息入场 | P3 独立小 PR，按全树新增 ID 与当前路径尾部识别 | 覆盖重新生成与编辑分叉，避免增加业务事件 |
| 滚轮平滑 | 放弃 | 会撞上 `ScrollablePositionedList` 双列表限制，性价比太低 |
