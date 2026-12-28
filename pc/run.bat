@echo off
chcp 65001 >nul
title G-POS Pro
cd /d "%~dp0"

where python >nul 2>nul
if errorlevel 1 (
    echo Python is not installed or not in PATH.
    echo Install it from https://www.python.org/downloads/ and CHECK "Add python.exe to PATH".
    pause
    exit /b 1
)

python -c "import customtkinter, openpyxl, reportlab, arabic_reshaper, bidi, cryptography, PIL" >nul 2>nul
if errorlevel 1 (
    echo Installing required libraries ^(first time only^)...
    python -m pip install -r requirements.txt
    if errorlevel 1 (
        echo Failed to install libraries. Check your internet connection.
        pause
        exit /b 1
    )
)

python main.py
if errorlevel 1 pause
