import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/app_theme.dart';
import '../../models/controller_config.dart';
import '../../models/device_model.dart';
import '../../models/telemetry_model.dart';
import '../../services/bluetooth_service.dart';
import '../widgets/joystick.dart';

class ControllerScreen extends StatefulWidget {
  const ControllerScreen({super.key});

  @override
  State<ControllerScreen> createState() => _ControllerScreenState();
}

class _ControllerScreenState extends State<ControllerScreen> {
  /// 单 RM6623 最大角速度上限 (rad/s): 上推顺时针 +11.0，下拉逆时针 -11.0
  static const double kMaxSpeedRadS = 11.0;

  ControllerConfig _config = ControllerConfig();
  bool _isEditMode = false;
  bool _isLoading = true;
  StreamSubscription? _dataSub;
  Timer? _periodicTimer;
  bool _hasSentZero = true;
  String _rxCarry = '';

  // 实时摇杆数据 (仅左摇杆上下 _ly 控制电机，右摇杆不参与控制)
  double _lx = 0, _ly = 0, _rx = 0, _ry = 0;

  // 摇杆界面定值速度输入与自动移位锁定状态
  bool _isFixedSpeedLocked = false;
  double _fixedSpeedRadS = 0.0;
  bool _showSpeedKeypad = false;
  String _keypadBuffer = '';
  bool _keypadNegative = false;

  // 实时回传数据 (speed 单位已统一为 rad/s)
  TelemetryData _telemetry = TelemetryData();

  // 地图数据
  String? _mapFilePath;

  @override
  void initState() {
    super.initState();
    _loadConfig();
    _initDataListener();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _startHeartbeat();
  }

  void _startHeartbeat() {
    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(Duration(milliseconds: _config.interval), (timer) {
      final ble = context.read<BluetoothService>();
      if (ble.status != BtStatus.connected || _isEditMode) return;

      final bool isActive = _isFixedSpeedLocked || _ly.abs() > 0.0001;

      // 非零运行（含定值移位锁定）时以 20Hz 持续发包维持下位机 400ms 看门狗；刚归零时补发停机帧
      if (isActive || !_hasSentZero) {
        _performSend(ble);
        _hasSentZero = !isActive;
      }
    });
  }

  void _initDataListener() {
    final ble = context.read<BluetoothService>();
    _dataSub = ble.dataStream.listen((data) {
      try {
        _rxCarry += utf8.decode(data, allowMalformed: true);
        final lines = _rxCarry.split('\n');
        _rxCarry = lines.removeLast();

        TelemetryData? latestTelem;
        for (final rawLine in lines) {
          final line = rawLine.trim();
          if (line.startsWith('S:') && line.contains(':')) {
            latestTelem = TelemetryData.fromString(line);
          }
        }
        if (latestTelem != null && mounted) {
          setState(() {
            _telemetry = latestTelem!;
          });
        }
      } catch (e) {
        debugPrint('[Controller] 数据解码失败: $e');
      }
    });
  }

