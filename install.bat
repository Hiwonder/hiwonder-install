@echo off
chcp 65001 >nul
title HIWONDER - Windows 一键环境配置工具
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; Invoke-Expression ([System.IO.File]::ReadAllText('%~dp0install.ps1', [System.Text.Encoding]::UTF8))"
echo.
pause
