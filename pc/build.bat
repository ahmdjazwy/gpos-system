@echo off
chcp 65001 >nul
title G-POS Pro - Build
cd /d "%~dp0"

where python >nul 2>nul
if errorlevel 1 (
    echo Python is not installed or not in PATH.
    echo Install it from https://www.python.org/downloads/ and CHECK "Add python.exe to PATH".
    pause
    exit /b 1
)

echo Installing build requirements...
python -m pip install -r requirements.txt pyinstaller
if errorlevel 1 (
    echo Failed to install. Check your internet connection.
    pause
    exit /b 1
)

python installer\build.py
if errorlevel 1 (
    echo Build failed.
    pause
    exit /b 1
)

echo.
echo Done. App folder: dist\G-POS-Pro
echo Installer ^(if Inno Setup is installed^): installer_output\G-POS-Pro-Setup.exe
pause