  Future<void> _loadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = prefs.getString('controller_config');
      if (data != null) {
        setState(() {
          _config = ControllerConfig.deserialize(data);
        });
      }
      _mapFilePath = prefs.getString('map_file_path');
    } catch (e) {
      debugPrint('Error loading config: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
        _startHeartbeat();
      }
    }
  }

  Future<void> _saveConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('controller_config', _config.serialize());
    if (_mapFilePath != null) {
      await prefs.setString('map_file_path', _mapFilePath!);
    } else {
      await prefs.remove('map_file_path');
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('配置已保存'),
          duration: Duration(milliseconds: 800),
          backgroundColor: AppTheme.neonCyan,
        ),
      );
    }
  }

  double _round(double val) => (val * 10).round() / 10.0;

  Future<void> _pickMap() async {
    try {
      FilePickerResult? result = await FilePicker.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );

      if (result != null && result.files.single.path != null) {
        setState(() {
          _mapFilePath = result.files.single.path;
        });
        _saveConfig();
        _triggerVibration(HapticFeedback.mediumImpact);
      }
    } catch (e) {
      debugPrint('Error picking map: $e');
    }
  }

  double _applySensitivity(double val) {
    double input = (val / 10.0).clamp(-1.0, 1.0);
    double absInput = input.abs();

    if (absInput < _config.deadzone) return 0.0;

    double normalized = (absInput - _config.deadzone) / (1.0 - _config.deadzone);
    double sign = input.sign;

    double output = _config.expo * (normalized * normalized * normalized) +
        (1.0 - _config.expo) * normalized;

    return _round(output * sign * 10.0);
  }

  /// 手指触碰左摇杆时立即解除定值锁定，交还手动跟手控制
  void _onLeftJoystickManualTouch() {
    if (_isEditMode) return;
    if (_isFixedSpeedLocked) {
      setState(() {
        _isFixedSpeedLocked = false;
        _fixedSpeedRadS = 0.0;
      });
      _triggerVibration(HapticFeedback.selectionClick);
    }
  }

  void _onLeftJoystickChanged(double x, double y) {
    if (_isEditMode || _isFixedSpeedLocked) return;
    final nx = _applySensitivity(x);
    final ny = _applySensitivity(y);
    if (nx == _lx && ny == _ly) return;

    setState(() {
      _lx = nx;
      _ly = ny;
    });

    if (ny == 0) _triggerVibration(HapticFeedback.mediumImpact);
  }

  /// 右摇杆仅保留界面显示，不参与任何电机控制输出
  void _onRightJoystickChanged(double x, double y) {
    if (_isEditMode) return;
    final nx = _applySensitivity(x);
    final ny = _applySensitivity(y);
    if (nx == _rx && ny == _ry) return;

    setState(() {
      _rx = nx;
      _ry = ny;
    });
  }

  /// 应用摇杆界面的定值速度输入 (单位: rad/s，范围 [-11.0, +11.0])
  /// 输入后左摇杆自动平滑移动至对应上下比例位置并锁定，持续以 20Hz 下发精确速度
  void _applyFixedSpeed(double targetRadS) {
    final double clamped = targetRadS.clamp(-kMaxSpeedRadS, kMaxSpeedRadS);
    final ble = context.read<BluetoothService>();

    if (clamped.abs() < 0.005) {
      setState(() {
        _isFixedSpeedLocked = false;
        _fixedSpeedRadS = 0.0;
        _lx = 0.0;
        _ly = 0.0;
        _hasSentZero = false;
      });
      if (ble.status == BtStatus.connected && !_isEditMode) {
        _performSend(ble);
        _hasSentZero = true;
      }
      _triggerVibration(HapticFeedback.mediumImpact);
      return;
    }

    // 绕过死区与 Expo 曲线，精确线性反算左摇杆 Y 轴量 [-10.0, +10.0]
    final double ratio = clamped / kMaxSpeedRadS; // [-1.0, +1.0]
    setState(() {
      _isFixedSpeedLocked = true;
      _fixedSpeedRadS = clamped;
      _lx = 0.0;
      _ly = ratio * 10.0;
      _hasSentZero = false;
    });

    if (ble.status == BtStatus.connected && !_isEditMode) {
      _performSend(ble);
    }
    _triggerVibration(HapticFeedback.heavyImpact);
  }

  void _openFixedSpeedKeypad() {
    setState(() {
      if (_isFixedSpeedLocked && _fixedSpeedRadS.abs() >= 0.01) {
        _keypadNegative = _fixedSpeedRadS < 0;
        _keypadBuffer = _fixedSpeedRadS.abs().toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '');
      } else {
        _keypadNegative = false;
        _keypadBuffer = '';
      }
      _showSpeedKeypad = true;
    });
  }

  void _performSend(BluetoothService ble) {
    // 严格仅发送左摇杆上下 (_ly)，强制屏蔽左摇杆横向与整个右摇杆 (p1=0, p3=0)
    final double effectiveLy = _ly.clamp(-10.0, 10.0);

    if (_config.protocolType == ProtocolType.binary) {
      final packet = Uint8List(9);
      final view = ByteData.view(packet.buffer);

      packet[0] = _config.header;

      int p1 = 0, p2 = 0, p3 = 0;
      int cmd = _config.cmd;

      switch (_config.moveMode) {
        case MoveMode.rectangular:
          cmd = 0x01;
          p1 = 0;
          p2 = (effectiveLy * _config.scale).round();
          p3 = 0;
          break;
        case MoveMode.polar:
          cmd = 0x02;
          p1 = (effectiveLy.abs() * _config.scale).round();
          final double angle = effectiveLy >= 0 ? 90.0 : 270.0;
          p2 = (angle * 100).round();
          p3 = 0;
          break;
        case MoveMode.vector:
          cmd = 0x03;
          p1 = 500;
          p2 = ((effectiveLy + 10.0) * 50.0).round().clamp(0, 1000);
          p3 = 500;
          break;
      }

      packet[1] = cmd;
      view.setInt16(2, p1, Endian.big);
      view.setInt16(4, p2, Endian.big);
      view.setInt16(6, p3, Endian.big);

      int sum = 0;
      for (int i = 0; i < 8; i++) {
        sum += packet[i];
      }
      packet[8] = sum & 0xFF;

      ble.sendRawData(packet);
    } else {
      final double targetRadS = (effectiveLy / 10.0) * kMaxSpeedRadS;
      ble.sendCommand("${targetRadS.toStringAsFixed(2)}\n");
    }
  }

  Future<void> _showDeviceList() async {
    final ble = context.read<BluetoothService>();
    ble.getBondedDevices();

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final bleWatch = context.watch<BluetoothService>();
          final devices = bleWatch.bondedDevices;
          final discovered = bleWatch.discoveredDevices;

          return Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      const Text('蓝牙设备 (JDY-31)', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                      const Spacer(),
                      IconButton(
                        icon: Icon(bleWatch.isDiscovering ? Icons.stop_circle_rounded : Icons.sync_rounded, color: AppTheme.neonCyan),
                        onPressed: () {
                          if (bleWatch.isDiscovering) {
                            bleWatch.stopDiscovery();
                          } else {
                            bleWatch.startDiscovery();
                          }
                        },
                      ),
                      if (bleWatch.status == BtStatus.connected)
                        TextButton(
                          onPressed: () {
                            bleWatch.disconnect();
                            Navigator.pop(ctx);
                          },
                          child: const Text('断开', style: TextStyle(color: Colors.redAccent)),
                        ),
                    ],
                  ),
                ),
                if (bleWatch.isDiscovering)
                  const LinearProgressIndicator(backgroundColor: Colors.transparent, color: AppTheme.neonCyan, minHeight: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    children: [
                      if (devices.isNotEmpty) ...[
                        const _ListHeader(text: '已配对设备'),
                        ...devices.map((d) => _DeviceTile(
                              device: d,
                              isSelected: bleWatch.connectedDevice?.address == d.address,
                              onTap: () => _connectTo(d),
                            )),
                      ],
                      if (discovered.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const _ListHeader(text: '发现新设备 (JDY-31 可能在此)'),
                        ...discovered.map((d) => _DeviceTile(
                              device: d,
                              isSelected: bleWatch.connectedDevice?.address == d.address,
                              onTap: () => _connectTo(d),
                            )),
                      ],
                      if (devices.isEmpty && discovered.isEmpty && !bleWatch.isDiscovering)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: Center(child: Text('未找到设备，点击右上角搜索', style: TextStyle(color: Colors.white24))),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _connectTo(DeviceModel d) async {
    final ble = context.read<BluetoothService>();
    Navigator.pop(context);

    final error = await ble.connect(d.address);
    if (error != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), backgroundColor: Colors.redAccent, behavior: SnackBarBehavior.floating),
      );
    } else {
      _triggerVibration(HapticFeedback.lightImpact);
    }
  }

  void _triggerVibration(Future<void> Function() feedback) {
    if (_config.vibrationEnabled) {
      feedback();
    }
  }

  @override
  void dispose() {
    _periodicTimer?.cancel();
    _dataSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final ble = context.watch<BluetoothService>();
    final isConnected = ble.status == BtStatus.connected;
    final viewPadding = MediaQuery.of(context).padding;
    final double currentTargetRadS = (_ly / 10.0) * kMaxSpeedRadS;
    final Offset? lockedLeftPos =
        _isFixedSpeedLocked ? Offset(0.0, (_fixedSpeedRadS / kMaxSpeedRadS).clamp(-1.0, 1.0)) : null;

    return Scaffold(
      backgroundColor: AppTheme.background,
      resizeToAvoidBottomInset: false,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppTheme.background, Color(0xFF0A0E1A)],
          ),
        ),
        child: Stack(
          children: [
            // 1. 编辑模式背景网格
            if (_isEditMode) Positioned.fill(child: CustomPaint(painter: _GridPainter())),

            // 2. 底部实时遥测仪表盘 (统一显示 rad/s 与顺逆时针 CW/CCW)
            if (!_isEditMode)
              IgnorePointer(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.only(
                      bottom: viewPadding.bottom + 10,
                      top: 10,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Colors.black.withValues(alpha: 0.72), Colors.transparent],
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _BottomStatus(telemetry: _telemetry),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _TargetSpeedBadge(
                              targetRadS: currentTargetRadS,
                              isLocked: _isFixedSpeedLocked,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // 3. 左摇杆 (唯一有效电机调速轴: 上推顺时针 +11 rad/s，下拉逆时针 -11 rad/s；支持定值自动移位锁定)
            Positioned(
              left: _config.leftPos.dx,
              top: _config.leftPos.dy,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_isEditMode)
                    const Text(
                      '▲ 顺时针 (+11 rad/s)',
                      style: TextStyle(color: Colors.white38, fontSize: 10, fontWeight: FontWeight.bold),
                    ),
                  _CustomizableJoystick(
                    config: _config,
                    isLeft: true,
                    isEditMode: _isEditMode,
                    lockedNormalizedPos: lockedLeftPos,
                    onManualTouchStart: _onLeftJoystickManualTouch,
                    onChanged: _onLeftJoystickChanged,
                    onUpdate: () => setState(() {}),
                  ),
                  if (!_isEditMode)
                    const Text(
                      '▼ 逆时针 (-11 rad/s)',
                      style: TextStyle(color: Colors.white38, fontSize: 10, fontWeight: FontWeight.bold),
                    ),
                ],
              ),
            ),

            // 4. 右摇杆 (已禁用电机输出，消除与左摇杆功能重复)
            Positioned(
              left: _config.rightPos.dx,
              top: _config.rightPos.dy,
              child: Opacity(
                opacity: _isEditMode ? 1.0 : 0.35,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_isEditMode)
                      const Text(
                        '右摇杆 (未绑定电机)',
                        style: TextStyle(color: Colors.white24, fontSize: 10),
                      ),
                    _CustomizableJoystick(
                      config: _config,
                      isLeft: false,
                      isEditMode: _isEditMode,
                      onChanged: _onRightJoystickChanged,
                      onUpdate: () => setState(() {}),
                    ),
                  ],
                ),
              ),
            ),

            // 5. 顶部状态与控制栏
            Positioned(
              top: viewPadding.top + 5,
              left: 0,
              right: 0,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _FloatingActionButton(
                          icon: Icons.arrow_back_ios_new_rounded,
                          onPressed: () {
                            if (_isFixedSpeedLocked) {
                              _applyFixedSpeed(0.0);
                            }
                            Navigator.of(context).maybePop();
                          },
                        ),
                        const SizedBox(width: 10),
                        GestureDetector(
                          onTap: _showDeviceList,
                          child: _ConnectionStatus(isConnected: isConnected, deviceName: ble.connectedDevice?.name),
                        ),
                      ],
                    ),
                    _isEditMode
                        ? _SizeControlPanel(config: _config, onUpdate: () => setState(() {}))
                        : _MiniMap(
                            mapPath: _mapFilePath,
                            onTap: _pickMap,
                          ),
                    Row(
                      children: [
                        if (_isEditMode) ...[
                          _FloatingActionButton(icon: Icons.settings_ethernet_rounded, onPressed: _showProtocolSettings),
                          const SizedBox(width: 12),
                        ],
                        _FloatingActionButton(
                          icon: _isEditMode ? Icons.save_rounded : Icons.dashboard_customize_rounded,
                          color: _isEditMode ? Colors.greenAccent : AppTheme.neonCyan,
                          onPressed: () {
                            setState(() => _isEditMode = !_isEditMode);
                            if (!_isEditMode) _saveConfig();
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // 6. 左下角：定值速度输入胶囊 + 一键归零停机按钮
            if (!_isEditMode)
              Positioned(
                bottom: viewPadding.bottom + 16,
                left: 20,
                child: _FixedSpeedCapsule(
                  isLocked: _isFixedSpeedLocked,
                  fixedSpeedRadS: _fixedSpeedRadS,
                  onOpenKeypad: _openFixedSpeedKeypad,
                  onStopZero: () => _applyFixedSpeed(0.0),
                ),
              ),

            // 7. 右侧悬浮数字输入小键盘面板 (不遮挡左侧摇杆，点击执行即可实时观察左摇杆自动移位)
            if (_showSpeedKeypad && !_isEditMode)
              Positioned(
                right: 20,
                top: viewPadding.top + 56,
                bottom: viewPadding.bottom + 12,
                child: _SciFiSpeedKeypadPanel(
                  buffer: _keypadBuffer,
                  isNegative: _keypadNegative,
                  maxSpeed: kMaxSpeedRadS,
                  onDigit: (ch) {
                    setState(() {
                      if (ch == '.') {
                        if (!_keypadBuffer.contains('.')) {
                          _keypadBuffer = _keypadBuffer.isEmpty ? '0.' : '$_keypadBuffer.';
                        }
                      } else if (_keypadBuffer.length < 6) {
                        _keypadBuffer = (_keypadBuffer == '0') ? ch : '$_keypadBuffer$ch';
                      }
                    });
                  },
                  onToggleSign: () => setState(() => _keypadNegative = !_keypadNegative),
                  onBackspace: () {
                    setState(() {
                      if (_keypadBuffer.isNotEmpty) {
                        _keypadBuffer = _keypadBuffer.substring(0, _keypadBuffer.length - 1);
                      }
                    });
                  },
                  onClearZero: () {
                    setState(() {
                      _keypadBuffer = '0';
                      _keypadNegative = false;
                    });
                    _applyFixedSpeed(0.0);
                  },
                  onPreset: (val) {
                    setState(() {
                      _keypadNegative = val < 0;
                      _keypadBuffer = val.abs().toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
                    });
                    _applyFixedSpeed(val);
                  },
                  onConfirm: () {
                    final parsed = double.tryParse(_keypadBuffer) ?? 0.0;
                    final signedVal = _keypadNegative ? -parsed : parsed;
                    _applyFixedSpeed(signedVal);
                    setState(() => _showSpeedKeypad = false);
                  },
                  onClose: () => setState(() => _showSpeedKeypad = false),
                ),
              ),

            if (_isEditMode)
              Positioned(
                bottom: viewPadding.bottom + 20,
                left: 20,
                child: const IgnorePointer(
                  child: _HintBadge(text: "编辑模式：拖动摇杆调整位置，滑块调整大小"),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showProtocolSettings() {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: AppTheme.neonCyan.withValues(alpha: 0.3)),
          ),
          title: const Row(
            children: [
              Icon(Icons.settings_input_component_rounded, color: AppTheme.neonCyan),
              SizedBox(width: 12),
              Text('协议深度定制', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SettingsGroup(
                    title: '通信频率 (LINK)',
                    icon: Icons.lan_rounded,
                    children: [
                      _ProtocolField(
                        label: '指令发送间隔 (ms，默认 50ms = 20Hz)',
                        initialValue: _config.interval.toString(),
                        isNumeric: true,
                        onChanged: (v) => _config.interval = (int.tryParse(v) ?? 50).clamp(20, 200),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _SettingsGroup(
                    title: '手动推杆灵敏度 (仅影响手指推杆，不影响定值输入精度)',
                    icon: Icons.tune_rounded,
                    children: [
                      _SliderField(
                        label: '死区 (Deadzone): ${(_config.deadzone * 100).toInt()}%',
                        value: _config.deadzone,
                        onChanged: (v) => setDialogState(() => _config.deadzone = v),
                      ),
                      const SizedBox(height: 12),
                      _SliderField(
                        label: '指数曲线 (Expo): ${(_config.expo * 100).toInt()}%',
                        value: _config.expo,
                        onChanged: (v) => setDialogState(() => _config.expo = v),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Text('开启触感反馈', style: TextStyle(color: Colors.white54, fontSize: 11)),
                          const Spacer(),
                          Switch(
                            value: _config.vibrationEnabled,
                            onChanged: (v) => setDialogState(() => _config.vibrationEnabled = v),
                            activeColor: AppTheme.neonCyan,
                            activeTrackColor: AppTheme.neonCyan.withValues(alpha: 0.2),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _SettingsGroup(
                    title: '报文格式 (DATA)',
                    icon: Icons.data_object_rounded,
                    children: [
                      Row(
                        children: [
                          const Text('协议模式', style: TextStyle(color: Colors.white54, fontSize: 12)),
                          const Spacer(),
                          _CompactToggle(
                            label: '二进制 (推荐)',
                            isSelected: _config.protocolType == ProtocolType.binary,
                            onTap: () => setDialogState(() => _config.protocolType = ProtocolType.binary),
                            activeColor: AppTheme.neonCyan,
                          ),
                          const SizedBox(width: 8),
                          _CompactToggle(
                            label: 'ASCII 定值',
                            isSelected: _config.protocolType == ProtocolType.string,
                            onTap: () => setDialogState(() => _config.protocolType = ProtocolType.string),
                            activeColor: AppTheme.neonPurple,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_config.protocolType == ProtocolType.binary) ...[
                        _ProtocolField(
                          label: '帧头 Header (HEX)',
                          initialValue: _config.header.toRadixString(16).toUpperCase(),
                          onChanged: (v) => _config.header = int.tryParse(v, radix: 16) ?? 0xAA,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                setDialogState(() {
                  _config = ControllerConfig();
                });
                setState(() {});
              },
              child: const Text('恢复默认', style: TextStyle(color: Colors.white38)),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                setState(() {});
                _saveConfig();
                _startHeartbeat();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.neonCyan.withValues(alpha: 0.2),
                foregroundColor: AppTheme.neonCyan,
                side: const BorderSide(color: AppTheme.neonCyan),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('应用并保存', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
}

// ── 新增：左下角定值速度状态胶囊组件 ─────────────────────────────────────

class _FixedSpeedCapsule extends StatelessWidget {
  final bool isLocked;
  final double fixedSpeedRadS;
  final VoidCallback onOpenKeypad;
  final VoidCallback onStopZero;

  const _FixedSpeedCapsule({
    required this.isLocked,
    required this.fixedSpeedRadS,
    required this.onOpenKeypad,
    required this.onStopZero,
  });

  @override
  Widget build(BuildContext context) {
    final Color accent = isLocked ? Colors.orangeAccent : AppTheme.neonCyan;
    final String dirText = fixedSpeedRadS > 0 ? '顺时针 CW' : '逆时针 CCW';

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onOpenKeypad,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isLocked ? Colors.orangeAccent.withValues(alpha: 0.22) : AppTheme.surfaceCard.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: accent.withValues(alpha: 0.7), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: isLocked ? 0.25 : 0.1),
                  blurRadius: 12,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(isLocked ? Icons.lock_clock_rounded : Icons.speed_rounded,
                    color: accent, size: 18),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isLocked
                          ? '定速锁定: ${fixedSpeedRadS >= 0 ? "+" : ""}${fixedSpeedRadS.toStringAsFixed(2)} rad/s'
                          : '定值速度输入',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        fontFamily: isLocked ? 'monospace' : null,
                      ),
                    ),
                    Text(
                      isLocked ? '$dirText · 触碰左摇杆解除' : '点击输入 -11.0 ~ +11.0 rad/s',
                      style: TextStyle(color: accent.withValues(alpha: 0.85), fontSize: 9),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (isLocked) ...[
          const SizedBox(width: 8),
          GestureDetector(
            onTap: onStopZero,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.7), width: 1.5),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.stop_circle_outlined, color: Colors.redAccent, size: 16),
                  SizedBox(width: 4),
                  Text('归零', style: TextStyle(color: Colors.redAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ── 新增：右侧悬浮不遮挡数字输入小键盘面板 ───────────────────────────────

class _SciFiSpeedKeypadPanel extends StatelessWidget {
  final String buffer;
  final bool isNegative;
  final double maxSpeed;
  final ValueChanged<String> onDigit;
  final VoidCallback onToggleSign;
  final VoidCallback onBackspace;
  final VoidCallback onClearZero;
  final ValueChanged<double> onPreset;
  final VoidCallback onConfirm;
  final VoidCallback onClose;

  const _SciFiSpeedKeypadPanel({
    required this.buffer,
    required this.isNegative,
    required this.maxSpeed,
    required this.onDigit,
    required this.onToggleSign,
    required this.onBackspace,
    required this.onClearZero,
    required this.onPreset,
    required this.onConfirm,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final double rawVal = double.tryParse(buffer) ?? 0.0;
    final double signedVal = (isNegative ? -rawVal : rawVal).clamp(-maxSpeed, maxSpeed);
    final bool overLimit = rawVal > maxSpeed;
    final String displayStr = buffer.isEmpty ? '0' : '${isNegative ? "-" : "+"}$buffer';
    final String dirLabel = rawVal == 0
        ? '静止停机'
        : (isNegative ? '▼ 逆时针 (CCW)' : '▲ 顺时针 (CW)');

    return Container(
      width: 290,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xEB0D1322),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.neonCyan.withValues(alpha: 0.5), width: 1.5),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.6), blurRadius: 20, spreadRadius: 4),
        ],
      ),
      child: Column(
        children: [
          // 标题与关闭
          Row(
            children: [
              const Icon(Icons.dialpad_rounded, color: AppTheme.neonCyan, size: 15),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  '定值角速度设定 (-11 ~ +11 rad/s)',
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
              GestureDetector(
                onTap: onClose,
                child: const Icon(Icons.close_rounded, color: Colors.white54, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // 数值显示屏
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: overLimit ? Colors.orangeAccent : Colors.white12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dirLabel,
                      style: TextStyle(
                        color: isNegative ? Colors.redAccent : Colors.greenAccent,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (overLimit)
                      Text(
                        '自动限幅至 ${signedVal.toStringAsFixed(1)}',
                        style: const TextStyle(color: Colors.orangeAccent, fontSize: 9),
                      ),
                  ],
                ),
                Text(
                  '$displayStr rad/s',
                  style: const TextStyle(
                    color: AppTheme.neonCyan,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),

          // 快捷预设行
          Row(
            children: [
              _presetBtn('+3', 3.0, AppTheme.neonCyan),
              _presetBtn('+5.5', 5.5, AppTheme.neonCyan),
              _presetBtn('+11', 11.0, AppTheme.neonCyan),
              _presetBtn('-5.5', -5.5, Colors.orangeAccent),
              _presetBtn('停0', 0.0, Colors.redAccent),
            ],
          ),
          const SizedBox(height: 6),

          // 数字按键网格
          Expanded(
            child: Column(
              children: [
                _keyRow([
                  _keyBtn('7', () => onDigit('7')),
                  _keyBtn('8', () => onDigit('8')),
                  _keyBtn('9', () => onDigit('9')),
                  _keyBtn('⌫', onBackspace, color: Colors.white70),
                ]),
                _keyRow([
                  _keyBtn('4', () => onDigit('4')),
                  _keyBtn('5', () => onDigit('5')),
                  _keyBtn('6', () => onDigit('6')),
                  _keyBtn(isNegative ? '逆 -' : '顺 +', onToggleSign,
                      color: isNegative ? Colors.redAccent : Colors.greenAccent),
                ]),
                _keyRow([
                  _keyBtn('1', () => onDigit('1')),
                  _keyBtn('2', () => onDigit('2')),
                  _keyBtn('3', () => onDigit('3')),
                  _keyBtn('归零', onClearZero, color: Colors.redAccent),
                ]),
                _keyRow([
                  _keyBtn('0', () => onDigit('0')),
                  _keyBtn('.', () => onDigit('.')),
                  Expanded(
                    flex: 2,
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: ElevatedButton(
                        onPressed: onConfirm,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.neonCyan.withValues(alpha: 0.25),
                          foregroundColor: AppTheme.neonCyan,
                          padding: EdgeInsets.zero,
                          side: const BorderSide(color: AppTheme.neonCyan),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('执行并移杆', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _presetBtn(String label, double val, Color color) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: GestureDetector(
          onTap: () => onPreset(val),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: color.withValues(alpha: 0.4)),
            ),
            child: Text(label, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold)),
          ),
        ),
      ),
    );
  }

  Widget _keyRow(List<Widget> children) {
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _keyBtn(String label, VoidCallback onTap, {Color color = Colors.white}) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Center(
              child: Text(
                label,
                style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TargetSpeedBadge extends StatelessWidget {
  final double targetRadS;
  final bool isLocked;

  const _TargetSpeedBadge({required this.targetRadS, required this.isLocked});

  @override
  Widget build(BuildContext context) {
    final String dir = targetRadS.abs() < 0.01
        ? '静止'
        : (targetRadS > 0 ? '顺时针 CW' : '逆时针 CCW');
    final Color color = isLocked ? Colors.orangeAccent : AppTheme.neonCyan;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        '左摇杆目标: ${targetRadS >= 0 ? "+" : ""}${targetRadS.toStringAsFixed(2)} rad/s ($dir)',
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.bold,
          fontFamily: 'monospace',
        ),
      ),
    );
  }
}

// ── 子组件：可自定义的摇杆包装器 ──────────────────────────────────────────

class _CustomizableJoystick extends StatelessWidget {
  final ControllerConfig config;
  final bool isLeft;
  final bool isEditMode;
  final Offset? lockedNormalizedPos;
  final VoidCallback? onManualTouchStart;
  final Function(double x, double y) onChanged;
  final VoidCallback onUpdate;

  const _CustomizableJoystick({
    required this.config,
    required this.isLeft,
    required this.isEditMode,
    this.lockedNormalizedPos,
    this.onManualTouchStart,
    required this.onChanged,
    required this.onUpdate,
  });

  @override
  Widget build(BuildContext context) {
    final double radius = isLeft ? config.leftSize : config.rightSize;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: isEditMode
          ? (d) {
              if (isLeft) {
                config.leftPos += d.delta;
              } else {
                config.rightPos += d.delta;
              }
              onUpdate();
            }
          : null,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: isEditMode
            ? BoxDecoration(
                color: AppTheme.neonCyan.withValues(alpha: 0.1),
                border: Border.all(color: AppTheme.neonCyan.withValues(alpha: 0.3), width: 2),
                borderRadius: BorderRadius.circular(radius + 20),
              )
            : null,
        child: AbsorbPointer(
          absorbing: isEditMode,
          child: VirtualJoystick(
            radius: radius,
            lockedNormalizedPos: lockedNormalizedPos,
            onManualTouchStart: onManualTouchStart,
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }
}

class _SizeControlPanel extends StatelessWidget {
  final ControllerConfig config;
  final VoidCallback onUpdate;

  const _SizeControlPanel({required this.config, required this.onUpdate});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SizeSlider(
            label: '左摇杆',
            value: config.leftSize,
            onChanged: (v) {
              config.leftSize = v;
              onUpdate();
            },
          ),
          const SizedBox(width: 20),
          Container(width: 1, height: 30, color: Colors.white10),
          const SizedBox(width: 20),
          _SizeSlider(
            label: '右摇杆',
            value: config.rightSize,
            onChanged: (v) {
              config.rightSize = v;
              onUpdate();
            },
          ),
        ],
      ),
    );
  }
}

class _SizeSlider extends StatelessWidget {
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  const _SizeSlider({required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 10)),
        SizedBox(
          width: 120,
          height: 30,
          child: SliderTheme(
            data: SliderThemeData(
              activeTrackColor: AppTheme.neonCyan,
              thumbColor: Colors.white,
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            ),
            child: Slider(
              value: value,
              min: 60,
              max: 200,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

// ── 辅助 UI 组件 ─────────────────────────────────────────────────────────

class _ConnectionStatus extends StatefulWidget {
  final bool isConnected;
  final String? deviceName;
  const _ConnectionStatus({required this.isConnected, this.deviceName});

  @override
  State<_ConnectionStatus> createState() => _ConnectionStatusState();
}

class _ConnectionStatusState extends State<_ConnectionStatus> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _animation = Tween<double>(begin: 0.4, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: widget.isConnected ? AppTheme.neonCyan.withValues(alpha: 0.5) : AppTheme.divider),
        boxShadow: widget.isConnected
            ? [
                BoxShadow(
                  color: AppTheme.neonCyan.withValues(alpha: 0.1),
                  blurRadius: 10,
                  spreadRadius: 1,
                )
              ]
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FadeTransition(
            opacity: widget.isConnected ? _animation : const AlwaysStoppedAnimation(1.0),
            child: Icon(
              widget.isConnected ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
              color: widget.isConnected ? AppTheme.neonCyan : AppTheme.textSecondary,
              size: 18,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            widget.isConnected ? (widget.deviceName ?? 'Connected') : '未连接',
            style: TextStyle(
              color: widget.isConnected ? AppTheme.neonCyan : AppTheme.textSecondary,
              fontSize: 13,
              fontWeight: widget.isConnected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomStatus extends StatelessWidget {
  final TelemetryData telemetry;

  const _BottomStatus({required this.telemetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CompactGauge(
            label: 'rad/s',
            value: telemetry.speed,
            max: 11.0,
            decimals: 2,
            color: AppTheme.neonCyan,
          ),
          const SizedBox(width: 20),
          _DirectionIndicator(direction: telemetry.direction),
          const SizedBox(width: 20),
          _CompactGauge(
            label: 'LOAD %',
            value: telemetry.dutyCycle,
            max: 100.0,
            decimals: 0,
            color: AppTheme.neonPurple,
          ),
        ],
      ),
    );
  }
}

class _CompactGauge extends StatelessWidget {
  final String label;
  final double value;
  final double max;
  final int decimals;
  final Color color;

  const _CompactGauge({
    required this.label,
    required this.value,
    required this.max,
    required this.decimals,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final double percent = (value / max).clamp(0.0, 1.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: const Size(52, 52),
              painter: _GaugePainter(percent: 1.0, color: Colors.white10),
            ),
            CustomPaint(
              size: const Size(52, 52),
              painter: _GaugePainter(percent: percent, color: color),
            ),
            Text(
              value.toStringAsFixed(decimals),
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900, fontFamily: 'monospace'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(color: color.withValues(alpha: 0.7), fontSize: 8, fontWeight: FontWeight.bold, letterSpacing: 1)),
      ],
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double percent;
  final Color color;

  _GaugePainter({required this.percent, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    const startAngle = 0.75 * 3.14159;
    const sweepAngle = 1.5 * 3.14159;

    canvas.drawArc(
      Rect.fromLTWH(0, 0, size.width, size.height),
      startAngle,
      sweepAngle * percent,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _GaugePainter oldDelegate) => oldDelegate.percent != percent;
}

class _DirectionIndicator extends StatelessWidget {
  final String direction;
  const _DirectionIndicator({required this.direction});

  @override
  Widget build(BuildContext context) {
    Color color;
    IconData icon;
    String label;

    switch (direction.toUpperCase()) {
      case 'F':
        color = Colors.greenAccent;
        icon = Icons.rotate_right_rounded;
        label = 'CW 顺时针';
        break;
      case 'B':
        color = Colors.redAccent;
        icon = Icons.rotate_left_rounded;
        label = 'CCW 逆时针';
        break;
      default:
        color = Colors.white24;
        icon = Icons.pause_circle_outline_rounded;
        label = 'IDLE';
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: 0.1),
            border: Border.all(color: color.withValues(alpha: 0.3), width: 1.5),
          ),
          child: Icon(icon, color: color, size: 24),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(color: color.withValues(alpha: 0.8), fontSize: 8, fontWeight: FontWeight.bold, letterSpacing: 0.5),
        ),
      ],
    );
  }
}

class _SliderField extends StatelessWidget {
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  const _SliderField({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
        SliderTheme(
          data: SliderThemeData(
            activeTrackColor: AppTheme.neonCyan,
            inactiveTrackColor: Colors.white10,
            thumbColor: Colors.white,
            overlayColor: AppTheme.neonCyan.withValues(alpha: 0.2),
            trackHeight: 2,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          ),
          child: Slider(
            value: value,
            min: 0.0,
            max: 1.0,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _ListHeader extends StatelessWidget {
  final String text;
  const _ListHeader({required this.text});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 5),
      child: Text(text, style: const TextStyle(color: AppTheme.neonCyan, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1)),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  final DeviceModel device;
  final bool isSelected;
  final VoidCallback onTap;

  const _DeviceTile({required this.device, required this.isSelected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(Icons.bluetooth_rounded, color: isSelected ? AppTheme.neonCyan : Colors.white38),
      title: Text(device.name.isEmpty ? 'Unknown Device' : device.name,
          style: TextStyle(color: isSelected ? AppTheme.neonCyan : Colors.white, fontSize: 14)),
      subtitle: Text(device.address, style: const TextStyle(color: Colors.white24, fontSize: 10)),
      trailing: isSelected
          ? const Icon(Icons.check_circle_outline_rounded, color: AppTheme.neonCyan)
          : const Icon(Icons.chevron_right_rounded, color: Colors.white10),
      onTap: onTap,
    );
  }
}

class _ProtocolField extends StatefulWidget {
  final String label;
  final String initialValue;
  final ValueChanged<String> onChanged;
  final bool isNumeric;

  const _ProtocolField({
    required this.label,
    required this.initialValue,
    required this.onChanged,
    this.isNumeric = false,
  });

  @override
  State<_ProtocolField> createState() => _ProtocolFieldState();
}

class _ProtocolFieldState extends State<_ProtocolField> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void didUpdateWidget(_ProtocolField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialValue != _controller.text && !_controller.selection.isValid) {
      _controller.text = widget.initialValue;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      style: const TextStyle(color: Colors.white, fontFamily: 'monospace'),
      keyboardType: widget.isNumeric ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(
        labelText: widget.label,
        labelStyle: const TextStyle(color: Colors.white54),
        enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
        focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: AppTheme.neonCyan)),
      ),
      onChanged: widget.onChanged,
    );
  }
}

class _HintBadge extends StatelessWidget {
  final String text;
  const _HintBadge({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.5)),
      ),
      child: Text(text, style: const TextStyle(color: Colors.orange, fontSize: 10, fontWeight: FontWeight.bold)),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.neonCyan.withValues(alpha: 0.05)
      ..strokeWidth = 1;
    final thickPaint = Paint()
      ..color = AppTheme.neonCyan.withValues(alpha: 0.15)
      ..strokeWidth = 1.5;
    const step = 40.0;

    for (double i = 0; i < size.width; i += step) {
      canvas.drawLine(Offset(i, 0), Offset(i, size.height), (i % (step * 5) == 0) ? thickPaint : paint);
    }
    for (double i = 0; i < size.height; i += step) {
      canvas.drawLine(Offset(0, i), Offset(size.width, i), (i % (step * 5) == 0) ? thickPaint : paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SettingsGroup extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _SettingsGroup({required this.title, required this.icon, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppTheme.neonCyan, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(color: AppTheme.neonCyan, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }
}

class _CompactToggle extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final Color activeColor;

  const _CompactToggle({
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? activeColor.withValues(alpha: 0.2) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: isSelected ? activeColor : Colors.white12),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? activeColor : Colors.white38,
            fontSize: 10,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}

class _FloatingActionButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final Color color;

  const _FloatingActionButton({
    required this.icon,
    required this.onPressed,
    this.color = AppTheme.neonCyan,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: IconButton(
        icon: Icon(icon, color: color, size: 20),
        onPressed: onPressed,
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

class _MiniMap extends StatefulWidget {
  final String? mapPath;
  final VoidCallback onTap;
  const _MiniMap({super.key, this.mapPath, required this.onTap});

  @override
  State<_MiniMap> createState() => _MiniMapState();
}

class _MiniMapState extends State<_MiniMap> with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 140,
      height: 60,
      decoration: BoxDecoration(
        color: AppTheme.surfaceCard.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.neonCyan.withValues(alpha: 0.2)),
        boxShadow: [
          BoxShadow(color: AppTheme.neonCyan.withValues(alpha: 0.05), blurRadius: 10, spreadRadius: -2),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: GestureDetector(
        onTap: widget.onTap,
        child: Stack(
          children: [
            if (widget.mapPath != null)
              Positioned.fill(
                child: Opacity(
                  opacity: 0.6,
                  child: Image.file(
                    File(widget.mapPath!),
                    fit: BoxFit.cover,
                    errorBuilder: (ctx, err, stack) => const Center(
                      child: Icon(Icons.broken_image_outlined, color: Colors.redAccent, size: 20),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: RotationTransition(
                turns: _controller,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: SweepGradient(
                      center: Alignment.center,
                      colors: [
                        Colors.transparent,
                        AppTheme.neonCyan.withValues(alpha: 0.15),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.5, 1.0],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(child: CustomPaint(painter: _MiniMapGridPainter())),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.mapPath != null ? Icons.layers_outlined : Icons.add_photo_alternate_outlined,
                      size: 14, color: AppTheme.neonCyan),
                  const SizedBox(height: 2),
                  Text(
                    widget.mapPath != null ? 'MAP LOADED' : 'IMPORT MAP',
                    style: TextStyle(
                      color: AppTheme.neonCyan.withValues(alpha: 0.7),
                      fontSize: 7,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2,
                    ),
                  ),
                ],
              ),
            ),
            _buildCorner(Alignment.topLeft),
            _buildCorner(Alignment.topRight),
            _buildCorner(Alignment.bottomLeft),
            _buildCorner(Alignment.bottomRight),
          ],
        ),
      ),
    );
  }

  Widget _buildCorner(Alignment alignment) {
    return Positioned(
      top: alignment.y < 0 ? 4 : null,
      bottom: alignment.y > 0 ? 4 : null,
      left: alignment.x < 0 ? 4 : null,
      right: alignment.x > 0 ? 4 : null,
      child: Container(
        width: 3,
        height: 3,
        decoration: BoxDecoration(color: AppTheme.neonCyan, borderRadius: BorderRadius.circular(1)),
      ),
    );
  }
}

class _MiniMapGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.neonCyan.withValues(alpha: 0.05)
      ..strokeWidth = 0.5;

    const step = 15.0;
    for (double i = 0; i < size.width; i += step) {
      canvas.drawLine(Offset(i, 0), Offset(i, size.height), paint);
    }
    for (double i = 0; i < size.height; i += step) {
      canvas.drawLine(Offset(0, i), Offset(size.width, i), paint);
    }
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}
