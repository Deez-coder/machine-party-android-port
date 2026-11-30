@echo off
rem Machine Party Android Port - original code, GPL-3.0-or-later.
rem Builds the patched Godot 4.6.3 Windows runtime (template_release) for desktop tests of our engine patches.
rem Source: engine\godot46 (Godot 4.6.3-stable plus our patches, see engine\README.md; not stored in git).
rem Requires Visual Studio 2026 (v18) C++ tools and SCons 4.10 or newer (older SCons does not find VS 2026), kept in
rem the project: python -m pip install --target .cache\scons scons==4.11.1. Output: engine\godot46\bin\
rem Jobs default to 6 (fits 8 GB of RAM); pass e.g. -j12 to override. Vulkan only (d3d12=no), as on phones.
rem vcvars64.bat fails ("\Windows was unexpected at this time") when an inherited PATH entry contains characters it
rem can't parse, so start from a minimal PATH that keeps Python reachable.
for /f "delims=" %%P in ('python -c "import sys,os; print(os.path.dirname(sys.executable))"') do set "PYDIR=%%P"
set "PATH=%SystemRoot%\system32;%SystemRoot%;%SystemRoot%\System32\Wbem;%PYDIR%;%LOCALAPPDATA%\Microsoft\WindowsApps;%ProgramFiles(x86)%\Microsoft Visual Studio\Installer"
set "PYTHONPATH=%~dp0..\.cache\scons"
call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1
cd /d "%~dp0godot46"
python -m SCons platform=windows target=template_release d3d12=no -j6 %*
