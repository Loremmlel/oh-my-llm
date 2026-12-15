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

## 说明文案与主区域空间

- 标签、当前值、状态和业务内容直接呈现。校验错误、禁用原因和操作后果保留在现场，空状态给出下一步操作。
- 概念、协议机制、语法示例放进所属分组或字段的帮助入口。复用 `AppHelpButton`、`AppHelpTitle` 与 `DetailDisplayDialog`，合并相关说明。帮助支持键盘与触摸，正文可复制，开关帮助时保留底层表单与滚动位置。
- 共享外观变更按影响检查相邻页面、宽窄视口、输入与焦点状态。历史页面细节见[页面修整记录](docs/design/ui-redesign/page-implementation-notes.md)。
