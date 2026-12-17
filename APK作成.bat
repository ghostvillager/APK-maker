@echo off
chcp 65001 >nul
setlocal EnableDelayedExpansion

title APK Create - Boundless Black 2

echo.
echo  ========================================
echo   APK Create Customor
echo  ========================================
echo.

cd /d "%~dp0"

where flutter >nul 2>&1
if errorlevel 1 goto :NoFlutter

echo [1/3] Getting dependencies...
echo.
call flutter pub get
if errorlevel 1 goto :PubGetFailed

echo.
echo [2/3] Building release APK...
echo       (This may take a few minutes)
echo.
call flutter build apk --release
if errorlevel 1 goto :BuildFailed

echo.
echo [3/3] Done!
echo.

set "APK_PATH=build\app\outputs\flutter-apk\app-release.apk"
set "APK_FULL=%CD%\%APK_PATH%"

if not exist "%APK_PATH%" goto :NotFound

echo  APK created:
echo    %APK_FULL%
echo.
echo  Open in Explorer? (Y/N)
set /p OPEN_FOLDER=
if /i "!OPEN_FOLDER!"=="Y" (
    explorer /select,"%APK_FULL%"
)
goto :End

:NoFlutter
echo [ERROR] Flutter not found.
echo         Install Flutter SDK and add it to PATH.
echo.
pause
exit /b 1

:PubGetFailed
echo.
echo [ERROR] flutter pub get failed.
pause
exit /b 1

:BuildFailed
echo.
echo [ERROR] APK build failed.
pause
exit /b 1

:NotFound
echo [WARNING] APK file not found.
echo           Build seemed successful, but please check the output path.
echo           Expected: %APK_FULL%
goto :End

:End
echo.
echo  Press any key to exit...
pause >nul
endlocal
