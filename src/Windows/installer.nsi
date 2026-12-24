Unicode true
RequestExecutionLevel user
!include "MUI2.nsh"
!include "x64.nsh"
!include "Sections.nsh"
!define APP "LightStudio"
!define RUN "Software\Microsoft\Windows\CurrentVersion\Run"
!define UNKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\LightStudio"
!define PAYLOAD "bin/release-win"
Name "${APP}"
OutFile "bin/LightStudio-Setup-x64.exe"
InstallDir "$LOCALAPPDATA\Programs\LightStudio"
SetCompressor zlib
VIProductVersion "2.11.1.0"
VIAddVersionKey "ProductName" "${APP}"
VIAddVersionKey "FileDescription" "LightStudio Setup (Windows x64)"
VIAddVersionKey "FileVersion" "2.11.1"
VIAddVersionKey "LegalCopyright" "Unofficial controller. See bundled licenses."
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TEXT "Install LightStudio for your Windows account. You'll find it in Start and the notification area.$\r$\n$\r$\nQuit any running copy using its sun icon before continuing. Your presets and pairing will be kept."
!insertmacro MUI_PAGE_WELCOME
!define MUI_COMPONENTSPAGE_NODESC
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\LightStudio.exe"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

!macro CheckClosed
  retry:
  System::Call 'kernel32::OpenMutexW(i 0x100000, i 0, w "Local\LightStudioTray") p.r0'
  ${If} $0 != 0
    System::Call 'kernel32::CloseHandle(p r0)'
    MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "Right-click the LightStudio sun in the notification area and choose Quit. Then select Retry." /SD IDCANCEL IDRETRY retry
    Abort
  ${EndIf}
!macroend

Section "LightStudio and Start menu shortcut" Base
  SectionIn RO
  !insertmacro CheckClosed
  SetOutPath "$INSTDIR"
  File "${PAYLOAD}/LightStudio.exe"
  File "${PAYLOAD}/node.exe"
  File "${PAYLOAD}/README.txt"
  SetOutPath "$INSTDIR\Mesh"
  File "${PAYLOAD}/Mesh/*.mts"
  File "${PAYLOAD}/Mesh/*.mjs"
  File "${PAYLOAD}/Mesh/LICENSE"
  File "${PAYLOAD}/Mesh/Node-LICENSE"
  SetOutPath "$INSTDIR"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortcut "$SMPROGRAMS\LightStudio.lnk" "$INSTDIR\LightStudio.exe"
  WriteRegStr HKCU "${UNKEY}" "DisplayName" "${APP}"
  WriteRegStr HKCU "${UNKEY}" "DisplayVersion" "2.11.1"
  WriteRegStr HKCU "${UNKEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNKEY}" "DisplayIcon" "$INSTDIR\LightStudio.exe"
  WriteRegStr HKCU "${UNKEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegDWORD HKCU "${UNKEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNKEY}" "NoRepair" 1
  DeleteRegValue HKCU "${RUN}" "${APP}"
SectionEnd

Section /o "Start in the system tray at sign-in" Startup
  WriteRegStr HKCU "${RUN}" "${APP}" '"$INSTDIR\LightStudio.exe" --tray'
SectionEnd

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_ICONSTOP "LightStudio requires 64-bit Windows."
    Abort
  ${EndIf}
  ReadRegStr $0 HKLM "SOFTWARE\Microsoft\Windows NT\CurrentVersion" "CurrentBuildNumber"
  ${If} $0 < 19041
    MessageBox MB_ICONSTOP "Windows 10 version 2004 or later is required."
    Abort
  ${EndIf}
  ReadRegStr $0 HKCU "${RUN}" "${APP}"
  ${If} $0 != ""
    !insertmacro SelectSection ${Startup}
  ${EndIf}
FunctionEnd

Function un.onInit
  !insertmacro CheckClosed
FunctionEnd

Section "Uninstall"
  ReadRegStr $0 HKCU "${RUN}" "${APP}"
  ${If} $0 == '"$INSTDIR\LightStudio.exe" --tray'
    DeleteRegValue HKCU "${RUN}" "${APP}"
  ${EndIf}
  Delete "$SMPROGRAMS\LightStudio.lnk"
  DeleteRegKey HKCU "${UNKEY}"
  Delete "$INSTDIR\LightStudio.exe"
  Delete "$INSTDIR\node.exe"
  Delete "$INSTDIR\README.txt"
  Delete "$INSTDIR\Mesh\crypto.mts"
  Delete "$INSTDIR\Mesh\effects.mts"
  Delete "$INSTDIR\Mesh\packets.mts"
  Delete "$INSTDIR\Mesh\telink.mts"
  Delete "$INSTDIR\Mesh\link.mjs"
  Delete "$INSTDIR\Mesh\controller.mjs"
  Delete "$INSTDIR\Mesh\transfer.mjs"
  Delete "$INSTDIR\Mesh\pairing.mjs"
  Delete "$INSTDIR\Mesh\discovery.mjs"
  Delete "$INSTDIR\Mesh\LICENSE"
  Delete "$INSTDIR\Mesh\Node-LICENSE"
  RMDir "$INSTDIR\Mesh"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
