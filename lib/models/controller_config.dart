import 'dart:convert';
import 'package:flutter/material.dart';

enum ProtocolType { binary, string }
enum MoveMode { rectangular, polar, vector }

class ControllerConfig {
  Offset leftPos;
  double leftSize;
  Offset rightPos;
  double rightSize;
  
  int cmd;         // 摇杆移动指令 (BT_CMD_MOVE)
  int eStopCmd;    // 急停指令 (BT_CMD_E_STOP)
  int stopCmd;     // 停止指令 (BT_CMD_STOP)
  double scale;
  int header;
  int interval;
  int baudRate;

  // 灵敏度相关
  double deadzone; // 0.0 ~ 1.0 (推荐 0.05)
  double expo;     // 0.0 ~ 1.0 (0 为线性, 1 为强曲线)
  bool vibrationEnabled; // 震动开关

  // 新增：传输协议类型与自定义格式
  ProtocolType protocolType;
  String customFormat;

  // 新增：移动模式
  MoveMode moveMode;
  
  ControllerConfig({
    this.leftPos = const Offset(60, 180),
    this.leftSize = 100,
    this.rightPos = const Offset(500, 180),
    this.rightSize = 100,
    this.cmd = 0x01,
    this.eStopCmd = 0x05,
    this.stopCmd = 0x04,
    this.scale = 100.0,
    this.header = 0xAA,
    this.interval = 50,
    this.baudRate = 115200,
    this.deadzone = 0.05,
    this.expo = 0.5,
    this.vibrationEnabled = true,
    this.protocolType = ProtocolType.binary,
    this.customFormat = "X:{LX}, Y:{LY}, Z:{RX}\\n",
    this.moveMode = MoveMode.rectangular,
  });

  Map<String, dynamic> toJson() => {
    'lx': leftPos.dx, 'ly': leftPos.dy, 'ls': leftSize,
    'rx': rightPos.dx, 'ry': rightPos.dy, 'rs': rightSize,
    'cmd': cmd, 'esCmd': eStopCmd, 'sCmd': stopCmd,
    'scale': scale,
    'header': header, 'interval': interval, 'baudRate': baudRate,
    'dz': deadzone, 'expo': expo, 'vib': vibrationEnabled,
    'pType': protocolType.name,
    'cFormat': customFormat,
    'mMode': moveMode.name,
  };

  factory ControllerConfig.fromJson(Map<String, dynamic> json) => ControllerConfig(
    leftPos: Offset((json['lx'] ?? 80).toDouble(), (json['ly'] ?? 100).toDouble()),
    leftSize: (json['ls'] ?? 100).toDouble(),
    rightPos: Offset((json['rx'] ?? 450).toDouble(), (json['ry'] ?? 100).toDouble()),
    rightSize: (json['rs'] ?? 100).toDouble(),
    cmd: json['cmd'] ?? 0x01,
    eStopCmd: json['esCmd'] ?? 0x05,
    stopCmd: json['sCmd'] ?? 0x04,
    scale: (json['scale'] ?? 100.0).toDouble(),
    header: json['header'] ?? 0xAA,
    interval: json['interval'] ?? 50,
    baudRate: json['baudRate'] ?? 115200,
    deadzone: (json['dz'] ?? 0.05).toDouble(),
    expo: (json['expo'] ?? 0.5).toDouble(),
    vibrationEnabled: json['vib'] ?? true,
    protocolType: ProtocolType.values.byName(json['pType'] ?? 'binary'),
    customFormat: json['cFormat'] ?? "X:{LX}, Y:{LY}, Z:{RX}\\n",
    moveMode: MoveMode.values.byName(json['mMode'] ?? 'rectangular'),
  );

  String serialize() => jsonEncode(toJson());
  
  factory ControllerConfig.deserialize(String data) => 
      ControllerConfig.fromJson(jsonDecode(data));
}
