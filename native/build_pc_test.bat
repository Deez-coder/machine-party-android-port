@echo off
rem Party Port - original code, GPL-3.0-or-later. Builds the PC test tool for native\partyconvert.cpp
rem (.work\partyconvert.exe), used by tools\check_partyconvert.py to compare the launcher's texture conversion with
rem tools\transcode_etc2.gd (Godot's own). Needs Visual Studio (C++ tools) and engine\godot46.
set "ROOT=%~dp0.."
set "GD=%ROOT%\engine\godot46\thirdparty"
call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat" >nul
cd /d "%ROOT%\.work"
cl /nologo /O2 /EHsc /std:c++17 /DBDCONVERT_CLI /DNOMINMAX /I"%GD%\etcpak" /I"%GD%\misc" "%ROOT%\native\partyconvert.cpp" "%GD%\etcpak\ProcessRGB.cpp" "%GD%\etcpak\ProcessDxtc.cpp" "%GD%\etcpak\Tables.cpp" "%GD%\etcpak\Dither.cpp" "%GD%\etcpak\DecodeRGB.cpp" /Fe:partyconvert.exe || exit /b 1
