import 'package:flutter/material.dart';

/// 全局设计令牌 — 深色科技风
class AppTheme {
  AppTheme._();

  // ── 品牌色 ────────────────────────────────────────────────
  /// 主色：电光蓝
  static const Color primary      = Color(0xFF00E5FF);
  /// 辅色：橙金
  static const Color secondary    = Color(0xFFFF6D00);

  // ── 背景 / 表面 ───────────────────────────────────────────
  /// Scaffold 背景
  static const Color background   = Color(0xFF0D1117);
  /// 顶层容器 / BottomNav
  static const Color surface      = Color(0xFF161B22);
  /// Card / 列表项
  static const Color surfaceCard  = Color(0xFF161B22);
  /// 分割线 / 描边
  static const Color divider      = Color(0xFF21262D);

  // ── 扩展霓虹色（按钮高亮 / 状态） ────────────────────────
  static const Color neonCyan     = Color(0xFF00E5FF);   // = primary
  static const Color neonBlue     = Color(0xFF2979FF);
  static const Color neonPurple   = Color(0xFF7C4DFF);
  static const Color dangerRed    = Color(0xFFFF1744);
  static const Color warningAmber = Color(0xFFFFAB00);

  // ── 文字 ─────────────────────────────────────────────────
  static const Color textPrimary   = Color(0xFFE6EDF3);
  static const Color textSecondary = Color(0xFF8B949E);

  // ─────────────────────────────────────────────────────────
  // Dark ThemeData
  // ─────────────────────────────────────────────────────────
  static ThemeData get darkTheme {
    const colorScheme = ColorScheme.dark(
      primary:       primary,
      onPrimary:     background,
      secondary:     secondary,
      onSecondary:   Colors.white,
      tertiary:      neonPurple,
      error:         dangerRed,
      surface:       surface,
      onSurface:     textPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,

      // ── 背景 ──────────────────────────────────────────────
      scaffoldBackgroundColor: background,

      // ── AppBar ────────────────────────────────────────────
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: 2.0,
        ),
        iconTheme: IconThemeData(color: primary),
      ),

      // ── BottomNavigationBar ───────────────────────────────
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: surface,
        selectedItemColor: primary,
        unselectedItemColor: textSecondary,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        showUnselectedLabels: true,
      ),

      // ── Card ──────────────────────────────────────────────
      cardTheme: CardThemeData(
        color: surfaceCard,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: divider, width: 1),
        ),
      ),

      // ── ElevatedButton ────────────────────────────────────
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: background,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            fontSize: 14,
          ),
        ),
      ),

      // ── OutlinedButton ────────────────────────────────────
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: const BorderSide(color: primary, width: 1.4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
          ),
        ),
      ),

      // ── TextButton ────────────────────────────────────────
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
      ),

      // ── Slider ────────────────────────────────────────────
      sliderTheme: const SliderThemeData(
        activeTrackColor: primary,
        inactiveTrackColor: divider,
        thumbColor: primary,
        overlayColor: Color(0x2600E5FF),
        trackHeight: 4,
      ),

      // ── Divider ───────────────────────────────────────────
      dividerTheme: const DividerThemeData(
        color: divider,
        thickness: 1,
        space: 1,
      ),

      // ── ListTile ──────────────────────────────────────────
      listTileTheme: const ListTileThemeData(
        tileColor: surfaceCard,
        iconColor: neonBlue,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
        subtitleTextStyle: TextStyle(
          color: textSecondary,
          fontSize: 12,
        ),
      ),

      // ── BottomSheet ───────────────────────────────────────
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),

      // ── ProgressIndicator ─────────────────────────────────
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: primary,
      ),

      // ── Text (系统默认字体) ──────────────────────────────
      textTheme: const TextTheme(
        displayLarge : TextStyle(color: textPrimary, fontWeight: FontWeight.w700),
        titleLarge   : TextStyle(color: textPrimary, fontWeight: FontWeight.w700, letterSpacing: 1.5),
        titleMedium  : TextStyle(color: textPrimary, fontWeight: FontWeight.w600),
        titleSmall   : TextStyle(color: textSecondary, letterSpacing: 1.2),
        bodyLarge    : TextStyle(color: textPrimary),
        bodyMedium   : TextStyle(color: textSecondary),
        bodySmall    : TextStyle(color: textSecondary, fontSize: 12),
        labelLarge   : TextStyle(color: primary, fontWeight: FontWeight.w700, letterSpacing: 1.4),
        labelSmall   : TextStyle(color: textSecondary, fontSize: 10, letterSpacing: 1.0),
      ),
    );
  }
}
