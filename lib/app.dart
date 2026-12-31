import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'config/app_theme.dart';
import 'services/bluetooth_service.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/splash_screen.dart';

/// App 根组件。
///
/// 职责：
///   1. 注入全局状态（[BluetoothService] via Provider）
///   2. 配置 [MaterialApp]（标题 / 深色主题 / 路由）
///   3. 设置系统 UI 样式（透明状态栏、深色导航栏）
class JokitControllerApp extends StatelessWidget {
  const JokitControllerApp({super.key});

  @override
  Widget build(BuildContext context) {
    // 系统 UI 覆盖层 — 与主题背景融合
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: AppTheme.surface,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarDividerColor: AppTheme.divider,
      ),
    );

    return ChangeNotifierProvider(
      create: (_) => BluetoothService(),
      child: MaterialApp(
        // ── 基础配置 ───────────────────────────────────────
        title: 'JOKIT Controller',
        debugShowCheckedModeBanner: false,

        // ── 主题 ───────────────────────────────────────────
        theme: AppTheme.darkTheme,          // 始终深色
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,

        // ── 初始页面 ────────────────────────────────────────
        // 将视频启动页设为默认页面，播放完毕后跳转到 HomeScreen
        home: const VideoSplashScreen(
          videoAssetPath: 'assets/videos/Start.mp4',
          nextScreen: HomeScreen(),
        ),

        // ── 全局 Builder：确保 MediaQuery / Scaffold 正常继承
        builder: (context, child) {
          // 禁止系统字体缩放影响布局
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.noScaling,
            ),
            child: child!,
          );
        },
      ),
    );
  }
}
