@echo off
chcp 65001 >nul
title HIWONDER - Windows 一键环境配置工具
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
echo.
pause
