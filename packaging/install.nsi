; 韵（rhyme-windows）安装程序，由 scripts/build.ps1 调用。
; 不使用小狼毫自带的 output/install.nsi：它会删除 HKLM\SOFTWARE\Rime，并覆盖原版的启动项和卸载项。
Unicode true
ManifestDPIAware true
RequestExecutionLevel admin
SetCompressor /SOLID lzma

!include FileFunc.nsh
!include LogicLib.nsh
!include MUI2.nsh
!include x64.nsh
!include WinVer.nsh

!define NAME "韵"
!define KEY "Software\rime-windows"
!define UNINSTALL "Software\Microsoft\Windows\CurrentVersion\Uninstall\rime-windows"
!define TIP "Software\Microsoft\CTF\TIP\{A67B0BA5-D9FD-409B-953A-4F0CA576EDE9}"
!define RUN "Software\Microsoft\Windows\CurrentVersion\Run"

Name "${NAME}"
OutFile "${OUTPUT}"
InstallDir "$PROGRAMFILES64\rime-windows"
ShowInstDetails nevershow
ShowUninstDetails nevershow
VIProductVersion "${VERSION}.0"
VIAddVersionKey /LANG=2052 "ProductName" "${NAME}"
VIAddVersionKey /LANG=2052 "FileDescription" "${NAME}安装程序"
VIAddVersionKey /LANG=2052 "FileVersion" "${VERSION}"
VIAddVersionKey /LANG=2052 "ProductVersion" "${VERSION}"
VIAddVersionKey /LANG=2052 "LegalCopyright" "GPL-3.0"

!define MUI_ICON "${WEASEL}\resource\rhyme.ico"
!define MUI_UNICON "${WEASEL}\resource\rhyme.ico"
!insertmacro MUI_PAGE_LICENSE "${WEASEL}\LICENSE.txt"
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_TEXT "已打开的程序需要重新启动，才能使用新安装的版本。$\r$\n$\r$\n按 Win + 空格 切换到“${NAME}”。"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"

Function .onInit
  ${IfNot} ${IsNativeAMD64}
  ${OrIfNot} ${AtLeastBuild} 22000
    MessageBox MB_ICONSTOP|MB_OK "只支持 64 位（x64）的 Windows 11。" /SD IDOK
    SetErrorLevel 2
    Abort
  ${EndIf}
  ; 安装目录固定，升级时直接覆盖。
  StrCpy $INSTDIR "$PROGRAMFILES64\rime-windows"
FunctionEnd

Section
  SetShellVarContext all
  ${If} ${FileExists} "$INSTDIR\RimeWindowsServer.exe"
    ExecWait '"$INSTDIR\RimeWindowsServer.exe" /quit'
    Sleep 800
  ${EndIf}

  ; 设置程序正在运行时无法覆盖。
  nsExec::Exec 'taskkill /IM RimeWindowsSettings.exe'
  Sleep 300
  nsExec::Exec 'taskkill /F /IM RimeWindowsSettings.exe'

  SetOverwrite on
  SetOutPath "$INSTDIR"
  ; DLL 由安装工具复制到系统目录并改名，正在使用的旧文件会移开，重启后删除。
  File "${WEASEL}\output\weasel.dll"
  File "${WEASEL}\output\weaselx64.dll"
  File "${WEASEL}\output\rime.dll"
  File "/oname=RimeWindowsServer.exe" "${WEASEL}\output\WeaselServer.exe"
  File "/oname=RimeWindowsDeployer.exe" "${WEASEL}\output\WeaselDeployer.exe"
  File "/oname=RimeWindowsSetup.exe" "${WEASEL}\output\WeaselSetup.exe"
  File "/oname=RimeWindowsSettings.exe" "${SETTINGS}"
  File "THIRD_PARTY_NOTICES.txt"
  File "${WEASEL}\WeaselSetup\WeaselLanguageProfile.ps1"
  File "${WEASEL}\output\start_service.bat"
  File "${WEASEL}\output\stop_service.bat"
  File "${WEASEL}\LICENSE.txt"

  ; 随包的万象。设置程序更新后改用用户目录中的版本。
  RMDir /r "$INSTDIR\data"
  SetOutPath "$INSTDIR\data"
  File /r "${WANXIANG}\*.*"
  File /r "${RESOURCES}\*.*"
  File /r "${PLUGINS}\*.*"
  SetOutPath "$INSTDIR"

  ExecWait '"$INSTDIR\RimeWindowsSetup.exe" /s' $0
  ${If} $0 <> 0
    DetailPrint "注册输入法失败：$0"
    MessageBox MB_ICONSTOP|MB_OK "注册输入法失败。" /SD IDOK
    SetErrorLevel 3
    Abort
  ${EndIf}

  SetRegView 64
  WriteRegStr HKLM "${UNINSTALL}" "DisplayName" "${NAME}"
  WriteRegStr HKLM "${UNINSTALL}" "DisplayIcon" '"$INSTDIR\RimeWindowsServer.exe"'
  WriteRegStr HKLM "${UNINSTALL}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKLM "${UNINSTALL}" "Publisher" "Rhyme-IME"
  WriteRegStr HKLM "${UNINSTALL}" "URLInfoAbout" "https://github.com/Rhyme-IME/rhyme-windows"
  WriteRegStr HKLM "${UNINSTALL}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKLM "${UNINSTALL}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  WriteRegDWORD HKLM "${UNINSTALL}" "NoModify" 1
  WriteRegDWORD HKLM "${UNINSTALL}" "NoRepair" 1
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  WriteRegDWORD HKLM "${UNINSTALL}" "EstimatedSize" $0
  WriteRegStr HKLM "${RUN}" "RimeWindowsServer" '"$INSTDIR\RimeWindowsServer.exe"'
  SetRegView 32
  WriteUninstaller "$INSTDIR\uninstall.exe"

  ; 改名前的快捷方式。
  Delete "$SMPROGRAMS\万象拼音设置.lnk"
  CreateShortcut "$SMPROGRAMS\${NAME}设置.lnk" "$INSTDIR\RimeWindowsSettings.exe"

  DetailPrint "正在部署万象，约需几秒"
  ExecWait '"$INSTDIR\RimeWindowsDeployer.exe" /deploy'
  Exec '"$INSTDIR\RimeWindowsServer.exe"'
SectionEnd

Section "Uninstall"
  SetShellVarContext all
  nsExec::Exec 'taskkill /F /IM RimeWindowsSettings.exe'
  ExecWait '"$INSTDIR\RimeWindowsServer.exe" /quit'
  ExecWait '"$INSTDIR\RimeWindowsSetup.exe" /u'
  Delete "$SMPROGRAMS\${NAME}设置.lnk"
  SetRegView 64
  DeleteRegKey HKLM "${UNINSTALL}"
  DeleteRegValue HKLM "${RUN}" "RimeWindowsServer"
  ; 小狼毫注销时写错了这个路径，删不掉，所以在这里删除。两个视图都要删。
  DeleteRegKey HKLM "${TIP}"
  SetRegView 32
  DeleteRegKey HKLM "${TIP}"
  DeleteRegKey HKLM "${KEY}"
  ; 用户目录中的词频和设置保留。
  SetOutPath "$TEMP"
  RMDir /r "$INSTDIR\data"
  Delete "$INSTDIR\*.*"
  RMDir "$INSTDIR"
SectionEnd
