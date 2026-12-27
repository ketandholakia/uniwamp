@echo off
setlocal EnableExtensions

set "ROOT=%~dp0.."
set "POWERSHELL=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "VERIFY_SCRIPT=%ROOT%\scripts\verify-br08-installer-profiles.ps1"
set "IN_APP_DIR="
set "IN_INSTALLER_DIR="
set "PROFILE="
set "REQUEST=%~1"

if not defined REQUEST goto usage_error
if /I "%REQUEST%"=="validate" goto validate_only

if /I "%REQUEST%"=="PHP82" set "PROFILE=PHP82"
if /I "%REQUEST%"=="PHP83" set "PROFILE=PHP83"
if /I "%REQUEST%"=="PHP84" set "PROFILE=PHP84"
if /I "%REQUEST%"=="PHP85" set "PROFILE=PHP85"
if /I "%REQUEST%"=="Full" set "PROFILE=Full"
if /I "%REQUEST%"=="all" set "PROFILE=all"
if not defined PROFILE goto unsupported_profile

if not exist "%POWERSHELL%" goto missing_powershell
if not exist "%VERIFY_SCRIPT%" goto missing_verifier

set "CALLER_ISCC="
if defined UNIWAMP_ISCC set "CALLER_ISCC=%UNIWAMP_ISCC%"
if not defined CALLER_ISCC if defined ISCC set "CALLER_ISCC=%ISCC%"
set "ISCC="
if defined CALLER_ISCC set "ISCC=%CALLER_ISCC%"
if exist "%ProgramFiles(x86)%\Inno Setup 7\ISCC.exe" set "ISCC=%ProgramFiles(x86)%\Inno Setup 7\ISCC.exe"
if not defined ISCC if exist "%ProgramFiles%\Inno Setup 7\ISCC.exe" set "ISCC=%ProgramFiles%\Inno Setup 7\ISCC.exe"
if not defined ISCC if exist "%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe" set "ISCC=%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe"
if not defined ISCC if exist "%ProgramFiles%\Inno Setup 6\ISCC.exe" set "ISCC=%ProgramFiles%\Inno Setup 6\ISCC.exe"
if not defined ISCC for /f "delims=" %%I in ('where ISCC.exe 2^>nul') do if not defined ISCC set "ISCC=%%I"

if not defined ISCC goto missing_iscc
if not exist "%ISCC%" goto missing_iscc
if not exist "%ROOT%\installer\redist\vc_redist.x64.exe" goto missing_redist

if /I "%UNIWAMP_SKIP_APP_BUILD%"=="1" goto compile_stage

set "RSVARS="
if defined UNIWAMP_RSVARS if exist "%UNIWAMP_RSVARS%" set "RSVARS=%UNIWAMP_RSVARS%"
if not defined RSVARS if defined BDS if exist "%BDS%\bin\rsvars.bat" set "RSVARS=%BDS%\bin\rsvars.bat"
if not defined RSVARS if exist "%ProgramFiles(x86)%\Embarcadero\Studio\23.0\bin\rsvars.bat" set "RSVARS=%ProgramFiles(x86)%\Embarcadero\Studio\23.0\bin\rsvars.bat"
if not defined RSVARS if exist "%ProgramFiles%\Embarcadero\Studio\23.0\bin\rsvars.bat" set "RSVARS=%ProgramFiles%\Embarcadero\Studio\23.0\bin\rsvars.bat"
if not exist "%RSVARS%" goto missing_delphi

pushd "%ROOT%\src"
set "IN_APP_DIR=1"
call "%RSVARS%"
if errorlevel 1 goto build_failed
if exist "UniWampAssets.res" goto run_msbuild
"%BDS%\bin\brcc32.exe" UniWampAssets.rc -foUniWampAssets.res
if errorlevel 1 goto build_failed
:run_msbuild
msbuild UniWamp.dproj /t:Build /p:Config=Release /p:Platform=Win32 /p:DCC_ExeOutput=tmpbuild\bin /p:DCC_DcuOutput=tmpbuild\dcu
if errorlevel 1 goto build_failed
popd
set "IN_APP_DIR="

:compile_stage
pushd "%~dp0"
set "IN_INSTALLER_DIR=1"
if /I "%PROFILE%"=="all" goto compile_all
if /I "%PROFILE%"=="PHP82" goto compile_php82
if /I "%PROFILE%"=="PHP83" goto compile_php83
if /I "%PROFILE%"=="PHP84" goto compile_php84
if /I "%PROFILE%"=="PHP85" goto compile_php85
if /I "%PROFILE%"=="Full" goto compile_full
goto build_failed

