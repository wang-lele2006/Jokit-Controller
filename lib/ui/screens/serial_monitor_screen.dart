import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../services/bluetooth_service.dart';

class SerialMonitorScreen extends StatefulWidget {
  const SerialMonitorScreen({super.key});

  @override
  State<SerialMonitorScreen> createState() => _SerialMonitorScreenState();
}

class _SerialMonitorScreenState extends State<SerialMonitorScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<LogEntry> _logs = [];
  bool _autoScroll = true;
  bool _hideTelemetry = true; // 默认隐藏 10Hz S:...,P:...,D:... 仪表盘后台遥测帧，突出定值指令回显
  String _rxCarry = '';
  StreamSubscription? _btSub;

  @override
  void initState() {
    super.initState();
    final ble = context.read<BluetoothService>();
    _btSub = ble.dataStream.listen((data) {
      if (!mounted) return;
      try {
        final chunk = utf8.decode(data, allowMalformed: true);
        _rxCarry += chunk;
        final parts = _rxCarry.split('\n');
        _rxCarry = parts.removeLast(); // 保留末尾未结帧残片，解决蓝牙 SPP 分包粘包

        bool added = false;
        for (final rawLine in parts) {
          final line = rawLine.trim();
          if (line.isEmpty) continue;
          final isTelem = line.startsWith('S:') && line.contains(',P:') && line.contains(',D:');
          if (_hideTelemetry && isTelem) continue;
          _logs.add(LogEntry(text: line, isSent: false));
          added = true;
        }
        if (added) {
          setState(() {});
          _scrollToBottom();
        }
      } catch (e) {
        setState(() {
          _logs.add(LogEntry(
            text: "<HEX: ${data.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}>",
            isSent: false,
          ));
        });
        _scrollToBottom();
      }
    });
  }

  @override
  void dispose() {
    _btSub?.cancel();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _sendCommandText(String rawText) {
    final text = rawText.trim();
    if (text.isEmpty) return;

    final ble = context.read<BluetoothService>();
    if (ble.status != BtStatus.connected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('蓝牙未连接，请先在控制页连接 JDY-31')),
      );
      return;
    }

    ble.sendCommand("$text\n");
    setState(() {
      _logs.add(LogEntry(text: text, isSent: true));
    });
    _scrollToBottom();
  }

  void _send() {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    _sendCommandText(text);
    _inputController.clear();
  }

  void _scrollToBottom() {
    if (!_autoScroll) return;
    Future.delayed(const Duration(milliseconds: 80), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    const presets = <MapEntry<String, String>>[
      MapEntry('停机 (0)', '0'),
      MapEntry('顺时针 +3.0', '3.0'),
      MapEntry('顺时针 +5.5', '5.5'),
      MapEntry('顺时针满速 +11', '11.0'),
      MapEntry('逆时针 -3.0', '-3.0'),
      MapEntry('逆时针 -5.5', '-5.5'),
      MapEntry('逆时针满速 -11', '-11.0'),
      MapEntry('查询状态', 'STATUS'),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('SERIAL TERMINAL (定值转速控制)'),
        actions: [
          TextButton.icon(
            onPressed: () => setState(() => _hideTelemetry = !_hideTelemetry),
            icon: Icon(
              _hideTelemetry ? Icons.filter_alt_rounded : Icons.filter_alt_off_rounded,
              size: 18,
              color: _hideTelemetry ? AppTheme.neonCyan : Colors.white38,
            ),
            label: Text(
              _hideTelemetry ? '已过滤遥测' : '显示遥测流',
              style: TextStyle(
                color: _hideTelemetry ? AppTheme.neonCyan : Colors.white38,
                fontSize: 12,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_rounded),
            tooltip: '清空日志',
            onPressed: () => setState(() => _logs.clear()),
          ),
          IconButton(
            icon: Icon(_autoScroll ? Icons.vertical_align_bottom_rounded : Icons.pause_rounded),
            tooltip: '自动滚动',
            onPressed: () => setState(() => _autoScroll = !_autoScroll),
          ),
        ],
      ),
      body: Column(
        children: [
          // 快捷定值速度预设栏
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: presets.map((item) {
                final isStop = item.value == '0';
                final color = isStop ? Colors.redAccent : AppTheme.neonCyan;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    backgroundColor: color.withValues(alpha: 0.12),
                    side: BorderSide(color: color.withValues(alpha: 0.4)),
                    label: Text(
                      item.key,
                      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                    onPressed: () => _sendCommandText(item.value),
                  ),
                );
              }).toList(),
            ),
          ),

          Expanded(
            child: Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.divider),
              ),
              child: _logs.isEmpty
                  ? const Center(
                      child: Text(
                        '直接输入目标角速度 (-11.0 ~ +11.0 rad/s) 发送即可恒速运转\n正数 = 顺时针 (CW)  |  负数 = 逆时针 (CCW)  |  0 或 STOP = 停机',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white30, fontSize: 12, height: 1.6),
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      itemCount: _logs.length,
                      itemBuilder: (context, index) {
                        final log = _logs[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: RichText(
                            text: TextSpan(
                              children: [
                                TextSpan(
                                  text: log.isSent ? '[TX] ' : '[RX] ',
                                  style: TextStyle(
                                    color: log.isSent ? AppTheme.neonCyan : AppTheme.neonPurple,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                  ),
                                ),
                                TextSpan(
                                  text: log.text,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    style: const TextStyle(color: Colors.white, fontFamily: 'monospace'),
                    keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
                    decoration: InputDecoration(
                      hintText: '输入定值速度 (-11.0 ~ +11.0 rad/s，正=顺时针，负=逆时针，0=停)...',
                      hintStyle: const TextStyle(color: Colors.white24, fontSize: 12),
                      filled: true,
                      fillColor: AppTheme.surfaceCard,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _send,
                  icon: const Icon(Icons.send_rounded),
                  style: IconButton.styleFrom(backgroundColor: AppTheme.neonCyan),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class LogEntry {
  final String text;
  final bool isSent;
  final DateTime timestamp;
  LogEntry({required this.text, required this.isSent}) : timestamp = DateTime.now();
}
