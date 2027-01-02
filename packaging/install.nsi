; 韵（rhyme-windows）安装程序，由 scripts/build.ps1 调用。
; 不使用小狼毫自带的 output/install.nsi：它会删除 HKLM\SOFTWARE\Rime，并覆盖原版的启动项和卸载项。
Unicode true
ManifestDPIAware true
RequestExecutionLevel admin
SetCompressor /SOLID lzma

!include FileFunc.nsh
!include LogicLib.nsh
!include MUI2.nsh
!include TextFunc.nsh
!include x64.nsh
!include WinVer.nsh

!define NAME "韵"
!define KEY "Software\rime-windows"
!define UNINSTALL "Software\Microsoft\Windows\CurrentVersion\Uninstall\rime-windows"
!define TIP "Software\Microsoft\CTF\TIP\{A67B0BA5-D9FD-409B-953A-4F0CA576EDE9}"
!define RUN "Software\Microsoft\Windows\CurrentVersion\Run"
!define DEFAULT_DIR "$PROGRAMFILES64\rime-windows"

Var OldDir

; 删除安装位置本身，只在已经为空时成功。刚退出的进程可能还占用它，最多重试 3 秒。
!macro RemoveRoot DIR
  ${For} $R5 1 15
    ClearErrors
    RMDir "${DIR}"
    ${IfNot} ${Errors}
      ${ExitFor}
    ${EndIf}
    Sleep 200
  ${Next}
!macroend

; 按文件表删除：$R8 是文件表，$R9 是安装位置。安装位置由用户选择，其中可能有用户自己的文件，
; 所以不使用 RMDir /r 和通配符，文件夹只在已经为空时删除。文件表由 build.ps1 生成，文件夹以反斜杠结尾。
!macro RemoveFiles UN
Function ${UN}RemoveFiles
  ClearErrors
  FileOpen $R0 $R8 r
  ${If} ${Errors}
    Return
  ${EndIf}
  ; 刚退出的进程可能还占用文件，所有文件合计最多重试 5 秒。
  StrCpy $R5 25
  ${Do}
    ; 删除失败也会设置错误标志，要先清除。
    ClearErrors
    FileReadUTF16LE $R0 $R1
    ${If} ${Errors}
      ${ExitDo}
    ${EndIf}
    ${TrimNewLines} $R1 $R1
    ; 文件表可能被改动过，跳过指向安装位置以外的路径和通配符。
    StrCpy $R2 0
    ${Do}
      StrCpy $R3 $R1 1 $R2
      StrCpy $R4 $R1 2 $R2
      ${If} $R3 == ""
        ${ExitDo}
      ${ElseIf} $R3 == "*"
      ${OrIf} $R3 == "?"
      ${OrIf} $R3 == ":"
      ${OrIf} $R4 == ".."
        StrCpy $R1 ""
        ${ExitDo}
      ${EndIf}
      IntOp $R2 $R2 + 1
    ${Loop}
    ${If} $R1 != ""
      StrCpy $R3 $R1 1 -1
      ${If} $R3 == "\"
        StrCpy $R1 $R1 -1
        RMDir "$R9\$R1"
      ${Else}
        ${Do}
          ClearErrors
          Delete "$R9\$R1"
          ${IfNot} ${Errors}
          ${OrIf} $R5 = 0
            ${ExitDo}
          ${EndIf}
          IntOp $R5 $R5 - 1
          Sleep 200
        ${Loop}
      ${EndIf}
    ${EndIf}
  ${Loop}
  FileClose $R0
  Delete "$R9\files.txt"
FunctionEnd
!macroend
!insertmacro RemoveFiles ""
!insertmacro RemoveFiles "un."

Name "${NAME}"
OutFile "${OUTPUT}"
; 优先级：命令行的 /D=、已安装的位置、默认位置。注册表在 32 位视图中，由安装工具写入。
InstallDir "${DEFAULT_DIR}"
InstallDirRegKey HKLM "${KEY}" "WeaselRoot"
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
!define MUI_DIRECTORYPAGE_TEXT_TOP "选择程序的安装位置。词频和设置保存在用户目录中，不受安装位置影响。$\r$\n$\r$\n已安装时更换位置，原位置的程序文件会被删除。"
!define MUI_PAGE_CUSTOMFUNCTION_LEAVE LeaveDirectory
!insertmacro MUI_PAGE_DIRECTORY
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
  ReadRegStr $OldDir HKLM "${KEY}" "WeaselRoot"
  ; 从注册表读取的位置末尾带反斜杠，读取 $INSTDIR 时会去掉，再写回去，页面上才不显示。
  StrCpy $INSTDIR $INSTDIR
