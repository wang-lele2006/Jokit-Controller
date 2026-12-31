class TelemetryData {
  final double speed; // 转速 RPM
  final double dutyCycle; // 占空比 %
  final String direction; // 方向 (F/B/S)

  TelemetryData({
    this.speed = 0.0,
    this.dutyCycle = 0.0,
    this.direction = 'S',
  });

  /// 从字符串解析数据。假设格式为: "S:120.5,P:50,D:F"
  /// S: Speed, P: PWM/Duty, D: Direction
  factory TelemetryData.fromString(String raw) {
    double s = 0.0;
    double p = 0.0;
    String d = 'S';

    try {
      final parts = raw.split(',');
      for (var part in parts) {
        final kv = part.split(':');
        if (kv.length == 2) {
          final key = kv[0].trim().toUpperCase();
          final val = kv[1].trim();
          if (key == 'S') s = double.tryParse(val) ?? 0.0;
          if (key == 'P') p = double.tryParse(val) ?? 0.0;
          if (key == 'D') d = val;
        }
      }
    } catch (e) {
      // 解析失败则返回默认值
    }
    return TelemetryData(speed: s, dutyCycle: p, direction: d);
  }
}
