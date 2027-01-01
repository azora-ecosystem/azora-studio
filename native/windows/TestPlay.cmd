@echo off
setlocal
set "test=%TEMP%\Azora Play %RANDOM%-%RANDOM%"
mkdir "%test%" || exit /b 1
echo Test files and log in "%test%"
xcopy "%~dp0resources\project-browser\templates\3d-empty\*" "%test%\My Game\" /E /I /Q >nul || exit /b 1
set "AZORA_STUDIO_TRACE=1"
set "AZORA_STUDIO_SHOTS=%test:\=/%"
set "AZORA_STUDIO_FRAME_LIMIT=18000"
set "AZORA_STUDIO_SCRIPT=wait 8; command runPlay; waitPlay 5; shot playing; wait 4; command runPause; wait 5; shot paused; wait 4; command runPlay; wait 15; command runStop; wait 20; quit"
call "%~dp0Start.cmd" "%test%\My Game" >"%test%\studio.log" 2>&1
if errorlevel 1 exit /b 1
type "%test%\studio.log"
if not exist "%test%\playing.png" exit /b 1
if not exist "%test%\paused.png" exit /b 1
findstr /C:"published game frames" "%test%\studio.log" >nul || exit /b 1
findstr /C:"Play paused" "%test%\studio.log" >nul || exit /b 1
findstr /C:"Play stopped" "%test%\studio.log" >nul || exit /b 1
exit /b 0
