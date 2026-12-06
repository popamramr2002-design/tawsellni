@echo off
setlocal

rem Build the Flutter web release bundle.
echo [1/2] flutter build web --release
call flutter build web --release
if errorlevel 1 (
    echo Build failed. Aborting.
    pause
    exit /b 1
)

rem Serve the built files on port 8080.
echo [2/2] Serving build/web at http://127.0.0.1:8080
cd /d build\web
rem Open the default browser a couple of seconds after the server starts.
start "" cmd /c "timeout /t 2 /nobreak >nul && start http://127.0.0.1:8080"
python -m http.server 8080
if errorlevel 1 (
    echo Failed to start the Python HTTP server.
    pause
    exit /b 1
)

endlocal