Unicode true
Name "DeepSeek Harness"
OutFile "DeepSeek Harness-1.0.0-portable.exe"
Icon "payload\icon.ico"
RequestExecutionLevel user
SilentInstall silent
SetCompressor zlib
SetCompress off

!ifndef BUILD_ID
  !define BUILD_ID "0"
!endif

; Cached extraction location (persists across launches).
!define CACHE_ROOT "$LOCALAPPDATA\DeepSeekHarness"

Section "Main" SEC01
  ; Kill any instance still running (keeps launches single-instance).
  nsExec::ExecToLog 'cmd /c taskkill /f /im "DeepSeek Harness.exe" >nul 2>&1'
  Sleep 1200

  ; Show the "extracting resources" popup immediately (covers first-launch extract
  ; and the brief app-startup on later launches).
  SetOutPath "$TEMP"
  File "/oname=dsh-splash.ps1" "splash.ps1"
  Exec 'powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "$TEMP\dsh-splash.ps1"'

  ; ---- cache hit? skip extraction ----
  IfFileExists "${CACHE_ROOT}\app\DeepSeek Harness.exe" 0 doExtract
  IfFileExists "${CACHE_ROOT}\build.id" 0 doExtract
  FileOpen $0 "${CACHE_ROOT}\build.id" r
  FileRead $0 $1
  FileClose $0
  StrCmp $1 "${BUILD_ID}" skipExtract 0
  StrCmp $1 "${BUILD_ID}$\r$\n" skipExtract doExtract

doExtract:
  ; Extract directly into the cache. build.id is written LAST, so an interrupted
  ; extraction is detected next launch and retried.
  RMDir /r "${CACHE_ROOT}\app"
  CreateDirectory "${CACHE_ROOT}\app"
  SetOutPath "${CACHE_ROOT}\app"
  File "/oname=app.tar" "payload\app.tar"
  File "/oname=tar.exe" "payload\tar.exe"
  nsExec::Exec '"$OUTDIR\tar.exe" -xf "$OUTDIR\app.tar" -C "$OUTDIR"'
  Pop $0
  Delete "$OUTDIR\app.tar"
  Delete "$OUTDIR\tar.exe"
  FileOpen $0 "${CACHE_ROOT}\build.id" w
  FileWrite $0 "${BUILD_ID}"
  FileClose $0

skipExtract:
  ExecWait '"${CACHE_ROOT}\app\DeepSeek Harness.exe"'
SectionEnd
