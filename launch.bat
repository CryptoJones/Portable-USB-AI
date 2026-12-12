@echo off
setlocal EnableExtensions EnableDelayedExpansion
set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "PROFILE="
set "NEXT_IS_PROFILE="
for %%A in (%*) do (
  set "ARG=%%~A"
  if defined NEXT_IS_PROFILE (
    set "PROFILE=!ARG!"
    set "NEXT_IS_PROFILE="
  ) else if /i "!ARG!"=="--profile" (
    set "NEXT_IS_PROFILE=1"
  ) else if /i "!ARG!"=="-p" (
    set "NEXT_IS_PROFILE=1"
  ) else (
    echo !ARG! | findstr /b /i /c:"--profile=" >nul && set "PROFILE=!ARG:*--profile==!"
  )
)
if not defined PROFILE (
  echo codex: pass --profile. Choices: tencent alibaba 1>&2
  exit /b 1
)
set "CODEX_HOME=%ROOT%\home"
set /p TENCENT_API_KEY=<"%ROOT%\secrets\tencent.key"
set /p ALIBABA_API_KEY=<"%ROOT%\secrets\alibaba.key"
set "CATALOG_ARG="
set "CATALOG=%CODEX_HOME%\%PROFILE%.model_catalog.json"
if not exist "%CATALOG%" set "CATALOG=%CODEX_HOME%\model_catalog.json"
if exist "%CATALOG%" (
  set "CATALOG_TOML=!CATALOG:\=/!"
  set "CATALOG_ARG=-c model_catalog_json=\"!CATALOG_TOML!\""
)
set "TMPBIN=%TEMP%\codex-ventoy"
if exist "%TMPBIN%\codex.exe" del /f /q "%TMPBIN%\codex.exe" >nul 2>&1
if not exist "%TMPBIN%\bin" mkdir "%TMPBIN%\bin"
if not exist "%TMPBIN%\codex-resources" mkdir "%TMPBIN%\codex-resources"
if not exist "%TMPBIN%\codex-path" mkdir "%TMPBIN%\codex-path"
robocopy "%ROOT%\bin\win-x64" "%TMPBIN%" codex-package.json /NFL /NDL /NJH /NJS /NC /NS /NP >nul
robocopy "%ROOT%\bin\win-x64" "%TMPBIN%\bin" codex.exe codex-code-mode-host.exe /NFL /NDL /NJH /NJS /NC /NS /NP >nul
robocopy "%ROOT%\bin\win-x64\codex-resources" "%TMPBIN%\codex-resources" /NFL /NDL /NJH /NJS /NC /NS /NP >nul
robocopy "%ROOT%\bin\win-x64\codex-path" "%TMPBIN%\codex-path" /NFL /NDL /NJH /NJS /NC /NS /NP >nul
"%TMPBIN%\bin\codex.exe" %CATALOG_ARG% %*
