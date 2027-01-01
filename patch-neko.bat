@echo off
rem Check out Horizon (github.com/horizon-rust/horizon), apply the Neko Launcher
rem patches and, with --build, build the game client the way Horizon's own
rem release workflow does. Windows (cmd); on Linux and macOS use patch-neko.sh.
rem
rem   patch-neko.bat                      newest Horizon nightly into .\horizon
rem   patch-neko.bat --build              ... and build horizon-client.exe
rem   patch-neko.bat --ref <commit> --dir <path> --target <rust triple> --build
rem
rem Exit code 3: no patch set applies to that Horizon commit.
setlocal EnableExtensions EnableDelayedExpansion

set "HERE=%~dp0"
set "HERE=%HERE:~0,-1%"
set "REF="
set "DIR=%HERE%\horizon"
set "TARGET="
set "BUILD=0"

:args
if "%~1"=="" goto parsed
if /i "%~1"=="--ref" (set "REF=%~2" & shift & shift & goto args)
if /i "%~1"=="--dir" (set "DIR=%~2" & shift & shift & goto args)
if /i "%~1"=="--target" (set "TARGET=%~2" & shift & shift & goto args)
if /i "%~1"=="--build" (set "BUILD=1" & shift & goto args)
echo unknown option: %~1 1>&2
exit /b 2
:parsed

rem The newest nightly: its release names the date and the commit it was built from.
for /f "usebackq tokens=1,2" %%a in (`powershell -NoProfile -Command "$r = Invoke-RestMethod https://api.github.com/repos/horizon-rust/horizon/releases/tags/nightly; $d = if ($r.name -match '^Nightly (\d{4}-\d{2}-\d{2}) ') { $Matches[1] } else { '-' }; '{0} {1}' -f $r.target_commitish, $d"`) do (
  set "NIGHTLY=%%a"
  set "NDATE=%%b"
)
if "%REF%"=="" set "REF=%NIGHTLY%"
powershell -NoProfile -Command "if ('%REF%' -notmatch '^[0-9a-f]{40}$') { exit 1 }" || (echo need a full 40-character commit, got: %REF% 1>&2 & exit /b 1)

if not exist "%DIR%" mkdir "%DIR%"
pushd "%DIR%" || exit /b 1
if not exist .git (
  git init -q || goto fail
  git config core.autocrlf false
  git remote add origin https://github.com/horizon-rust/horizon.git
)
git fetch -q --depth 1 origin %REF% || goto fail
git checkout -q --force FETCH_HEAD || goto fail
git clean -q -fdx -e target
rem One patch set per Minecraft line, newest first. git apply takes a whole set or
rem nothing, so a set that does not fit leaves the tree untouched. Horizon's docs change
rem almost daily and no build reads what the patches say there, so they stay as they are.
for /f "usebackq" %%s in (`powershell -NoProfile -Command "Get-ChildItem -Directory -Name '%HERE%\patches' | Sort-Object { [version]$_ } -Descending"`) do (
  type "%HERE%\patches\%%s\*.patch" 2>nul | git apply --whitespace=nowarn "--exclude=docs/*" - 2>nul && (
    echo applied patches\%%s
    goto patched
  )
)
set "NAME=%REF%"
if "%REF%"=="%NIGHTLY%" set "NAME=nightly-%NDATE%-%REF:~0,7%"
echo no patch set in patches\ applies to Horizon %NAME% 1>&2
popd
exit /b 3
:patched

if not "%BUILD%"=="1" (popd & exit /b 0)

set /p TOOLCHAIN=<tools\ci\rust-version
if "%TARGET%"=="" (
  rustup toolchain install %TOOLCHAIN% --profile minimal >nul || goto fail
) else (
  rustup toolchain install %TOOLCHAIN% --profile minimal --target %TARGET% >nul || goto fail
)
rem Horizon's release build: version stamps, and a static C runtime.
if not "%NDATE%"=="-" if "%REF%"=="%NIGHTLY%" (
  set "HORIZON_VERSION=nightly-%NDATE%"
  set "HORIZON_NIGHTLY=%NDATE% %REF:~0,7%"
)
set "RUSTFLAGS=-C target-feature=+crt-static"
if "%TARGET%"=="" (
  cargo +%TOOLCHAIN% build --release --locked -p horizon-official --bin horizon-official || goto fail
  echo built %DIR%\target\release\horizon-official.exe
) else (
  cargo +%TOOLCHAIN% build --release --locked --target %TARGET% -p horizon-official --bin horizon-official || goto fail
  echo built %DIR%\target\%TARGET%\release\horizon-official.exe
)
popd
exit /b 0

:fail
popd
exit /b 1
