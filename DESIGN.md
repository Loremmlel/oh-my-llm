# 设计约定

四月面向 Windows 和 Android 的长文本对话、阅读与写作。界面使用简体中文，模型与协议名称保留原文。视觉参考、截图与历次修整记录在 [docs/design/ui-redesign](docs/design/ui-redesign/README.md)。

## 主题与排版

- 页面通过 `AppTheme` 与 `ThemeData.uiColors` 取色。使用暖白或深色阅读画布，绿色强调主要动作，暖灰标识选中项，淡绿区分用户输入。错误同时提供文字与图标。
- 导航、按钮、编辑与元信息使用 Noto Sans SC；阅读正文和主要标题使用 Noto Serif SC。长文保留可读限宽、用户字号和 1.85 行高，支持选择复制。[字体资源](assets/fonts/README.md)
- 复用 `AppSpacing`、`AppRadii`、`AppContentWidths` 和 `AppInteractionSizes`。列表、侧栏和表单分组用留白、标题与细分隔线组织；卡片用于有独立含义的实体。

## 布局与导航

- Shell 使用 `AppShellScaffold` 的导航断点。内容、表单与消息气泡按父级约束使用 `AppBreakpoints`。大字号、短窗口与软键盘出现时允许换行或滚动，保持命中区和主要动作可达。
- 桌面端全局导航独占 68 像素宽的左列。Chat 历史／预设与 Agent 作品各自使用 280 像素宽的全高工作侧栏，页面标题左侧可收放，其他页面不占用该列。空间不足时工作侧栏改用 `AppSideDrawer`，窄屏保留底部导航。页面动作放在 AppBar，低频操作在窄屏收进更多菜单。连续网格使用 `AppAdaptiveGrid` 并按内容限制项目最大宽度。
- 主从页面复用 `AdaptiveMasterDetailLayout` 或 `SettingsMasterDetailEditorLayout`。复杂编辑使用独立路由，短表单、详情与确认使用弹窗。编辑页由 Scaffold 避让软键盘；弹窗固定标题和动作，正文内部滚动。

## 控件、输入与反馈

- 表单复用 `AppFieldGroup`、`AppTextField` 和 `AppDropdownField`。标签在字段上方，校验和保存失败在原位说明，保留输入并保护未保存修改。键盘开合时保留焦点、选区与输入法组合状态。
- 主要动作用 Filled，次级动作用 Text 或 Outlined，图标按钮提供可访问名称和 tooltip。自绘交互提供键盘等价操作、可见焦点和 selected／disabled 状态。
- 弹窗复用 `AppDialogActions`。Esc 走取消流程；有唯一提交动作的表单支持 Ctrl+Enter；多行输入保留 Enter 换行。输入法组字期间不提交，关闭嵌套弹窗后恢复焦点。危险确认默认聚焦取消，并写清对象与后果。
- Chat 与 Agent 让正文占主要空间，操作与元信息靠近对应回复。生成中保持停止入口可达，错误和恢复操作留在消息内。聊天输入框使用单一外边界，Ctrl+Enter 发送、Enter 换行。
- 设置列表使用平铺记录，宽屏按列对齐，窄屏按记录重排。同步的连接状态、敏感凭据授权与导入结果直接可见。媒体网格保留密度、路径、随机播放和滚动位置。

## 动效与交互

动效服务于因果、方位和连续性，不做装饰。现状评估与改造路线见 [动效系统设计](docs/design/motion-system.md)。

- 应用动效的时长和曲线取自 `AppAnimations`。状态变化用 `quickTransition`，展开收起、侧栏和内容区切换用 `panelTransition`。进入用 `standardCurve`，尺寸变化与交叉过渡用 `emphasizedCurve`。浮层和独立元素退出更短，可逆开合允许对称时长。输入回显、流式正文追加、拖拽和滚动跟手必须即时。
- 辅助位移使用固定逻辑像素，微动效 4–8 像素，局部 24 像素以内。侧栏、抽屉、拖拽及实际布局变化按自身尺寸或手势处理。顶层目的地原地切换，复用 `AppSurfaceReveal`。展开从触发点方向生长，浮层从停靠边进出。一次操作只保留一个主动效。
- 同一对象的可逆动效被打断时从当前值继续，切换页面或会话允许重新揭示。正在退出的元素立即屏蔽指针、焦点与语义。选中、展开和错误状态同时以静态样式和语义表达。
- 工作侧栏按物理像素收放，固定内容单独绘制。窗口缩放时，聊天列表仅在原先贴底且用户没有滚动时保持底部对齐。
- 媒体网格与图片、视频查看器按相对路径配对，过渡只使用已解码的缩略图，播放器始终留在原页面。减少动效时跳过共享元素过渡。
- “减少动效”只存本机，与系统信号取或。隐式动画用 `AppAnimations.resolve`，显式动画检查 `MediaQuery.disableAnimationsOf`，程序滚动用 `scrollToTarget` 选择即时定位或动画。保留进度指示器和 Android 系统转场。
- 小控件显隐用 `AppPresence`，展开流式内容用 `AppExpandTransition`。退出时保留最后显示的内容，动画结束后卸载。“回到最新”按钮的显隐迟滞只控制显示，自动追底独立判断。
- Chat 只为当前会话新建的尾部消息播放一次入场。同批用户消息移动 8 像素，助手占位移动 4 像素，单独重新生成的回复移动 8 像素。自动追底和流式刷新沿用本轮进度，切换分支或滚回历史不重播。
- Windows 子页进入时从下方 16 像素落位，返回时下层页面揭示 6 像素。分支根页只参与返回，黑底图片和视频使用黑色遮罩。Android 保留预测性返回，默认使用轻涟漪，减少动效时关闭涟漪。
- `ExpansionTile` 沿用主题的展开时长，`PopupMenuButton` 和 `showMenu` 传入 `AppAnimations.menuStyle(context)`。设置页宽屏原地切换并保留各分类状态，窄屏允许横滑。
- 以 60fps 为目标，优先变换、透明度和颜色。大面积淡入用同色遮罩，不对整页或保活页面做 `FadeTransition`。小块稳定内容的尺寸变化用 `AppAnimatedSize`，减少动效时跳过 `AnimatedSize`，避免零时长布局断言。流式内容、虚拟列表和长 Markdown 不套尺寸追赶动画。持续动画只在可见且活跃时运行。
- 遵循平台习惯：Android 保留系统转场、预测性返回和长按拖拽；Windows 提供悬停反馈、右键或更多菜单、Esc 与鼠标侧键返回，鼠标按下即可拖拽。共享外观变更需要同时在两端检查。

## 说明文案与主区域空间

- 标签、当前值、状态和业务内容直接呈现。校验错误、禁用原因和操作后果保留在现场，空状态给出下一步操作。
- 概念、协议机制、语法示例放进所属分组或字段的帮助入口。复用 `AppHelpButton`、`AppHelpTitle` 与 `DetailDisplayDialog`，合并相关说明。帮助支持键盘与触摸，正文可复制，开关帮助时保留底层表单与滚动位置。
- 共享外观变更按影响检查相邻页面、宽窄视口、输入与焦点状态。历史页面细节见[页面修整记录](docs/design/ui-redesign/page-implementation-notes.md)。
