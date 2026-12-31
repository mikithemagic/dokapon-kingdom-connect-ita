@echo off
title Dokapon Kingdom Connect - Traduzione italiana
if not exist "%~dp0dati\installa.ps1" (
echo Estrai prima tutto lo zip in una cartella, poi riprova.
pause
exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0dati\installa.ps1" -Ripristina
echo.
pause
