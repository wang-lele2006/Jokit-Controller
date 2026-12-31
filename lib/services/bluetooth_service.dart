import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/device_model.dart';

/// 蓝牙连接状态枚举
enum BtStatus { disconnected, connecting, connected }

/// 蓝牙服务层：已配对设备列表、连接、发送指令、断开连接、状态流。
///
/// 底层使用 [flutter_bluetooth_serial]（经典蓝牙 BR/EDR），
/// 适配 HC-05 / HC-06 / JDY-30 等常见小车蓝牙模块。
///
/// 替换通信方式只需实现相同接口，UI 层无需修改。
class BluetoothService extends ChangeNotifier {
  // ── 内部状态 ──────────────────────────────────────────────
  BtStatus _status = BtStatus.disconnected;
  BtStatus get status => _status;

  bool get isConnected => _status == BtStatus.connected;

  DeviceModel? _connectedDevice;
  DeviceModel? get connectedDevice => _connectedDevice;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  List<DeviceModel> _bondedDevices = [];
  List<DeviceModel> get bondedDevices => List.unmodifiable(_bondedDevices);

  List<DeviceModel> _discoveredDevices = [];
  List<DeviceModel> get discoveredDevices => List.unmodifiable(_discoveredDevices);

  bool _isDiscovering = false;
  bool get isDiscovering => _isDiscovering;

  StreamSubscription<BluetoothDiscoveryResult>? _discoveryStreamSub;

  // ── 连接状态与数据流 ───────────────────────────────────────
  final _connectionController = StreamController<bool>.broadcast();
  final _dataController = StreamController<Uint8List>.broadcast();

  Stream<bool> get connectionStream => _connectionController.stream;
  Stream<Uint8List> get dataStream => _dataController.stream;

  // ── 内部连接对象 ──────────────────────────────────────────
  BluetoothConnection? _connection;
  StreamSubscription<Uint8List>? _inputSub;

  // ─────────────────────────────────────────────────────────
  // 获取设备列表（配对 + 搜索）
  // ─────────────────────────────────────────────────────────
  
  /// 开始搜索周围的蓝牙设备
  Future<void> startDiscovery() async {
    if (_isDiscovering) return;
    
    final permErr = await _ensurePermissions();
    if (permErr != null) {
      _setError(permErr);
      return;
    }

    _discoveredDevices.clear();
    _isDiscovering = true;
    notifyListeners();

    _discoveryStreamSub = FlutterBluetoothSerial.instance.startDiscovery().listen(
      (r) {
        final device = DeviceModel.fromBluetoothDevice(r.device);
        final index = _discoveredDevices.indexWhere((d) => d.address == device.address);
        if (index >= 0) {
          _discoveredDevices[index] = device;
        } else {
          _discoveredDevices.add(device);
        }
        notifyListeners();
      },
      onDone: () {
        _isDiscovering = false;
        notifyListeners();
      },
      onError: (e) {
        _isDiscovering = false;
        _setError('搜索出错：$e');
        notifyListeners();
      }
    );
  }

  Future<void> stopDiscovery() async {
    await _discoveryStreamSub?.cancel();
    _isDiscovering = false;
    notifyListeners();
  }

  /// 返回系统已配对的蓝牙设备列表
  Future<List<DeviceModel>> getBondedDevices() async {
    final permErr = await _ensurePermissions();
    if (permErr != null) {
      _setError(permErr);
      return [];
    }

    try {
      final raw = await FlutterBluetoothSerial.instance.getBondedDevices();
      _bondedDevices = raw.map(DeviceModel.fromBluetoothDevice).toList();
      notifyListeners();
      return _bondedDevices;
    } catch (e) {
      _setError('获取配对设备失败：$e');
      return [];
    }
  }

  // ─────────────────────────────────────────────────────────
  // 连接指定设备
  // ─────────────────────────────────────────────────────────
  /// 连接指定 MAC 地址的蓝牙设备。
  ///
  /// 返回 `null` 表示成功；返回非空字符串为具体错误信息。
  Future<String?> connect(String address) async {
    if (_status == BtStatus.connecting) return '正在连接中，请稍候…';
    if (_status == BtStatus.connected) await disconnect();

    final permErr = await _ensurePermissions();
    if (permErr != null) {
      _setError(permErr);
      return permErr;
    }

    _clearError();
    _setStatus(BtStatus.connecting);

    try {
      _connection = await BluetoothConnection.toAddress(address)
          .timeout(
        const Duration(seconds: 12),
        onTimeout: () => throw TimeoutException('连接超时（12s）'),
      );

      // 找到对应的 DeviceModel（用于显示名称）
      _connectedDevice = _bondedDevices.firstWhere(
        (d) => d.address == address,
        orElse: () => DeviceModel(
          name: address,
          address: address,
          type: BluetoothDeviceType.unknown,
          isBonded: true,
        ),
      );

      _setStatus(BtStatus.connected);
      _connectionController.add(true);

      // 监听对端断开 / 错误
      _inputSub = _connection!.input!.listen(
        _onDataReceived,
        onDone: () {
          debugPrint('[BT] 对端关闭连接');
          _handleRemoteDisconnect();
        },
        onError: (Object e) {
          debugPrint('[BT] 输入流错误：$e');
          _setError('连接中断：${_friendlyError(e.toString())}');
          _handleRemoteDisconnect();
        },
        cancelOnError: true,
      );

      return null; // null = 成功
    } on TimeoutException {
      await _cleanUp();
      _setStatus(BtStatus.disconnected); // 显式重置状态
      const msg = '连接超时，请确认设备已开机且在蓝牙范围内。';
      _setError(msg);
      return msg;
    } catch (e) {
      debugPrint('[BT] 连接过程中发生异常: $e');
      await _cleanUp();
      _setStatus(BtStatus.disconnected); // 显式重置状态
      final msg = _friendlyError(e.toString());
      _setError(msg);
      return msg;
    }
  }

