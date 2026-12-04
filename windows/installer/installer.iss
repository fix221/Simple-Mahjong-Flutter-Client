; 麻将 Windows 安装包（Inno Setup 6）
; 由 build_exe.ps1 传入 /DMyAppVersion=<版本> /DSourceDir=<Release 目录>
; 手动编译: iscc /DMyAppVersion=3.2.0 /DSourceDir="build\windows\x64\runner\Release" installer.iss

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

[Setup]
; 与旧 MSI 使用同一 GUID，升级/卸载可正确识别。
AppId={{F0E1D2C3-B4A5-4968-8778-99AABBCCDDEE}
AppName=麻将
AppVersion={#MyAppVersion}
AppVerName=麻将 {#MyAppVersion}
AppPublisher=Simple Mahjong
DefaultDirName={autopf}\Mahjong
DefaultGroupName=麻将
DisableProgramGroupPage=yes
OutputDir=..\..\build\windows\installer
OutputBaseFilename=mahjong_client-{#MyAppVersion}-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayName=麻将
UninstallDisplayIcon={app}\mahjong_client.exe
CloseApplications=yes

[Languages]
; 优先使用 Inno Setup 自带的中文语言文件；CI 上的 choco 精简版没有这个文件，
; 此时回退到仓库内置的副本（build_exe.ps1 也会尝试复制到 Inno 目录）。
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl,{#SourcePath}\ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\麻将"; Filename: "{app}\mahjong_client.exe"
Name: "{autodesktop}\麻将"; Filename: "{app}\mahjong_client.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\mahjong_client.exe"; Description: "{cm:LaunchProgram,麻将}"; Flags: nowait postinstall skipifsilent
