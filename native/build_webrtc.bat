@echo off
rem Party Port - original code, GPL-3.0-or-later. Adapted from the Buckshot Roulette port's native/build_webrtc.bat.
rem Builds the WebRTC GDExtension (godotengine/webrtc-native 1.2.2-stable, MIT; libdatachannel, mbedtls 3.6) for Android
rem arm64 into android\jniLibs\arm64-v8a\ (not in git):
rem   native\build_webrtc.bat           -> libwebrtc_native.android.template_debug.arm64.so
rem   native\build_webrtc.bat release   -> libwebrtc_native.android.template_release.arm64.so
rem Source in .work\webrtc-native (not in git):
rem   git clone --depth 1 --branch 1.2.2-stable --recurse-submodules https://github.com/godotengine/webrtc-native.git .work\webrtc-native
rem Our patch (native\patches\mbedtls-android-urandom.patch) is applied to it first: on Android mbedtls reads its
rem randomness from /dev/random, which waits forever on older kernels when the kernel's entropy estimate is low (a
rem tester's Huawei on Android 10 froze in create_offer, the certificate never finished); /dev/urandom never waits.
rem Needs Visual Studio's CMake and Ninja, SCons for Python, and the Android NDK 29.0.14206865 (default: the Buckshot
rem port's workspace, override with ANDROID_TOOLS).
set "ROOT=%~dp0.."
set "SRC=%ROOT%\.work\webrtc-native"
if "%ANDROID_TOOLS%"=="" set "ANDROID_TOOLS=%USERPROFILE%\Documents\buckdroid roulette\.cache"
if not exist "%SRC%\SConstruct" (echo No source in %SRC%: clone it first, see the top of this file. & exit /b 1)
set "VSCM=C:\Program Files\Microsoft Visual Studio\18\Community\Common7\IDE\CommonExtensions\Microsoft\CMake"
set "PATH=%VSCM%\CMake\bin;%VSCM%\Ninja;%SCONS_DIR%;%PATH%"
rem libdatachannel needs CMake 3.21+; some dependencies still declare very old minimums.
set "CMAKE_POLICY_VERSION_MINIMUM=3.5"
git -C "%SRC%\thirdparty\mbedtls" apply --check "%ROOT%\native\patches\mbedtls-android-urandom.patch" 2>nul && git -C "%SRC%\thirdparty\mbedtls" apply "%ROOT%\native\patches\mbedtls-android-urandom.patch"
git -C "%SRC%\thirdparty\mbedtls" apply --reverse --check "%ROOT%\native\patches\mbedtls-android-urandom.patch" 2>nul || (echo The mbedtls patch does not apply. & exit /b 1)
rem The NDK's llvm-ar step fails when paths contain spaces: build through space-free links in %TEMP%.
set "LNK=%TEMP%\ppwebrtc"
if not exist "%LNK%" mkdir "%LNK%"
if not exist "%LNK%\src" mklink /J "%LNK%\src" "%SRC%" >nul
if not exist "%LNK%\sdk" mklink /J "%LNK%\sdk" "%ANDROID_TOOLS%\android\sdk" >nul
cd /d "%LNK%\src"
set "ANDROID_HOME=%LNK%\sdk"
set "ANDROID_NDK_ROOT=%LNK%\sdk\ndk\29.0.14206865"
set "TARGET=template_debug"
if /i "%1"=="release" set "TARGET=template_release"
python -m SCons platform=android target=%TARGET% arch=arm64 android_api_level=24 ndk_version=29.0.14206865 cmake_generator=Ninja -j12 || exit /b 1
if not exist "%ROOT%\android\jniLibs\arm64-v8a" mkdir "%ROOT%\android\jniLibs\arm64-v8a"
for /r bin %%F in (libwebrtc_native.android.%TARGET%.arm64.so) do copy /y "%%F" "%ROOT%\android\jniLibs\arm64-v8a\" >nul
echo built %TARGET%