  // ─────────────────────────────────────────────────────────
  // 发送指令
  // ─────────────────────────────────────────────────────────
  /// 发送 UTF-8 编码的指令字符串。
  ///
  /// 返回 `true` 表示写入成功，`false` 表示未连接或写入失败。
  Future<bool> sendCommand(String command) async {
    return sendRawData(Uint8List.fromList(utf8.encode(command)));
  }

  /// 发送原始二进制数据。
  Future<bool> sendRawData(Uint8List data) async {
    if (_connection == null || !isConnected) {
      debugPrint('[BT] sendRawData：未连接');
      return false;
    }
    try {
      _connection!.output.add(data);
      await _connection!.output.allSent;
      return true;
    } catch (e) {
      debugPrint('[BT] sendRawData 失败：$e');
      return false;
    }
  }

  // ─────────────────────────────────────────────────────────
  // 断开连接
  // ─────────────────────────────────────────────────────────
  Future<void> disconnect() async {
    await _cleanUp();
    _connectionController.add(false);
    _setStatus(BtStatus.disconnected);
  }

  // ─────────────────────────────────────────────────────────
  // 打开系统蓝牙设置页面（供 UI 跳转使用）
  // ─────────────────────────────────────────────────────────
  Future<void> openBluetoothSettings() =>
      FlutterBluetoothSerial.instance.openSettings();

  // ─────────────────────────────────────────────────────────
  // 内部工具方法
  // ─────────────────────────────────────────────────────────

  /// 接收到设备数据时回调（当前仅打印，可扩展为 Stream 暴露给 UI）
  void _onDataReceived(Uint8List data) {
    debugPrint('[BT] 收到数据：${String.fromCharCodes(data)}');
    _dataController.add(data);
  }

  void _handleRemoteDisconnect() {
    _cleanUp();
    _connectionController.add(false);
    _setStatus(BtStatus.disconnected);
  }

  Future<void> _cleanUp() async {
    try {
      await _inputSub?.cancel();
    } catch (e) {
      debugPrint('[BT] 取消输入流订阅失败: $e');
    }
    _inputSub = null;

    try {
      // 某些情况下 close() 可能会因为底层 Native 阻塞而卡住
      // 增加一个较短的超时，避免整个应用业务层逻辑挂起
      if (_connection != null && _connection!.isConnected) {
        await _connection!.close().timeout(
          const Duration(milliseconds: 1000),
          onTimeout: () => debugPrint('[BT] 连接关闭超时，强制跳过'),
        );
      }
    } catch (e) {
      debugPrint('[BT] 关闭连接失败: $e');
    }
    _connection = null;
    _connectedDevice = null;
  }

  // ── 权限检查 ──────────────────────────────────────────────
  /// 检查蓝牙开关与运行时权限。
  /// 返回 `null` 表示一切正常，否则返回用户友好的错误描述。
  Future<String?> _ensurePermissions() async {
    if (!Platform.isAndroid) return '仅支持 Android 设备';

    // 1. 检查蓝牙硬件开关
    final state = await FlutterBluetoothSerial.instance.state;
    if (state != BluetoothState.STATE_ON) {
      bool? enabled = await FlutterBluetoothSerial.instance.requestEnable();
      if (enabled != true) return '请先开启蓝牙以进行搜索。';
    }

    // 2. 检查位置服务 (GPS) - 搜索经典蓝牙设备在很多 Android 机型上必须开启 GPS
    // 我们通过 permission_handler 检查
    if (!await Permission.location.serviceStatus.isEnabled) {
      return '搜索蓝牙设备需要开启系统“位置服务(GPS)”，请在顶部状态栏开启后重试。';
    }

    // 3. 申请权限集
    Map<Permission, PermissionStatus> statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.location,
    ].request();

    // 只要有一个核心权限被永久拒绝，就引导去设置
    if (statuses.values.any((s) => s.isPermanentlyDenied)) {
      await openAppSettings();
      return '蓝牙或位置权限被永久拒绝，请在系统设置中手动开启。';
    }

    // 检查基本权限是否已授予
    if (statuses[Permission.bluetoothScan]?.isGranted != true ||
        statuses[Permission.location]?.isGranted != true) {
      return '需要蓝牙扫描和位置权限才能搜索到 HC-05，请授予权限。';
    }

    return null; // 权限正常
  }

  // ── 错误信息友好化 ────────────────────────────────────────
  String _friendlyError(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('socket') || lower.contains('econnrefused')) {
      return '无法建立连接：设备可能已被占用或拒绝连接。';
    }
    if (lower.contains('timeout')) {
      return '连接超时：请确认设备已开机且在蓝牙范围内。';
    }
    if (lower.contains('permission')) {
      return '权限不足：请在设置中授予蓝牙权限。';
    }
    if (lower.contains('bonded') || lower.contains('paired')) {
      return '设备未配对：请先在系统蓝牙中完成配对。';
    }
    return '连接失败：$raw';
  }

  void _setStatus(BtStatus s) {
    _status = s;
    notifyListeners();
  }

  void _setError(String msg) {
    _errorMessage = msg;
    notifyListeners();
  }

  void _clearError() {
    _errorMessage = null;
  }

  @override
  void dispose() {
    _inputSub?.cancel();
    _connection?.close();
    _connectionController.close();
    _dataController.close();
    super.dispose();
  }
}