FunctionEnd

; 只能装在空文件夹或原来的位置，避免覆盖同名的文件。磁盘根目录由 NSIS 拒绝。
; 已被占用时 $0 为 1。
Function CheckDirectory
  StrCpy $0 0
  ; 更换位置后会清理原位置的 data，不能装在里面。
  ${If} $OldDir != ""
    StrLen $1 "$OldDir\data\"
    StrCpy $2 "$INSTDIR\" $1
    ${If} $2 == "$OldDir\data\"
      StrCpy $0 1
      Return
    ${EndIf}
  ${EndIf}
  ${If} $INSTDIR == "${DEFAULT_DIR}"
  ${OrIf} $INSTDIR == $OldDir
  ${OrIf} ${FileExists} "$INSTDIR\RimeWindowsServer.exe"
    Return
  ${EndIf}
  FindFirst $1 $2 "$INSTDIR\*.*"
  ${DoWhile} $2 != ""
    ${If} $2 != "."
    ${AndIf} $2 != ".."
      StrCpy $0 1
      ${ExitDo}
    ${EndIf}
    FindNext $1 $2
  ${Loop}
  FindClose $1
FunctionEnd

Function LeaveDirectory
  Call CheckDirectory
  ${If} $0 = 0
    Return
  ${EndIf}
  StrCpy $3 $INSTDIR
  StrCpy $INSTDIR "$INSTDIR\rime-windows"
  Call CheckDirectory
  ${If} $0 <> 0
    MessageBox MB_ICONEXCLAMATION|MB_OK "“$3”不能作为安装位置，需要选择空文件夹。"
  ${ElseIf} ${Cmd} `MessageBox MB_ICONINFORMATION|MB_OKCANCEL "“$3”中已有其他文件，将安装到：$\r$\n$\r$\n$INSTDIR" IDOK`
    ; 离开页面后会重新读取输入框，只改 $INSTDIR 不起作用。
    FindWindow $1 "#32770" "" $HWNDPARENT
    GetDlgItem $1 $1 1019
    SendMessage $1 ${WM_SETTEXT} 0 "STR:$INSTDIR"
    Return
  ${EndIf}
  StrCpy $INSTDIR $3
  Abort
FunctionEnd

