@echo off
REM ============================================================
REM  Editor app - one-click build on Windows (sal's laptop)
REM  Step 1 builds the Windows app. Step 2 tries the Android APK
REM  (needs Android Studio / Android SDK installed for the APK).
REM  Flutter must be installed and on PATH before running this.
REM ============================================================

REM Go to the folder this file lives in (the editor project root)
cd /d "%~dp0"

REM Check Flutter is available; if not, tell the user plainly
where flutter >nul 2>nul
if errorlevel 1 (
  echo Flutter is not installed or not on PATH.
  echo Install Flutter from https://docs.flutter.dev/get-started/install/windows
  echo Then run this file again.
  pause
  exit /b 1
)

REM Get the project packages first
call flutter pub get

REM ---- Step 1: Windows app (release) ----
echo.
echo Building Windows app...
call flutter build windows --release
if errorlevel 1 (
  echo Windows build FAILED - the error above is the real reason.
  pause
  exit /b 1
)
echo Windows app ready in: build\windows\x64\runner\Release\

REM ---- Step 2: Android APK (release) ----
echo.
echo Building Android APK...
call flutter build apk --release
if errorlevel 1 (
  echo APK build did not finish - most likely the Android SDK is not installed.
  echo The Windows app above is still ready. Install Android Studio once, then run this file again for the APK.
  pause
  exit /b 0
)
echo APK ready: build\app\outputs\flutter-apk\app-release.apk
pause
