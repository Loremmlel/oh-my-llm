import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/theme/app_ui_colors.dart';
import 'package:oh_my_llm/core/widgets/app_dropdown_field.dart';
import 'package:oh_my_llm/core/widgets/app_inline_notice.dart';
import 'package:oh_my_llm/features/sync/application/broadcast_prefix_length_provider.dart';
import 'package:oh_my_llm/features/sync/application/network_interface_provider.dart';
import 'package:oh_my_llm/features/sync/application/sync_server_controller.dart';
import 'package:oh_my_llm/features/sync/domain/models/discovery/broadcast_prefix_length.dart';

/// 网络接口选择器 + 子网掩码选择器，用于在服务端模式下选择广播的网段。
///
/// 列出本机所有 IPv4 接口（名称、IP），并提供 /8 /16 /24 子网掩码切换。
/// 广播地址由 [selectedBroadcastPrefixLengthProvider] 配合选中网卡 IP 实时推算。
/// 服务端运行时禁用子网掩码切换（需要先停止广播）。
class InterfaceSelector extends ConsumerWidget {
  const InterfaceSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final interfacesAsync = ref.watch(availableInterfacesProvider);

    return interfacesAsync.when(
      loading: () => const SizedBox(
        height: 48,
        child: Center(
          child: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ),
      error: (e, _) => Text(
        '获取网络接口失败',
        style: TextStyle(
          color: Theme.of(context).colorScheme.error,
          fontSize: 13,
        ),
      ),
      data: (interfaces) {
        if (interfaces.isEmpty) {
          return AppInlineNotice(
            message: '未检测到可用网络接口，将使用全局广播',
            color: Theme.of(context).uiColors.warning,
            icon: Icons.warning_amber_rounded,
          );
        }

        final selectedIndex = ref.watch(selectedInterfaceIndexProvider);
        final safeIndex = selectedIndex.clamp(0, interfaces.length - 1);
        final selectedIface = interfaces[safeIndex];
        final selectedPrefix = ref.watch(selectedBroadcastPrefixLengthProvider);
        final isServerRunning = ref.watch(isSyncServerRunningProvider);

        final broadcastAddr = selectedPrefix
            .computeBroadcast(InternetAddress(selectedIface.ip))
            .address;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppDropdownField<int>(
              key: ValueKey(safeIndex),
              decoration: const InputDecoration(labelText: '广播网卡'),
              initialValue: safeIndex,
              isExpanded: true,
              isDense: true,
              borderRadius: BorderRadius.circular(AppRadii.sm),
              items: interfaces.asMap().entries.map((entry) {
                final i = entry.key;
                final iface = entry.value;
                return DropdownMenuItem(
                  value: i,
                  child: Tooltip(
                    message: 'IP: ${iface.ip}\n广播地址: $broadcastAddr',
                    child: Text(
                      '${iface.name} — ${iface.ip}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                );
              }).toList(),
              onChanged: (index) {
                if (index != null) {
                  ref
                      .read(selectedInterfaceIndexProvider.notifier)
                      .select(index);
                }
              },
            ),
            const SizedBox(height: AppSpacing.md),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '子网掩码',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                SegmentedButton<BroadcastPrefixLength>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: BroadcastPrefixLength.p8,
                      label: Text('/8'),
                    ),
                    ButtonSegment(
                      value: BroadcastPrefixLength.p16,
                      label: Text('/16'),
                    ),
                    ButtonSegment(
                      value: BroadcastPrefixLength.p24,
                      label: Text('/24'),
                    ),
                  ],
                  selected: {selectedPrefix},
                  onSelectionChanged: isServerRunning
                      ? null
                      : (s) => ref
                            .read(
                              selectedBroadcastPrefixLengthProvider.notifier,
                            )
                            .select(s.first),
                ),
                if (isServerRunning) ...[
                  const SizedBox(height: 6),
                  Text(
                    '运行中，请先停止广播后再修改',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  '广播地址: $broadcastAddr',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
