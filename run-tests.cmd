@echo off
setlocal EnableDelayedExpansion
rem Runs the headless regression suite. Requires Godot 4.8 in .tools\godot\4.8-stable\.
set "GODOT=%~dp0.tools\godot\4.8-stable\Godot_v4.8-stable_win64_console.exe"
if not exist "%GODOT%" (
    echo Godot 4.8 console binary was not found in .tools\godot\4.8-stable\.
    echo Place Godot_v4.8-stable_win64_console.exe there and run this script again.
    pause
    exit /b 1
)
set "FAILED=0"
for %%T in (industrial_asset_test warehouse_generation_test bio_worker_test worker_fall_test host_audio_test) do (
    echo === %%T
    "%GODOT%" --headless --path "%~dp0." --script res://tests/%%T.gd
    if errorlevel 1 set "FAILED=1"
)
echo === audio_component_test
"%GODOT%" --headless --path "%~dp0." --script res://audio/tests/audio_component_test.gd
if errorlevel 1 set "FAILED=1"
if "!FAILED!"=="1" (
    echo TESTS FAILED
    exit /b 1
)
echo ALL TESTS PASSED
exit /b 0
