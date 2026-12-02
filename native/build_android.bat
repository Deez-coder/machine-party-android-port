@echo off
rem Party Port - original code, GPL-3.0-or-later. Adapted from the Buckshot Roulette port's native/build_android.bat.
rem Builds libpartyconvert.so (arm64) for the launcher into android\jniLibs\arm64-v8a\ (not in git; built from source
rem here). Needs the Android NDK 29.0.14206865 (default: the Buckshot port's workspace, override with ANDROID_TOOLS) and
rem engine\godot46 (etcpak and bcdec sources).
set "ROOT=%~dp0.."
if "%ANDROID_TOOLS%"=="" set "ANDROID_TOOLS=%USERPROFILE%\Documents\buckdroid roulette\.cache"
set "GD=%ROOT%\engine\godot46\thirdparty"
set "NDK=%ANDROID_TOOLS%\android\sdk\ndk\29.0.14206865"
set "CXX=%NDK%\toolchains\llvm\prebuilt\windows-x86_64\bin\clang++.exe"
if not exist "%ROOT%\android\jniLibs\arm64-v8a" mkdir "%ROOT%\android\jniLibs\arm64-v8a"
"%CXX%" --target=aarch64-linux-android24 -O2 -fPIC -shared -std=c++17 -static-libstdc++ -fvisibility=hidden -ffile-prefix-map="%ROOT%"=. -Wl,--build-id=sha1 -Wl,-z,max-page-size=16384 -I"%GD%\etcpak" -I"%GD%\misc" "%ROOT%\native\partyconvert.cpp" "%GD%\etcpak\ProcessRGB.cpp" "%GD%\etcpak\ProcessDxtc.cpp" "%GD%\etcpak\Tables.cpp" "%GD%\etcpak\Dither.cpp" "%GD%\etcpak\DecodeRGB.cpp" -o "%ROOT%\android\jniLibs\arm64-v8a\libpartyconvert.so" -llog || exit /b 1
