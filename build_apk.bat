@echo off
chcp 65001 >nul
setlocal enabledelayedexpansion

echo ============================================================================
echo   Jokit Controller (RM6623 11rad/s 双模定速版) Android APK 一键打包脚本
echo ============================================================================
echo.

cd /d "%~dp0"

:: 1. 自动查找本机 Flutter 命令 (优先 PATH，其次常见盘符路径)
set "FLUTTER_CMD="
where flutter >nul 2>nul
if %ERRORLEVEL% EQU 0 (
    set "FLUTTER_CMD=flutter"
) else if exist "E:\Fluttter\flutter\bin\flutter.bat" (
    set "FLUTTER_CMD=E:\Fluttter\flutter\bin\flutter.bat"
) else if exist "D:\flutter\bin\flutter.bat" (
    set "FLUTTER_CMD=D:\flutter\bin\flutter.bat"
) else if exist "C:\src\flutter\bin\flutter.bat" (
    set "FLUTTER_CMD=C:\src\flutter\bin\flutter.bat"
)

if "%FLUTTER_CMD%"=="" (
    echo [错误] 当前电脑未检测到 Flutter SDK 环境！
    echo   方式 A: 请将整个 jokit_controller 文件夹拷到装有 Flutter/Android SDK 的电脑上双击本脚本。
    echo   方式 B: 将本项目推送到 GitHub，仓库内已配置好 .github\workflows\build_apk.yml 云端免环境自动打包！
    echo.
    pause
    exit /b 1
)

echo [1/4] 检测到 Flutter 工具链: %FLUTTER_CMD%
echo [2/4] 清理旧电脑残留的跨机路径缓存...
if exist "android\local.properties" del /f /q "android\local.properties"
call "%FLUTTER_CMD%" clean

echo [3/4] 拉取依赖并生成当前机器适配配置...
call "%FLUTTER_CMD%" pub get
if %ERRORLEVEL% NEQ 0 (
    echo [错误] flutter pub get 失败，请检查网络或 Flutter 环境。
    pause
    exit /b 1
)

echo [4/4] 正在编译 Android Release APK (已配置免密钥直接安装签名)...
call "%FLUTTER_CMD%" build apk --release
if %ERRORLEVEL% NEQ 0 (
    echo [错误] APK 编译失败，请检查上方输出的 Android SDK / JDK 日志。
    pause
    exit /b 1
)

if exist "build\app\outputs\flutter-apk\app-release.apk" (
    copy /y "build\app\outputs\flutter-apk\app-release.apk" "Jokit_Controller_11rads.apk" >nul
    echo.
    echo ============================================================================
    echo   [打包成功] 新安装包已生成至项目根目录:
    echo   %~dp0Jokit_Controller_11rads.apk
    echo   请将该 APK 发送至安卓手机覆盖安装即可体验“定值输入+左摇杆自动移位”功能！
    echo ============================================================================
)

pause