Section
  SetShellVarContext all
  ; 静默安装不经过选择页面，在这里检查。
  Call CheckDirectory
  ${If} $0 <> 0
    DetailPrint "安装位置不是空文件夹：$INSTDIR"
    MessageBox MB_ICONSTOP|MB_OK "安装位置不是空文件夹：$\r$\n$\r$\n$INSTDIR" /SD IDOK
    SetErrorLevel 4
    Abort
  ${EndIf}
  ClearErrors
  SetOutPath "$INSTDIR"
  ${If} ${Errors}
    DetailPrint "无法写入安装位置：$INSTDIR"
    MessageBox MB_ICONSTOP|MB_OK "无法写入安装位置：$\r$\n$\r$\n$INSTDIR" /SD IDOK
    SetErrorLevel 4
    Abort
  ${EndIf}

  ${If} $OldDir != ""
  ${AndIf} ${FileExists} "$OldDir\RimeWindowsServer.exe"
    ExecWait '"$OldDir\RimeWindowsServer.exe" /quit'
    Sleep 800
  ${ElseIf} ${FileExists} "$INSTDIR\RimeWindowsServer.exe"
    ExecWait '"$INSTDIR\RimeWindowsServer.exe" /quit'
    Sleep 800
  ${EndIf}

  ; 设置程序和后台同步正在运行时无法覆盖。
  nsExec::Exec 'taskkill /IM RimeWindowsSettings.exe'
  Sleep 300
  nsExec::Exec 'taskkill /F /IM RimeWindowsSettings.exe'
  ; 后台同步可能正在合并词库，中断是安全的，下次会重新合并。
  nsExec::Exec 'taskkill /F /IM RimeWindowsDeployer.exe'

  ; 先删除上一个版本的文件，新版本不再包含的文件才不会留下。没有文件表的旧版本直接覆盖。
  StrCpy $R8 "$INSTDIR\files.txt"
  StrCpy $R9 "$INSTDIR"
  Call RemoveFiles

  ; 要安装的文件由 build.ps1 集中到一个文件夹，并从中生成文件表。先写文件表，中断后也能清理。
  ; DLL 由安装工具复制到系统目录并改名，正在使用的旧文件会移开，重启后删除。
  ; data 是随包的万象，设置程序更新后改用用户目录中的版本。
  SetOverwrite on
  SetOutPath "$INSTDIR"
  File "/oname=files.txt" "${FILES}"
  File /r "${PACKAGE}\*.*"
  SetOutPath "$INSTDIR"
  WriteUninstaller "$INSTDIR\uninstall.exe"

  ExecWait '"$INSTDIR\RimeWindowsSetup.exe" /s' $0
  ${If} $0 <> 0
    DetailPrint "注册输入法失败：$0"
    MessageBox MB_ICONSTOP|MB_OK "注册输入法失败。" /SD IDOK
    SetErrorLevel 3
    Abort
  ${EndIf}

  ; 新位置已经注册，删除原位置的程序。同一个文件夹可以有不同的写法，
  ; 所以在新位置放一个临时文件，看原位置中有没有，不比较路径。
  ClearErrors
  GetTempFileName $1 "$INSTDIR"
  ${IfNot} ${Errors}
    ${GetFileName} $1 $2
    ${If} $OldDir != ""
    ${AndIfNot} ${FileExists} "$OldDir\$2"
    ${AndIf} ${FileExists} "$OldDir\RimeWindowsServer.exe"
      StrCpy $R8 "$OldDir\files.txt"
      ${IfNot} ${FileExists} $R8
        StrCpy $R8 "$INSTDIR\files.txt"
      ${EndIf}
      StrCpy $R9 $OldDir
      Call RemoveFiles
      !insertmacro RemoveRoot "$OldDir"
    ${EndIf}
    Delete $1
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

  ; 改名前的快捷方式。
  Delete "$SMPROGRAMS\万象拼音设置.lnk"
  CreateShortcut "$SMPROGRAMS\${NAME}设置.lnk" "$INSTDIR\RimeWindowsSettings.exe"

  ; 登录时启动后台同步。
  SetRegView 64
  WriteRegStr HKLM "${RUN}" "RimeWindowsSync" '"$INSTDIR\RimeWindowsSettings.exe" --background'
  SetRegView 32
  ; 用户目录中已有单独更新的万象时，选择较新的一份，并更新其中的样式和插件。
  nsExec::Exec '"$INSTDIR\RimeWindowsSettings.exe" --prepare'

  DetailPrint "正在部署万象，约需几秒"
  ExecWait '"$INSTDIR\RimeWindowsDeployer.exe" /deploy'
  Exec '"$INSTDIR\RimeWindowsServer.exe"'
  ; 后台同步不能继承安装程序的管理员权限，所以由资源管理器启动。
  CreateShortcut "$INSTDIR\background.lnk" "$INSTDIR\RimeWindowsSettings.exe" "--background"
  ExecWait '"$WINDIR\explorer.exe" "$INSTDIR\background.lnk"'
  Sleep 1500
  Delete "$INSTDIR\background.lnk"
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
  DeleteRegValue HKLM "${RUN}" "RimeWindowsSync"
  ; 小狼毫注销时写错了这个路径，删不掉，所以在这里删除。两个视图都要删。
  DeleteRegKey HKLM "${TIP}"
  SetRegView 32
  DeleteRegKey HKLM "${TIP}"
  DeleteRegKey HKLM "${KEY}"
  ; 用户目录中的词频和设置保留。
  ; 使用卸载程序自带的文件表，安装位置中的那份只用于升级和更换位置。
  InitPluginsDir
  SetOutPath "$PLUGINSDIR"
  File "/oname=files.txt" "${FILES}"
  SetOutPath "$TEMP"
  StrCpy $R8 "$PLUGINSDIR\files.txt"
  StrCpy $R9 "$INSTDIR"
  Call un.RemoveFiles
  !insertmacro RemoveRoot "$INSTDIR"
SectionEnd
