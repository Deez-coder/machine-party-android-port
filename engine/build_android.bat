@echo off
rem Machine Party Android Port - original code, GPL-3.0-or-later. Adapted from Buckdroid Roulette's
rem engine\build_android46.bat.
rem Builds the Godot 4.6.3 Android export template (arm64) from engine\godot46 (4.6.3-stable plus engine\patches).
rem disable_path_overrides=no lets the engine load converted game data with --main-pack from the app's folder (the
rem official 4.6 templates are built without it and refuse to start).
rem Needs JDK 17 and the Android SDK packages "platforms;android-36", "build-tools;36.1.0", "ndk;29.0.14206865".
rem They are taken from ANDROID_TOOLS (default: the Buckshot port's workspace next to this one) - set it to another
rem folder holding jdk17\ and android\sdk\ if needed. SCons 4.10+ from .cache\scons (see build_windows.bat).
rem The template carries the app's own package (io.github.deezcoder.partyport) and the launcher (patch 0016);
rem tools/package_apk.py makes the app from it. Build native\build_android.bat first (libpartyconvert.so).
rem The app's version (shown in the launcher): change both for every release (the code must always go up).
rem Without Swappy frame pacing for now (it needs a separate download; frame pacing is off in our settings anyway).
rem Usage: build_android.bat [release]   (default: debug template). Jobs default to 6 (8 GB of RAM).
if not defined ANDROID_TOOLS set "ANDROID_TOOLS=%~dp0..\..\buckdroid roulette\.cache"
for /d %%J in ("%ANDROID_TOOLS%\jdk17\jdk-17*") do set "JAVA_HOME=%%~fJ"
set "ANDROID_HOME=%ANDROID_TOOLS%\android\sdk"
set "ANDROID_SDK_ROOT=%ANDROID_TOOLS%\android\sdk"
rem Gradle looks for a scons executable on the PATH.
set "PATH=%JAVA_HOME%\bin;%~dp0..\.cache\scons\bin;%PATH%"
set "PYTHONPATH=%~dp0..\.cache\scons"
cd /d "%~dp0godot46"
set "TARGET=template_debug"
if /i "%1"=="release" set "TARGET=template_release"
python -m SCons platform=android target=%TARGET% arch=arm64 disable_path_overrides=no swappy=no -j6 || exit /b 1
cd platform\android\java
call .\gradlew.bat generateGodotTemplates -Pexport_package_name=io.github.deezcoder.partyport -Pexport_version_name=0.1.0-test6 -Pexport_version_code=1 || exit /b 1
