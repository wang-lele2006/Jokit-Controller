import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../services/bluetooth_service.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SETTINGS')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // ── 连接信息 ───────────────────────────────────────
          const _SectionHeader(label: 'CONNECTION'),
          Consumer<BluetoothService>(
            builder: (_, ble, __) {
              final device = ble.connectedDevice;
              return _InfoCard(
                items: [
                  _InfoItem(
                    label: 'Status',
                    value: _statusLabel(ble.status),
                    valueColor: _statusColor(ble.status),
                  ),
                  if (device != null) ...[
                    _InfoItem(label: 'Device Name', value: device.name),
                    _InfoItem(label: 'MAC Address', value: device.address),
                    _InfoItem(
                      label: 'Bonded',
                      value: device.isBonded ? 'Yes' : 'No',
                    ),
                  ],
                ],
              );
            },
          ),

          const SizedBox(height: 24),

          // ── 协议信息 ───────────────────────────────────────
          const _SectionHeader(label: 'PROTOCOL'),
          const _InfoCard(
            items: [
              _InfoItem(label: 'Communication', value: 'Classic Bluetooth (BR/EDR)'),
              _InfoItem(label: 'Encoding',      value: 'UTF-8 single-byte ASCII'),
              _InfoItem(label: 'Module',        value: 'HC-05 / HC-06 / JDY-30'),
              _InfoItem(label: 'Baud Rate',     value: '9600 (default)'),
            ],
          ),

          const SizedBox(height: 24),

          // ── 关于 ─────────────────────────────────────────
          const _SectionHeader(label: 'ABOUT'),
          const _InfoCard(
            items: [
              _InfoItem(label: 'App',       value: 'Jokit Controller'),
              _InfoItem(label: 'Version',   value: '1.0.0'),
              _InfoItem(label: 'Package',   value: 'com.jokit.controller'),
              _InfoItem(label: 'Framework', value: 'Flutter 3.x'),
            ],
          ),

          const SizedBox(height: 24),

          // ── 快捷操作 ───────────────────────────────────────
          const _SectionHeader(label: 'ACTIONS'),
          Consumer<BluetoothService>(
            builder: (_, ble, __) => _InfoCard(
              items: [
                _InfoItem(
                  label: 'Open BT Settings',
                  value: '→',
                  onTap: ble.openBluetoothSettings,
                ),
              ],
            ),
          ),

          const SizedBox(height: 32),

          // ── 占位提示 ───────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppTheme.surfaceCard,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.divider),
            ),
            child: const Row(
              children: [
                Icon(Icons.construction_rounded,
                    color: AppTheme.neonPurple, size: 20),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '更多设置即将上线：速度校准、手柄映射、自定义波特率...',
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(BtStatus s) => switch (s) {
        BtStatus.connected    => 'Connected',
        BtStatus.connecting   => 'Connecting...',
        BtStatus.disconnected => 'Disconnected',
      };

  Color _statusColor(BtStatus s) => switch (s) {
        BtStatus.connected    => AppTheme.neonCyan,
        BtStatus.connecting   => AppTheme.warningAmber,
        BtStatus.disconnected => AppTheme.textSecondary,
      };
}

// ── Helpers ─────────────────────────────────────────────────────────
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        label,
        style: const TextStyle(
          color: AppTheme.neonCyan,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 2.0,
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.items});
  final List<_InfoItem> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.divider),
      ),
      child: Column(
        children: List.generate(items.length, (i) {
          final item = items[i];
          final row = InkWell(
            onTap: item.onTap,
            borderRadius: i == 0
                ? const BorderRadius.vertical(top: Radius.circular(16))
                : i == items.length - 1
                    ? const BorderRadius.vertical(bottom: Radius.circular(16))
                    : BorderRadius.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: Text(item.label,
                        style: const TextStyle(
                            color: AppTheme.textSecondary, fontSize: 13)),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      item.value,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: item.valueColor ?? AppTheme.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
          return Column(
            children: [
              row,
              if (i < items.length - 1)
                const Divider(height: 1, indent: 16, endIndent: 16),
            ],
          );
        }),
      ),
    );
  }
}

class _InfoItem {
  const _InfoItem({
    required this.label,
    required this.value,
    this.valueColor,
    this.onTap,
  });
  final String label;
  final String value;
  final Color? valueColor;
  final VoidCallback? onTap;
}