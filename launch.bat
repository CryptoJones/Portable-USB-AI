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
  echo codex: pass --profile. Choices: tencent alibaba openrouter openai 1>&2
  exit /b 1
)
set "CODEX_HOME=%ROOT%\home"
set /p TENCENT_API_KEY=<"%ROOT%\secrets\tencent.key" 2>nul
set /p ALIBABA_API_KEY=<"%ROOT%\secrets\alibaba.key" 2>nul
set /p OPENROUTER_API_KEY=<"%ROOT%\secrets\openrouter.key" 2>nul
set /p OPENAI_API_KEY=<"%ROOT%\secrets\openai.key" 2>nul
if /i "!PROFILE!"=="tencent" set "ACTIVE_KEY=!TENCENT_API_KEY!"
if /i "!PROFILE!"=="alibaba" set "ACTIVE_KEY=!ALIBABA_API_KEY!"
if /i "!PROFILE!"=="openrouter" set "ACTIVE_KEY=!OPENROUTER_API_KEY!"
if /i "!PROFILE!"=="openai" set "ACTIVE_KEY=!OPENAI_API_KEY!"
if not defined ACTIVE_KEY (
  echo codex: no API key loaded for profile !PROFILE!. Check secrets\!PROFILE!.key. 1>&2
  exit /b 1
)
echo !ACTIVE_KEY! | findstr /b /c:"YOUR_" >nul && (
  echo codex: secrets\!PROFILE!.key still holds the placeholder. Run setup.ps1 or edit it. 1>&2
  exit /b 1
)
set "CATALOG=%CODEX_HOME%\%PROFILE%.model_catalog.json"
if not exist "%CATALOG%" set "CATALOG=%CODEX_HOME%\model_catalog.json"
set "CATALOG_TOML="
if exist "%CATALOG%" set "CATALOG_TOML=!CATALOG:\=/!"
set /p CODEX_VERSION=<"%ROOT%\VERSION" 2>nul
if not defined CODEX_VERSION set "CODEX_VERSION=unknown"
set "TMPBIN=%TEMP%\codex-ventoy-!CODEX_VERSION!"
if not exist "!TMPBIN!\.ready" (
  if not exist "!TMPBIN!\bin" mkdir "!TMPBIN!\bin"
  if not exist "!TMPBIN!\codex-resources" mkdir "!TMPBIN!\codex-resources"
  if not exist "!TMPBIN!\codex-path" mkdir "!TMPBIN!\codex-path"
  robocopy "%ROOT%\bin\win-x64" "!TMPBIN!" codex-package.json /NFL /NDL /NJH /NJS /NC /NS /NP /R:3 /W:1 >nul
  if errorlevel 8 goto :stage_failed
  robocopy "%ROOT%\bin\win-x64" "!TMPBIN!\bin" codex.exe codex-code-mode-host.exe /NFL /NDL /NJH /NJS /NC /NS /NP /R:3 /W:1 >nul
  if errorlevel 8 goto :stage_failed
  robocopy "%ROOT%\bin\win-x64\codex-resources" "!TMPBIN!\codex-resources" /NFL /NDL /NJH /NJS /NC /NS /NP /R:3 /W:1 >nul
  if errorlevel 8 goto :stage_failed
  robocopy "%ROOT%\bin\win-x64\codex-path" "!TMPBIN!\codex-path" /NFL /NDL /NJH /NJS /NC /NS /NP /R:3 /W:1 >nul
  if errorlevel 8 goto :stage_failed
  echo ready> "!TMPBIN!\.ready"
)
if defined CATALOG_TOML (
  "%TMPBIN%\bin\codex.exe" -c "model_catalog_json=\"!CATALOG_TOML!\"" %*
) else (
  "%TMPBIN%\bin\codex.exe" %*
)
exit /b %errorlevel%

:stage_failed
echo codex: could not stage binaries into !TMPBIN! - close other Codex sessions or delete that folder and retry. 1>&2
exit /b 1
