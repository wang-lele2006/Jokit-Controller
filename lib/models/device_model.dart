import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';

/// 对经典蓝牙已配对设备的轻量封装。
class DeviceModel {
  const DeviceModel({
    required this.name,
    required this.address,
    required this.type,
    required this.isBonded,
  });

  final String name;
  final String address;        // MAC, e.g. "00:22:09:01:11:AC"
  final BluetoothDeviceType type;
  final bool isBonded;

  /// 对齐 controller_screen 中已有的 `.id` 调用
  String get id => address;

  factory DeviceModel.fromBluetoothDevice(BluetoothDevice d) => DeviceModel(
        name: (d.name?.isNotEmpty == true) ? d.name! : 'Unknown Device',
        address: d.address,
        type: d.type,
        isBonded: d.isBonded,
      );

  @override
  bool operator ==(Object other) =>
      other is DeviceModel && other.address == address;

  @override
  int get hashCode => address.hashCode;

  @override
  String toString() => 'DeviceModel(name: $name, address: $address)';
}
