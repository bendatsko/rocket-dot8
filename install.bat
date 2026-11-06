@echo off
rem install.bat - installs rocket-dot8 on Windows.
rem
rem The project's tools (Verilator, Icarus Verilog, the RISC-V compiler) are
rem Linux and macOS programs. On Windows they run inside WSL, the Linux system
rem built into Windows 10 (version 2004 or newer) and Windows 11. This script:
rem   1. checks that Ubuntu can start inside WSL
rem   2. if not, finds out why: virtualization turned off in the BIOS (it says
rem      how to turn it on), or WSL/Ubuntu not installed yet (it installs them,
rem      which needs administrator permission and a restart)
rem   3. runs install.sh inside Ubuntu, which installs everything else
rem
rem Run it by double-clicking it, or from a Command Prompt in this folder.
rem It has no options. Afterwards, work inside Ubuntu (see the README).
rem
rem Note: wsl.exe can fail with a negative error code, so every check below
rem compares the error code with 0 exactly.

setlocal EnableExtensions

set "HERE=%~dp0"
set "HERE=%HERE:~0,-1%"

rem This folder as Ubuntu sees it: C:\Users\me\rocket-dot8 is /mnt/c/Users/me/rocket-dot8
set "DRIVE="
for %%D in (a b c d e f g h i j k l m n o p q r s t u v w x y z) do if /i "%HERE:~0,1%"=="%%D" set "DRIVE=%%D"
set "REST=%HERE:~2%"
set "LINUX_HERE=/mnt/%DRIVE%%REST:\=/%"

where wsl >nul 2>nul
if not "%ERRORLEVEL%"=="0" goto no_wsl

rem --- 1. Find an Ubuntu that starts -----------------------------------------

set "DISTRO="
wsl -d Ubuntu-24.04 -e true >nul 2>nul
if "%ERRORLEVEL%"=="0" set "DISTRO=Ubuntu-24.04"
if defined DISTRO goto run_install
wsl -d Ubuntu -e true >nul 2>nul
if "%ERRORLEVEL%"=="0" set "DISTRO=Ubuntu"
if defined DISTRO goto run_install
goto no_ubuntu

rem --- 3. Run install.sh inside Ubuntu ------------------------------------------

:run_install
echo Using WSL with %DISTRO%.
echo Running install.sh inside it. It may ask for your Ubuntu password.
echo.
wsl -d %DISTRO% --cd "%HERE%" -e bash ./install.sh
if not "%ERRORLEVEL%"=="0" goto install_failed
echo.
echo Install finished. From now on, work inside Ubuntu:
echo   1. Open "Ubuntu" from the Start menu.
echo   2. cd "%LINUX_HERE%"
echo   3. make
echo.
pause
exit /b 0

:install_failed
echo.
echo install.sh stopped with an error (see above).
echo.
pause
exit /b 1

rem --- 2. Ubuntu does not start: find out why --------------------------------

:no_ubuntu
set "VIRT="
set "VIRT_FILE=%TEMP%\rocket-dot8-virtualization.txt"
powershell -NoProfile -Command "$cs = Get-CimInstance Win32_ComputerSystem; $cpu = @(Get-CimInstance Win32_Processor)[0]; if ($cs.HypervisorPresent -or $cpu.VirtualizationFirmwareEnabled) { 'on' } else { 'off' }" > "%VIRT_FILE%" 2>nul
set /p VIRT=<"%VIRT_FILE%"
del "%VIRT_FILE%" >nul 2>nul
if "%VIRT%"=="off" goto virtualization_off

echo Ubuntu does not start in WSL yet. Installing WSL, the Windows part it needs
echo ("Virtual Machine Platform"), and Ubuntu 24.04 now.
echo Windows will ask for administrator permission.
echo.
powershell -NoProfile -Command "Start-Process -FilePath cmd.exe -ArgumentList '/c','wsl --install --no-distribution & wsl --install -d Ubuntu-24.04 --no-launch & pause' -Verb RunAs -Wait"
echo.
echo Next:
echo   1. Restart the computer.
echo   2. Open "Ubuntu" from the Start menu once, and pick a user name and password.
echo   3. Run install.bat again.
echo.
pause
exit /b 0

:virtualization_off
echo Ubuntu cannot start: virtualization is turned off in this computer's
echo firmware (BIOS/UEFI) settings. Windows needs it to run Linux. To turn it on:
echo   1. Restart, and press the setup key while the computer starts
echo      (usually Del or F2).
echo   2. AMD processor: set "SVM Mode" to Enabled.
echo      Intel processor: set "Intel Virtualization Technology" (VT-x) to Enabled.
echo      It is usually under Advanced, CPU Configuration (on some boards OC or Tweaker).
echo   3. Save and exit, start Windows, and run install.bat again.
echo.
pause
exit /b 1

:no_wsl
echo WSL is not available on this computer.
echo It needs Windows 10 version 2004 or newer, or Windows 11.
echo.
pause
exit /b 1
