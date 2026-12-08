import 'dart:io' show InternetAddress;

import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_dialog_actions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:oh_my_llm/core/constants/app_animations.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';

import 'package:oh_my_llm/features/settings/presentation/widgets/shared/settings_section_card.dart';

import '../../application/broadcast_prefix_length_provider.dart';
import '../../application/network_interface_provider.dart';
import '../../application/sync_client_controller.dart';
import '../../application/sync_server_controller.dart';
import 'interface_selector.dart';

/// 同步页面 Tab 1：连接管理，包含服务端广播与客户端发现/连接。
class SyncConnectionTab extends ConsumerStatefulWidget {
  const SyncConnectionTab({this.serverConfiguration, super.key});

  /// app composition 可注入的服务端附加配置区块。
  final Widget? serverConfiguration;

  @override
  ConsumerState<SyncConnectionTab> createState() => _SyncConnectionTabState();
}

class _SyncConnectionTabState extends ConsumerState<SyncConnectionTab>
    with AutomaticKeepAliveClientMixin {
  // 连接表单的可见操作块保持集中，避免短内容占据整个同步画布。
  static const _connectionContentWidth = AppContentWidths.readable;
  bool _isServerMode = false;
  late TextEditingController _nameController;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final serverState = ref.read(syncServerControllerProvider);
    _nameController = TextEditingController(text: serverState.deviceName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _onModeChanged(bool serverMode) {
    if (serverMode == _isServerMode) return;
    setState(() => _isServerMode = serverMode);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: _connectionContentWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildModeSelector(),
                const SizedBox(height: AppSpacing.md),
                AnimatedSize(
                  duration: AppAnimations.panelTransition,
                  curve: AppAnimations.standardCurve,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: AppAnimations.panelTransition,
                    switchInCurve: AppAnimations.standardCurve,
                    switchOutCurve: AppAnimations.standardCurve,
                    layoutBuilder: (currentChild, previousChildren) => Stack(
                      alignment: Alignment.topCenter,
                      children: [...previousChildren, ?currentChild],
                    ),
                    child: KeyedSubtree(
                      key: ValueKey(_isServerMode),
                      child: _isServerMode
                          ? _buildServerSection()
                          : _buildClientSection(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildModeSelector() {
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      expandedInsets: EdgeInsets.zero,
      segments: const [
        ButtonSegment(
          value: false,
          label: Text('作为客户端'),
          icon: Icon(Icons.download_rounded),
        ),
        ButtonSegment(
          value: true,
          label: Text('作为服务端'),
          icon: Icon(Icons.upload_rounded),
        ),
      ],
      selected: {_isServerMode},
      onSelectionChanged: (selected) => _onModeChanged(selected.first),
    );
  }

  // ── 客户端模式 ──────────────────────────────────────────────

  Widget _buildClientSection() {
    final clientState = ref.watch(syncClientControllerProvider);

    return SettingsSectionCard(
      title: '发现服务端',
      description: '搜索局域网内正在广播的服务端；输入配对码后即可同步',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildClientPhaseStatus(clientState),
          const SizedBox(height: 16),
          _buildClientActionButtons(clientState),
        ],
      ),
    );
  }

  Widget _buildClientPhaseStatus(SyncClientState state) {
    final theme = Theme.of(context);

    switch (state.phase) {
      case SyncPhase.idle:
        return const SizedBox.shrink();
      case SyncPhase.discovering:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Text('正在搜索服务端...', style: theme.textTheme.bodyMedium),
              ],
            ),
            _buildListeningInterfaces(),
          ],
        );
      case SyncPhase.connected:
      case SyncPhase.imported:
      case SyncPhase.noNewData:
        return Row(
          children: [
            Icon(
              Icons.check_circle,
              color: theme.colorScheme.primary,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '已连接：${state.sourceDeviceName ?? '未知设备'}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      case SyncPhase.syncing:
        return Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Text('正在同步配置...', style: theme.textTheme.bodyMedium),
          ],
        );
      case SyncPhase.received:
        return const SizedBox.shrink();
      case SyncPhase.error:
        return Text(
          state.errorMessage ?? '发生未知错误',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.error,
          ),
        );
    }
  }

  Widget _buildClientActionButtons(SyncClientState state) {
    final notifier = ref.read(syncClientControllerProvider.notifier);

    if (state.phase == SyncPhase.error && state.server != null) {
      return _buildConnectedClientActions(state, notifier);
    }

    switch (state.phase) {
      case SyncPhase.idle:
      case SyncPhase.error:
        return FilledButton.icon(
          onPressed: notifier.startDiscovery,
          icon: const Icon(Icons.radar_rounded),
          label: const Text('发现服务端'),
        );
      case SyncPhase.discovering:
        return OutlinedButton(
          onPressed: notifier.cancelAndReset,
          child: const Text('取消搜索'),
        );
      case SyncPhase.connected:
      case SyncPhase.syncing:
      case SyncPhase.received:
      case SyncPhase.noNewData:
      case SyncPhase.imported:
        return _buildConnectedClientActions(state, notifier);
    }
  }

  Widget _buildConnectedClientActions(
    SyncClientState state,
    SyncClientController notifier,
  ) {
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        FilledButton(
          onPressed: () => _showPairingDialog(state),
          child: Text(state.isPaired ? '重新输入配对码' : '输入配对码'),
        ),
        OutlinedButton(
          onPressed: notifier.cancelAndReset,
          child: const Text('断开连接'),
        ),
        OutlinedButton(
          onPressed: notifier.startDiscovery,
          child: const Text('重新搜索'),
        ),
      ],
    );
  }

  Future<void> _showPairingDialog(SyncClientState state) async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AppDialogActions(
        onSubmit: () => Navigator.pop(context, controller.text),
        child: AlertDialog(
          title: const Text('配对此设备'),
          content: AppTextField(
            controller: controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => Navigator.pop(context, controller.text),
            decoration: const InputDecoration(labelText: '输入服务端本地显示的配对码'),
            maxLength: 4,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('配对'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (code == null || !mounted) return;
    await ref.read(syncClientControllerProvider.notifier).pairWithCode(code);
  }

  Widget _buildListeningInterfaces() {
    final interfacesAsync = ref.watch(availableInterfacesProvider);
    return interfacesAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (interfaces) {
        if (interfaces.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '监听于: ${interfaces.map((i) => i.ip).join(', ')}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        );
      },
    );
  }

  // ── 服务端模式 ──────────────────────────────────────────────

  Widget _buildServerSection() {
    final serverState = ref.watch(syncServerControllerProvider);
    final theme = Theme.of(context);

    return SettingsSectionCard(
      title: '服务端广播',
      description: '启动后设备可被发现；输入本次会话配对码即可同步配置',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppTextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: '设备名称'),
            enabled: !serverState.isRunning,
            onSubmitted: (value) {
              ref
                  .read(syncServerControllerProvider.notifier)
                  .updateDeviceName(value);
            },
          ),
          const SizedBox(height: AppSpacing.md),
          if (widget.serverConfiguration case final configuration?) ...[
            configuration,
            const SizedBox(height: AppSpacing.md),
          ],
          if (!serverState.isRunning) ...[
            const InterfaceSelector(),
            const SizedBox(height: 16),
          ],
          if (serverState.isRunning) ...[
            Row(
              children: [
                Icon(
                  Icons.circle,
                  color: Theme.of(context).colorScheme.primary,
                  size: 8,
                ),
                const SizedBox(width: 8),
                Text(
                  '正在广播',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '设备名称：${serverState.deviceName}',
              style: theme.textTheme.bodyMedium,
            ),
            if (serverState.httpPort != null) ...[
              const SizedBox(height: 4),
              Text(
                '服务端口：${serverState.httpPort}',
                style: theme.textTheme.bodyMedium,
              ),
            ],
            if (serverState.selectedInterface != null) ...[
              const SizedBox(height: 4),
              Text(
                '广播网卡：${serverState.selectedInterface!.label}',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 4),
              Builder(
                builder: (context) {
                  final prefix = ref.watch(
                    selectedBroadcastPrefixLengthProvider,
                  );
                  final broadcastAddr = prefix
                      .computeBroadcast(
                        InternetAddress(serverState.selectedInterface!.ip),
                      )
                      .address;
                  return Text(
                    '广播地址：$broadcastAddr（${prefix.label}）',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  );
                },
              ),
            ],
            if (serverState.servedRequestCount > 0) ...[
              const SizedBox(height: 4),
              Text(
                '已完成 ${serverState.servedRequestCount} 次同步请求',
                style: theme.textTheme.bodyMedium,
              ),
            ],
            const SizedBox(height: 16),
            if (serverState.pairingCode != null) ...[
              Text('本次会话配对码', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              SelectableText(
                serverState.pairingCode!,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 8,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '停止服务端前持续有效，可供多台客户端配对。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
            ],
            OutlinedButton.icon(
              onPressed: () =>
                  ref.read(syncServerControllerProvider.notifier).stop(),
              icon: const Icon(Icons.stop_circle_outlined),
              label: const Text('停止广播'),
            ),
          ] else ...[
            if (serverState.lastError != null) ...[
              Text(
                serverState.lastError!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
              const SizedBox(height: 12),
            ],
            FilledButton.icon(
              onPressed: () =>
                  ref.read(syncServerControllerProvider.notifier).start(),
              icon: const Icon(Icons.sensors_rounded),
              label: const Text('启动广播'),
            ),
          ],
        ],
      ),
    );
  }
}
