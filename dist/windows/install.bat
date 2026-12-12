@echo off
rem stwpatch installer for Windows.
rem   install.bat                              Steam folder found automatically
rem   install.bat "D:\...\Stormworks"          explicit game folder
rem Game and dedicated server both load stwpatch through opengl32.dll (the game ships none).
rem The patch files are shipped as stwpatch_*.dll so that extracting the archive anywhere,
rem even into the game folder, never overwrites a game file.
setlocal EnableExtensions DisableDelayedExpansion
set "SRC=%~dp0"
set "GAME=%~1"
if defined GAME goto have_game
for /f "tokens=2,*" %%a in ('reg query "HKCU\Software\Valve\Steam" /v SteamPath 2^>nul ^| find /i "SteamPath"') do set "GAME=%%b\steamapps\common\Stormworks"
if defined GAME set "GAME=%GAME:/=\%"
rem run from inside the game folder
if not exist "%GAME%\stormworks64.exe" if exist "%SRC%stormworks64.exe" set "GAME=%SRC:~0,-1%"
:have_game
if "%GAME:~-1%"=="\" set "GAME=%GAME:~0,-1%"
if not exist "%GAME%\stormworks64.exe" goto not_found
if not exist "%SRC%stwpatch_opengl32.dll" goto missing_files

tasklist /fi "imagename eq stormworks64.exe" 2>nul | find /i "stormworks64.exe" >nul && goto game_running
tasklist /fi "imagename eq server64.exe" 2>nul | find /i "server64.exe" >nul && goto game_running

echo Game folder: "%GAME%"
call :steam_api_cleanup

call :openal_cleanup

rem ---- game and dedicated server: opengl32.dll (the game ships none) ----
copy /y "%SRC%stwpatch_opengl32.dll" "%GAME%\opengl32.dll" >nul
if errorlevel 1 goto copy_failed
echo   opengl32.dll = stwpatch (stormworks64.exe and server64.exe)

:ini
rem existing stwpatch.ini: new options added, the user's values kept (merge_ini.ps1, .bak kept)
if not exist "%GAME%\stwpatch.ini" goto ini_new
powershell -NoProfile -ExecutionPolicy Bypass -File "%SRC%merge_ini.ps1" "%SRC%stwpatch.ini" "%GAME%\stwpatch.ini"
if errorlevel 1 echo   stwpatch.ini kept as it was (could not add the new options; the defaults apply)
goto ini_done
:ini_new
copy /y "%SRC%stwpatch.ini" "%GAME%\stwpatch.ini" >nul
:ini_done
echo.
echo Installed. Config: stwpatch.ini   Logs: stwpatch.log, stwpatch_server.log
echo If the game does not start: send stwpatch.log and crash.dmp from the game folder.
echo If opengl32.dll disappears (antivirus, Steam "verify files"): run install.bat again.
pause
exit /b 0

rem ---------------------------------------------------------------------------------------
:size
set "SZ=%~z1"
if not defined SZ set "SZ=0"
exit /b 0

:openal_cleanup
rem Up to v1.2.2 stwpatch was a proxy OpenAL64.dll. The game dropped OpenAL on 2026-12-11 and no
rem longer loads it: put the original back, or remove a proxy left without it.
if not exist "%GAME%\OpenAL64_orig.dll" goto openal_proxy
call :size "%GAME%\OpenAL64_orig.dll"
if %SZ% LSS 1000000 goto openal_orig_copy
move /y "%GAME%\OpenAL64_orig.dll" "%GAME%\OpenAL64.dll" >nul
echo   OpenAL64.dll: original put back (unused by the game now)
exit /b 0
:openal_orig_copy
del "%GAME%\OpenAL64_orig.dll"
:openal_proxy
if not exist "%GAME%\OpenAL64.dll" exit /b 0
call :size "%GAME%\OpenAL64.dll"
if %SZ% GEQ 1000000 exit /b 0
del "%GAME%\OpenAL64.dll"
echo   removed the old OpenAL64.dll proxy
exit /b 0

:steam_api_cleanup
rem steam_api64.dll is checked by the game: an older stwpatch replaced it. Put the original back.
if not exist "%GAME%\steam_api64_orig.dll" exit /b 0
call :size "%GAME%\steam_api64.dll"
if %SZ% GEQ 250000 (
  del "%GAME%\steam_api64_orig.dll"
  echo   removed leftover steam_api64_orig.dll
  exit /b 0
)
move /y "%GAME%\steam_api64_orig.dll" "%GAME%\steam_api64.dll" >nul
echo   steam_api64.dll: original restored
exit /b 0

:not_found
echo Stormworks not found in "%GAME%".
echo Usage: install.bat "C:\Program Files (x86)\Steam\steamapps\common\Stormworks"
pause
exit /b 1
:missing_files
echo stwpatch_opengl32.dll not found next to install.bat: extract the whole archive first.
pause
exit /b 1
:game_running
echo Close Stormworks (game and server) first.
pause
exit /b 1
:copy_failed
echo ERROR: copy failed (file in use or no permission?).
pause
exit /b 1