:compile_all
call :compile_one PHP82 "UniWamp.Php82.iss"
if errorlevel 1 goto build_failed
call :compile_one PHP83 "UniWamp.Php83.iss"
if errorlevel 1 goto build_failed
call :compile_one PHP84 "UniWamp.Php84.iss"
if errorlevel 1 goto build_failed
call :compile_one PHP85 "UniWamp.Php85.iss"
if errorlevel 1 goto build_failed
call :compile_one Full "UniWamp.Full.iss"
if errorlevel 1 goto build_failed
goto build_success

:compile_php82
call :compile_one PHP82 "UniWamp.Php82.iss"
if errorlevel 1 goto build_failed
goto build_success

:compile_php83
call :compile_one PHP83 "UniWamp.Php83.iss"
if errorlevel 1 goto build_failed
goto build_success

:compile_php84
call :compile_one PHP84 "UniWamp.Php84.iss"
if errorlevel 1 goto build_failed
goto build_success

:compile_php85
call :compile_one PHP85 "UniWamp.Php85.iss"
if errorlevel 1 goto build_failed
goto build_success

:compile_full
call :compile_one Full "UniWamp.Full.iss"
if errorlevel 1 goto build_failed
goto build_success

:build_success
popd
set "IN_INSTALLER_DIR="
exit /b 0

:build_failed
set "EXITCODE=%ERRORLEVEL%"
if defined IN_APP_DIR popd
if defined IN_INSTALLER_DIR popd
if "%EXITCODE%"=="0" set "EXITCODE=1"
echo ERROR: Installer build failed with exit code %EXITCODE%.
exit /b %EXITCODE%

:validate_only
if not exist "%POWERSHELL%" goto missing_powershell
if not exist "%VERIFY_SCRIPT%" goto missing_verifier
"%POWERSHELL%" -NoProfile -ExecutionPolicy Bypass -File "%VERIFY_SCRIPT%" -RepoRoot "%ROOT%"
set "VERIFY_EXIT=%ERRORLEVEL%"
exit /b %VERIFY_EXIT%

:compile_one
set "TARGET_PROFILE=%~1"
set "TARGET_WRAPPER=%~2"
if not exist "%TARGET_WRAPPER%" goto compile_wrapper_missing
echo [UniWamp] Compiling %TARGET_PROFILE% (%TARGET_WRAPPER%)...
call "%ISCC%" "%TARGET_WRAPPER%"
set "COMPILER_EXIT=%ERRORLEVEL%"
if "%COMPILER_EXIT%"=="0" exit /b 0
echo ERROR: Inno Setup compilation failed for profile %TARGET_PROFILE% with exit code %COMPILER_EXIT%.
exit /b %COMPILER_EXIT%

:compile_wrapper_missing
echo ERROR: Installer wrapper not found: %TARGET_WRAPPER%
exit /b 1

:usage_error
echo Usage: build-installer.bat ^<PHP82^|PHP83^|PHP84^|PHP85^|Full^|all^|validate^>
echo Supported profiles: PHP82, PHP83, PHP84, PHP85, Full
echo Use "all" to compile all five installers, or "validate" to run source/profile validation without ISCC.exe.
exit /b 2

:unsupported_profile
echo ERROR: Unsupported installer profile.
echo Supported profiles: PHP82, PHP83, PHP84, PHP85, Full, all, validate.
exit /b 2

:missing_powershell
echo ERROR: Windows PowerShell not found: %POWERSHELL%
exit /b 1

:missing_verifier
echo ERROR: Installer profile verifier not found: %VERIFY_SCRIPT%
exit /b 1

:missing_delphi
echo ERROR: Delphi environment setup not found: %RSVARS%
echo Set UNIWAMP_RSVARS or BDS, or set UNIWAMP_SKIP_APP_BUILD=1 only for wrapper/compiler failure simulation.
exit /b 1

:missing_iscc
echo ERROR: Inno Setup compiler (ISCC.exe) not found.
if defined ISCC echo Configured compiler path: %ISCC%
echo Searched UNIWAMP_ISCC, ISCC, Program Files Inno Setup 6, and PATH.
echo Install Inno Setup 6 on this release builder or set UNIWAMP_ISCC to the full path of ISCC.exe, then rerun.
echo Unattended Inno Setup installation is intentionally not performed.
exit /b 1

:missing_redist
echo ERROR: Bundled VC++ redistributable not found: %ROOT%\installer\redist\vc_redist.x64.exe
echo Download it from the official Microsoft release channel before building the installer.
exit /b 1
