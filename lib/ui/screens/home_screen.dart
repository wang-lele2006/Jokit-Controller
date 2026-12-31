import 'package:flutter/material.dart';
import '../../config/app_theme.dart';
import 'controller_screen.dart';
import 'settings_screen.dart';
import 'serial_monitor_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppTheme.background,
              Color(0xFF0A0E1A), // 稍微深一点的蓝黑色
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // 顶部装饰性标题
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 30),
                child: Column(
                  children: [
                    Text(
                      'JOKIT CONTROL SYSTEM',
                      style: TextStyle(
                        color: AppTheme.neonCyan,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 6,
                        shadows: [
                          Shadow(
                            color: AppTheme.neonCyan.withValues(alpha: 0.5),
                            blurRadius: 15,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 2,
                      width: 200,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            AppTheme.neonCyan,
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              
              // 菜单卡片区域
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 50),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _MenuCard(
                          title: 'CONTROLLER',
                          subtitle: 'ENTER REMOTE CONTROL UNIT',
                          icon: Icons.sports_esports_rounded,
                          color: AppTheme.neonCyan,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const ControllerScreen()),
                          ),
                        ),
                        const SizedBox(width: 30),
                        _MenuCard(
                          title: 'SERIAL',
                          subtitle: 'RAW DATA MONITORING',
                          icon: Icons.terminal_rounded,
                          color: AppTheme.neonPurple,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const SerialMonitorScreen()),
                          ),
                        ),
                        const SizedBox(width: 30),
                        _MenuCard(
                          title: 'SETTINGS',
                          subtitle: 'SYSTEM CONFIGURATION',
                          icon: Icons.settings_suggest_rounded,
                          color: Colors.orangeAccent,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const SettingsScreen()),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              
              // 底部状态条
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'STATUS: SYSTEM READY',
                      style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 10,
                        letterSpacing: 2,
                      ),
                    ),
                    Text(
                      'OS: JOKIT_DART_CORE_V1',
                      style: TextStyle(
                        color: AppTheme.neonCyan.withValues(alpha: 0.5),
                        fontSize: 10,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _MenuCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  State<_MenuCard> createState() => _MenuCardState();
}

class _MenuCardState extends State<_MenuCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isHovered = true),
      onTapUp: (_) => setState(() => _isHovered = false),
      onTapCancel: () => setState(() => _isHovered = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _isHovered ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 150),
        child: Container(
          width: 320,
          height: 200,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            color: AppTheme.surfaceCard.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(
              color: _isHovered ? widget.color : widget.color.withValues(alpha: 0.3),
              width: 2,
            ),
            boxShadow: [
              BoxShadow(
                color: widget.color.withValues(alpha: _isHovered ? 0.2 : 0.05),
                blurRadius: 20,
                spreadRadius: 2,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: widget.color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(widget.icon, color: widget.color, size: 40),
              ),
              const Spacer(),
              Text(
                widget.title,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 3,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                widget.subtitle,
                style: TextStyle(
                  color: AppTheme.textSecondary.withValues(alpha: 0.7),
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
