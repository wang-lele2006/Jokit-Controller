import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

class VideoSplashScreen extends StatefulWidget {
  /// 视频资产路径，例如 'assets/videos/splash.mp4'
  final String videoAssetPath;
  /// 视频播放完毕后要跳转的页面
  final Widget nextScreen;

  const VideoSplashScreen({
    super.key,
    required this.videoAssetPath,
    required this.nextScreen,
  });

  @override
  State<VideoSplashScreen> createState() => _VideoSplashScreenState();
}

class _VideoSplashScreenState extends State<VideoSplashScreen> {
  late VideoPlayerController _controller;
  bool _isVideoInitialized = false;

  @override
  void initState() {
    super.initState();
    // 初始化视频控制器
    _controller = VideoPlayerController.asset(widget.videoAssetPath)
      ..initialize().then((_) {
        setState(() {
          _isVideoInitialized = true;
        });
        // 初始化完成后自动播放
        _controller.play();
      });

    // 监听播放状态，播放结束时跳转
    _controller.addListener(_videoListener);
  }

  void _videoListener() {
    if (_controller.value.position >= _controller.value.duration && 
        _controller.value.duration > Duration.zero) {
      _navigateToNextScreen();
    }
  }

  void _navigateToNextScreen() {
    // 移除监听器，防止多次触发跳转
    _controller.removeListener(_videoListener);
    
    // 跳转到下一个页面，并替换当前路由，这样用户按返回键就不会再回到启动页
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => widget.nextScreen,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          // 淡入淡出动画过渡
          return FadeTransition(
            opacity: animation,
            child: child,
          );
        },
        transitionDuration: const Duration(milliseconds: 800),
      ),
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_videoListener);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: _isVideoInitialized
          ? Padding(
              padding: const EdgeInsets.all(40), // 缩小一点，留出边框感
              child: SizedBox.expand(
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                    width: _controller.value.size.width,
                    height: _controller.value.size.height,
                    child: VideoPlayer(_controller),
                  ),
                ),
              ),
            )
          : const SizedBox(),
    );
  }
}