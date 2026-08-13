Unicode true
Name "DeepSeek Harness"
OutFile "DeepSeek Harness-1.0.0-portable.exe"
Icon "payload\icon.ico"
RequestExecutionLevel user
SilentInstall silent
SetCompressor zlib
SetCompress off

InstallDir "$TEMP\DeepSeekHarnessPortable"

Section "Main" SEC01
  ; clean leftovers from a previous run
  RMDir /r "$INSTDIR"
  CreateDirectory "$INSTDIR"
  SetOutPath "$INSTDIR"

  File "/oname=app.tar" "payload\app.tar"
  File "/oname=tar.exe" "payload\tar.exe"

  DetailPrint "Extracting runtime, please wait..."
  nsExec::Exec '"$INSTDIR\tar.exe" -xf "$INSTDIR\app.tar" -C "$INSTDIR"'
  Pop $0

  DetailPrint "Starting DeepSeek Harness..."
  ExecWait '"$INSTDIR\DeepSeek Harness.exe"'

  ; allow the app and its child processes to release file handles
  Sleep 2000
  RMDir /r "$INSTDIR"
SectionEnd
