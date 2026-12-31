import 'dart:ui';
import 'package:flutter/material.dart';
import '../../config/app_theme.dart';

class VirtualJoystick extends StatefulWidget {
  /// 当摇杆位置通过手动拖拽改变时回调，返回 x, y 坐标，范围均为 [-10.0, 10.0]
  final Function(double x, double y) onChanged;
  final double radius;
  final double stickRadius;

  /// 外部定值锁定的归一化坐标 (范围 [-1.0, 1.0]，例如 Offset(0, 0.5) 代表自动上移至 +50% 行程)
  final Offset? lockedNormalizedPos;

  /// 当用户在定值锁定状态下用手指触碰摇杆时触发，供父组件即时解除定值锁定
  final VoidCallback? onManualTouchStart;

  const VirtualJoystick({
    super.key,
    required this.onChanged,
    this.radius = 100,
    double? stickRadius,
    this.lockedNormalizedPos,
    this.onManualTouchStart,
  }) : stickRadius = stickRadius ?? (radius * 0.35);

  @override
  State<VirtualJoystick> createState() => _VirtualJoystickState();
}

class _VirtualJoystickState extends State<VirtualJoystick> {
  Offset _stickPosition = Offset.zero;
  double _intensity = 0.0;
  bool _isManualDragging = false;

  void _updatePosition(Offset localPos) {
    final center = Offset(widget.radius, widget.radius);
    final delta = localPos - center;
    final distance = delta.distance;

    // 限制摇杆头在底座范围内
    final maxDistance = widget.radius - widget.stickRadius / 2;
    Offset clampedDelta = delta;
    if (distance > maxDistance) {
      clampedDelta = delta * (maxDistance / distance);
    }

    setState(() {
      _stickPosition = clampedDelta;
      _intensity = (clampedDelta.distance / maxDistance).clamp(0.0, 1.0);
    });

    // 将偏移量映射到 [-10, 10] 的线性区间 (上推 y > 0)
    final x = (clampedDelta.dx / maxDistance) * 10;
    final y = (-clampedDelta.dy / maxDistance) * 10;

    widget.onChanged(x, y);
  }

  void _onDragStart(DragStartDetails details) {
    _isManualDragging = true;
    widget.onManualTouchStart?.call();
    _updatePosition(details.localPosition);
  }

  void _onDragEnd([DragEndDetails? details]) {
    setState(() {
      _isManualDragging = false;
      _stickPosition = Offset.zero;
      _intensity = 0.0;
    });
    widget.onChanged(0, 0); // 回归中心
  }

  @override
  Widget build(BuildContext context) {
    final maxDistance = widget.radius - widget.stickRadius / 2;
    final bool isLocked = !_isManualDragging && widget.lockedNormalizedPos != null;

    final Offset effectivePos;
    final double effectiveIntensity;

    if (isLocked) {
      final nx = widget.lockedNormalizedPos!.dx.clamp(-1.0, 1.0);
      final ny = widget.lockedNormalizedPos!.dy.clamp(-1.0, 1.0);
      effectivePos = Offset(nx * maxDistance, -ny * maxDistance);
      effectiveIntensity = Offset(nx, ny).distance.clamp(0.0, 1.0);
    } else {
      effectivePos = _stickPosition;
      effectiveIntensity = _intensity;
    }

    final Color activeAccent = isLocked ? Colors.orangeAccent : AppTheme.neonCyan;

    return GestureDetector(
      onPanStart: _onDragStart,
      onPanUpdate: (d) => _updatePosition(d.localPosition),
      onPanEnd: _onDragEnd,
      onPanCancel: () => _onDragEnd(null),
      child: SizedBox(
        width: widget.radius * 2,
        height: widget.radius * 2,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // 1. 底座
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: activeAccent.withValues(alpha: 0.1 + (effectiveIntensity * 0.22)),
                    blurRadius: 30 + (effectiveIntensity * 20),
                    spreadRadius: 2 + (effectiveIntensity * 8),
                  ),
                ],
              ),
              child: ClipOval(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.surfaceCard.withValues(alpha: 0.2),
                      border: Border.all(
                        color: activeAccent.withValues(alpha: 0.35 + (effectiveIntensity * 0.45)),
                        width: 1.5 + (effectiveIntensity * 1.5),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // 2. 装饰性十字线与上下顺逆时针标识
            Opacity(
              opacity: 0.5 + (effectiveIntensity * 0.5),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: widget.radius * 1.6,
                    height: 1,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Colors.transparent, activeAccent.withValues(alpha: 0.3), Colors.transparent],
                      ),
                    ),
                  ),
                  Container(
                    width: 1,
                    height: widget.radius * 1.6,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, activeAccent.withValues(alpha: 0.35), Colors.transparent],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 3. 摇杆头 (手动拖拽 0 延迟跟手；定值输入时 280ms 平滑自动滑移到位并橙光锁定)
            TweenAnimationBuilder<Offset>(
              tween: Tween<Offset>(begin: effectivePos, end: effectivePos),
              duration: _isManualDragging ? Duration.zero : const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              builder: (context, animOffset, child) {
                return Transform.translate(
                  offset: animOffset,
                  child: child,
                );
              },
              child: AnimatedScale(
                scale: 1.0 + (effectiveIntensity * 0.05),
                duration: const Duration(milliseconds: 100),
                child: Container(
                  width: widget.stickRadius * 2,
                  height: widget.stickRadius * 2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        Color.lerp(activeAccent, Colors.white, 0.25)!,
                        activeAccent,
                        isLocked ? const Color(0xFF663300) : const Color(0xFF005566),
                      ],
                      stops: const [0.0, 0.3, 1.0],
                      center: const Alignment(-0.3, -0.3),
                      radius: 0.8,
                    ),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: activeAccent.withValues(alpha: 0.5 + (effectiveIntensity * 0.3)),
                        blurRadius: 15 + (effectiveIntensity * 10),
                        spreadRadius: 2 + (effectiveIntensity * 2),
                      ),
                    ],
                  ),
                  child: Center(
                    child: isLocked
                        ? const Icon(Icons.lock_rounded, color: Colors.black87, size: 18)
                        : Container(
                            width: widget.stickRadius * 0.8,
                            height: widget.stickRadius * 0.8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white.withValues(alpha: 0.1), width: 1),
                              gradient: LinearGradient(
                                colors: [
                                  Colors.white.withValues(alpha: 0.2),
                                  Colors.transparent,
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
