@echo off
rem UnturnedServerPilot launcher - ASCII comments only, CRLF line endings.
chcp 65001 >nul
title 编译 UnturnedServerPilot 图形界面
cd /d "%~dp0"
set CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe
if not exist "%CSC%" set CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe
if not exist "%CSC%" (
  echo [失败] 未找到系统 csc.exe。可能原因: 未安装 .NET Framework 4.8。
  echo 怎么解决: 到微软官网安装 .NET Framework 4.8 后重试;或直接用 一键开服.bat / 管理面板.bat,无需编译。
  pause
  exit /b 1
)
echo 正在编译图形界面(零依赖,用系统 csc.exe)...
"%CSC%" /nologo /target:winexe /out:"%~dp0UnturnedServerPilot.exe" /reference:System.Windows.Forms.dll /reference:System.Drawing.dll "%~dp0src\Program.cs"
if errorlevel 1 (
  echo [失败] 编译失败,请看上方 csc 报错;确认 src\Program.cs 完整且 .NET Framework 4.8 已安装。
  pause
  exit /b 1
)
echo [成功] 已生成 UnturnedServerPilot.exe,双击即可打开图形界面(exe 需与 pilot.ps1 同目录)。
pause
