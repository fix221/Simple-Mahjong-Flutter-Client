# 构建 Windows 安装包 (EXE)
# 用法: powershell -ExecutionPolicy Bypass -File windows\installer\build_exe.ps1
#
# 依赖:
#   - flutter 在 PATH 中 (或通过 -Flutter 指定 flutter.bat 路径)
#   - Inno Setup 6: choco install innosetup -y
#                   (或 winget install JRSoftware.InnoSetup)
param(
    [string]$Flutter = "flutter",
    [string]$Configuration = "Release"
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$release = Join-Path $root "build\windows\x64\runner\Release"
$outDir = Join-Path $root "build\windows\installer"

# 读取 pubspec 版本 (如 3.2.0+5 -> 3.2.0)
$pubspec = Get-Content (Join-Path $root "pubspec.yaml")
$verLine = $pubspec | Where-Object { $_ -match "^\s*version:\s*" } | Select-Object -First 1
$version = ($verLine -replace ".*version:\s*", "").Split("+")[0].Trim()
if ([string]::IsNullOrWhiteSpace($version)) { $version = "1.0.0" }

Write-Host "==> flutter build windows --$($Configuration.ToLower())"
& $Flutter build windows "--$($Configuration.ToLower())"
if ($LASTEXITCODE -ne 0) { throw "flutter build failed" }

# 定位 Inno Setup 编译器 (iscc)
$iscc = (Get-Command iscc -ErrorAction SilentlyContinue).Source
if (-not $iscc) {
    $candidates = @()
    if (${env:ProgramFiles(x86)}) {
        $candidates += (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 6\ISCC.exe")
    }
    if ($env:ProgramFiles) {
        $candidates += (Join-Path $env:ProgramFiles "Inno Setup 6\ISCC.exe")
    }
    if ($env:LOCALAPPDATA) {
        $candidates += (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe")
    }
    $iscc = $candidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}
if (-not $iscc) {
    throw "未找到 Inno Setup。请先运行: choco install innosetup -y"
}

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

# choco 版 Inno Setup 在 CI 上不定带中文语言文件；缺失时从仓库内置副本
# 复制到同一个相对位置，installer.iss 的 compiler: 路径才能解析。
# 注意：复制失败（例如 x86 目录无写权限）不能让安装包构建中断，
# 因为 installer.iss 里还配置了仓库内路径作为回退。
$islSrc = Join-Path $PSScriptRoot "ChineseSimplified.isl"
if (Test-Path $islSrc) {
    $isccDir = Split-Path $iscc -Parent
    foreach ($langDir in @(
            (Join-Path $isccDir "Languages"),
            (Join-Path $isccDir "Languages\Unofficial"))) {
        $islDst = Join-Path $langDir "ChineseSimplified.isl"
        if (Test-Path $islDst) { continue }
        try {
            New-Item -ItemType Directory -Force -Path $langDir | Out-Null
            Copy-Item $islSrc $islDst -Force
            Write-Host "==> 已安装中文语言文件: $islDst"
        } catch {
            Write-Warning "无法写入 $islDst，改用仓库内语言文件回退: $($_.Exception.Message)"
        }
    }
} else {
    Write-Warning "未找到内置的 ChineseSimplified.isl，installer.iss 将回退到仓库内路径"
}

Write-Host "==> iscc (version $version)"
& $iscc "/DMyAppVersion=$version" "/DSourceDir=$release" (Join-Path $PSScriptRoot "installer.iss")
if ($LASTEXITCODE -ne 0) { throw "inno setup build failed" }

$exe = Join-Path $outDir "mahjong_client-$version-setup.exe"

# 便携版 zip：解压即用，免安装（内含 exe + DLL + data）。
$portableDir = Join-Path $root "build\windows\portable"
$stage = Join-Path $portableDir "mahjong_client-$version"
$zip = Join-Path $outDir "mahjong_client-$version-windows-x64.zip"
Write-Host "==> 打包便携版 zip"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Copy-Item -Path (Join-Path $release "*") -Destination $stage -Recurse -Force
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path $stage -DestinationPath $zip -CompressionLevel Optimal

Write-Host "`n完成:"
Write-Host "  安装包: $exe"
Write-Host "  便携版: $zip"
