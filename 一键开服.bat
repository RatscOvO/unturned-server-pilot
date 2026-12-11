@echo off
rem UnturnedServerPilot launcher - ASCII comments only, CRLF line endings.
chcp 65001 >nul
title UnturnedServerPilot 一键开服
cd /d "%~dp0"
echo ============================================
echo   UnturnedServerPilot 一键开服
echo   失败时窗口不会闪退,请看中文提示处理
echo ============================================
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0pilot.ps1" -Action OneClick
set RC=%ERRORLEVEL%
if not "%RC%"=="0" (
  echo.
  echo [失败] 脚本异常退出。可能原因: PowerShell 被禁用/文件损坏/路径问题。
  echo 怎么解决: 确认 pilot.ps1 与本 bat 在同一目录; Win10/11 自带 PowerShell 5.1;
  echo           日志在 logs 文件夹; 仍不行请带诊断报告提 Issue。
)
echo.
pause
exit /b %RC%
