<#
.SYNOPSIS
  One-shot post-root setup for the HY300 Ultra (Allwinner H726): re-applies the whole
  customization after a (re)flash, so a freshly rooted device ends up ready to use.

.DESCRIPTION
  Steps (each can be skipped with -Skip <name>):
    debloat  - disable the BadBox family + bloat for user 0 (reversible, see restore-projector.ps1)
    launcher - install the custom launcher (-LauncherApk) and the Hub app (-HubApk), set HOME
    module   - build wifilock.jar from HoldWifiLock.java, pack + install the hy300tweaks Magisk module
    labels   - device name, timezone, auto-keystone flag, hide the OTA rows (keeps .bak files)
    apps     - download + install SmartTube, Material Files, Aurora Store, PhairPlay (official sources)
    theme    - push assets/theme/config.json (+ optional wallpapers) to the launcher
    logo     - render assets/logo.png into the boot logo + boot animation and install both
    reboot   - reboot, wait for boot, run the verification

  Requirements: a rooted device on adb (Magisk, Superuser access = "Apps and ADB"),
  Windows PowerShell 5.1+. The module step also needs a JDK (javac) and the Android SDK
  (build-tools d8 + a platform android.jar) to build wifilock.jar; without them the module is
  installed without the Wi-Fi lock.

  Still manual on the device afterwards: Wi-Fi password, keystone calibration (logo upright,
  ProjectActivity mode, InitAngleActivity OK), Private DNS, grant root to the Hub on first use.
  See docs/05-post-root.md and docs/03-keystone-display.md.

.EXAMPLE
  .\scripts\setup-all.ps1 -LauncherApk C:\path\app-release.apk -WallpaperDir C:\path\cleanyourtv\themes\nature-calm\wallpapers
.EXAMPLE
  .\scripts\setup-all.ps1 -Skip logo,apps -DeviceName "My Projector" -TimeZone Asia/Ho_Chi_Minh
#>
param(
  [string]$LauncherApk = "",
  [string]$HubApk = "",
  [string]$WallpaperDir = "",
  [string]$Logo = "",
  [string]$DeviceName = "HY300 Ultra Pro Max",
  [string]$TimeZone = "Europe/Budapest",
  [string[]]$Skip = @(),
  [string]$Adb = ""
)

$ErrorActionPreference = 'Stop'
# `powershell -File setup-all.ps1 -Skip a,b` passes "a,b" as ONE string; split it here.
$Skip = @($Skip | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem, System.Drawing

$Repo = Split-Path -Parent $PSScriptRoot
if (-not $HubApk) { $HubApk = Join-Path $Repo "hub-app\app\build\outputs\apk\debug\app-debug.apk" }
if (-not $Logo)   { $Logo   = Join-Path $Repo "assets\logo.png" }
$Work = Join-Path $env:TEMP "hy300-setup"
New-Item -ItemType Directory -Force $Work | Out-Null
$Remote = "/data/local/tmp/hy300-setup"

function Step($name) { -not ($Skip -contains $name) }
function Say($msg)  { Write-Host "`n=== $msg" -ForegroundColor Cyan }
function Warn($msg) { Write-Host "  ! $msg" -ForegroundColor Yellow }

# ---------- adb ----------
if (-not $Adb) {
  $sdkAdb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
  if (Test-Path $sdkAdb) { $Adb = $sdkAdb } else { $Adb = "adb" }
}
function A { & $Adb @args; if ($LASTEXITCODE -ne 0) { throw "adb $($args -join ' ') failed" } }
function Sh([string]$cmd) { & $Adb shell $cmd }
function Su([string]$cmd) { & $Adb shell su -c $cmd }

# Push a device script with LF line endings (a CRLF checkout would break /system/bin/sh)
function PushScript([string]$name) {
  $src = Join-Path $PSScriptRoot "device\$name"
  $tmp = Join-Path $Work $name
  $txt = [IO.File]::ReadAllText($src) -replace "`r`n", "`n"
  [IO.File]::WriteAllText($tmp, $txt, (New-Object Text.UTF8Encoding $false))
  A push $tmp "$Remote/$name" | Out-Null
}

# Minimal STORED (method 0) zip writer. .NET's CompressionLevel.NoCompression still writes
# method 8 (deflate), which Android's bootanimation rejects; it requires real STORED entries.
Add-Type -TypeDefinition @"
using System; using System.IO; using System.Text;
public static class StoredZip {
  static uint[] T = MakeTable();
  static uint[] MakeTable() { var t = new uint[256]; for (uint n = 0; n < 256; n++) { uint c = n; for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1; t[n] = c; } return t; }
  static uint Crc(byte[] b) { uint c = 0xFFFFFFFFu; foreach (byte x in b) c = T[(c ^ x) & 0xFF] ^ (c >> 8); return c ^ 0xFFFFFFFFu; }
  public static void Write(string path, string[] names, string[] files) {
    using (var fs = new FileStream(path, FileMode.Create)) using (var w = new BinaryWriter(fs)) {
      var cd = new MemoryStream(); var c = new BinaryWriter(cd);
      for (int i = 0; i < names.Length; i++) {
        byte[] data = File.ReadAllBytes(files[i]); byte[] n = Encoding.ASCII.GetBytes(names[i]);
        uint crc = Crc(data); uint off = (uint)fs.Position;
        w.Write(0x04034b50u); w.Write((ushort)10); w.Write((ushort)0); w.Write((ushort)0); w.Write(0u);
        w.Write(crc); w.Write((uint)data.Length); w.Write((uint)data.Length); w.Write((ushort)n.Length); w.Write((ushort)0);
        w.Write(n); w.Write(data);
        c.Write(0x02014b50u); c.Write((ushort)10); c.Write((ushort)10); c.Write((ushort)0); c.Write((ushort)0); c.Write(0u);
        c.Write(crc); c.Write((uint)data.Length); c.Write((uint)data.Length); c.Write((ushort)n.Length);
        c.Write((ushort)0); c.Write((ushort)0); c.Write((ushort)0); c.Write((ushort)0); c.Write(0u); c.Write(off); c.Write(n);
      }
      uint cdOff = (uint)fs.Position; byte[] cdb = cd.ToArray(); w.Write(cdb);
      w.Write(0x06054b50u); w.Write((ushort)0); w.Write((ushort)0); w.Write((ushort)names.Length); w.Write((ushort)names.Length);
      w.Write((uint)cdb.Length); w.Write(cdOff); w.Write((ushort)0);
    }
  }
}
"@

# Build a zip with explicit forward-slash entry names. $entries: ordered map entryName -> source file.
# -Store writes real STORED entries (needed for bootanimation.zip).
function New-Zip([string]$path, [System.Collections.IDictionary]$entries, [switch]$Store) {
  if (Test-Path $path) { Remove-Item $path -Force }
  if ($Store) {
    [StoredZip]::Write($path, [string[]]@($entries.Keys), [string[]]@($entries.Values))
    return
  }
  $zip = [IO.Compression.ZipFile]::Open($path, [IO.Compression.ZipArchiveMode]::Create)
  try {
    foreach ($k in $entries.Keys) {
      [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $entries[$k], $k, [IO.Compression.CompressionLevel]::Optimal) | Out-Null
    }
  } finally { $zip.Dispose() }
}

function Get-GitHubAsset([string]$repo, [scriptblock]$match) {
  $h = @{ 'User-Agent' = 'hy300-setup' }
  $rels = Invoke-RestMethod -Headers $h "https://api.github.com/repos/$repo/releases?per_page=10"
  foreach ($r in $rels) {
    $a = $r.assets | Where-Object $match | Select-Object -First 1
    if ($a) { return @{ Tag = $r.tag_name; Name = $a.name; Url = $a.browser_download_url } }
  }
  throw "no matching asset in $repo releases"
}

function Get-File([string]$url, [string]$out) {
  Invoke-WebRequest -Headers @{ 'User-Agent' = 'hy300-setup' } -UseBasicParsing $url -OutFile $out
}

# ---------- preflight ----------
Say "Preflight"
# PowerShell 5.1 turns redirected native stderr into a terminating error under 'Stop'
$ErrorActionPreference = 'Continue'
$dev = (& $Adb get-state 2>$null)
$ErrorActionPreference = 'Stop'
if ("$dev".Trim() -ne "device") { throw "No device on adb. Connect the projector (USB A-A or wireless debugging) and retry." }
$id = Su "id"
if ("$id" -notmatch "uid=0") { throw "Root is not available over adb (got: $id). In Magisk set Superuser access to 'Apps and ADB' and grant Shell." }
Write-Host "  device ok, root ok, slot $((Sh 'getprop ro.boot.slot_suffix').Trim())"
Sh "rm -rf $Remote; mkdir -p $Remote" | Out-Null

# ---------- debloat ----------
if (Step "debloat") {
  Say "Debloat (BadBox + bloat, reversible)"
  PushScript "debloat.sh"
  Su "sh $Remote/debloat.sh"
}

# ---------- launcher + hub ----------
if (Step "launcher") {
  Say "Launcher + Hub"
  if ($LauncherApk -and (Test-Path $LauncherApk)) {
    A install -r $LauncherApk
    Sh "cmd package set-home-activity com.gathin.tvhome/.MainActivity" | Out-Null
  } else {
    Warn "launcher skipped: pass -LauncherApk (build it per launcher-mods/README.md)"
  }
  if (Test-Path $HubApk) {
    A install -r -g $HubApk
  } else {
    Warn "Hub skipped: build it first (cd hub-app; sh ./gradlew assembleDebug) or pass -HubApk"
  }
}

# ---------- magisk module ----------
if (Step "module") {
  Say "Magisk module hy300tweaks"
  $mod = Join-Path $Work "module"
  Remove-Item $mod -Recurse -Force -ErrorAction SilentlyContinue
  New-Item -ItemType Directory -Force "$mod\cls", "$mod\dex" | Out-Null
  $entries = [ordered]@{}

  # wifilock.jar = dex of scripts/HoldWifiLock.java
  $jar = $null
  try {
    $javac = $null
    if ($env:JAVA_HOME -and (Test-Path "$env:JAVA_HOME\bin\javac.exe")) { $javac = "$env:JAVA_HOME\bin\javac.exe" }
    elseif (Get-Command javac -ErrorAction SilentlyContinue) { $javac = (Get-Command javac).Source }
    $sdk = Join-Path $env:LOCALAPPDATA "Android\Sdk"
    $d8  = Get-ChildItem "$sdk\build-tools\*\lib\d8.jar" -ErrorAction SilentlyContinue | Sort-Object FullName | Select-Object -Last 1
    $plat = Get-ChildItem "$sdk\platforms\android-*\android.jar" -ErrorAction SilentlyContinue | Sort-Object FullName | Select-Object -Last 1
    if (-not ($javac -and $d8 -and $plat)) { throw "JDK or Android SDK (build-tools d8, platform android.jar) not found" }
    $java = Join-Path (Split-Path $javac) "java.exe"
    $ErrorActionPreference = 'Continue'
    & $javac --release 11 -nowarn -cp $plat.FullName -d "$mod\cls" (Join-Path $PSScriptRoot "HoldWifiLock.java") 2>$null
    $classes = @(Get-ChildItem "$mod\cls" -Filter *.class | ForEach-Object FullName)
    & $java -cp $d8.FullName com.android.tools.r8.D8 --min-api 30 --lib $plat.FullName --output "$mod\dex" $classes
    $ErrorActionPreference = 'Stop'
    if (-not (Test-Path "$mod\dex\classes.dex")) { throw "d8 produced no classes.dex" }
    $jar = Join-Path $mod "wifilock.jar"
    New-Zip $jar @{ "classes.dex" = "$mod\dex\classes.dex" }
    Write-Host "  wifilock.jar built"
  } catch {
    $ErrorActionPreference = 'Stop'
    Warn "wifilock.jar not built ($($_.Exception.Message)); the module installs without the Wi-Fi lock"
  }

  $utf8 = New-Object Text.UTF8Encoding $false
  foreach ($f in 'module.prop', 'service.sh') {
    $t = [IO.File]::ReadAllText((Join-Path $Repo "magisk-module\hy300tweaks\$f")) -replace "`r`n", "`n"
    [IO.File]::WriteAllText("$mod\$f", $t, $utf8)
    $entries[$f] = "$mod\$f"
  }
  [IO.File]::WriteAllText("$mod\update-binary", "#!/sbin/sh`n#MAGISK`n", $utf8)
  [IO.File]::WriteAllText("$mod\updater-script", "#MAGISK`n", $utf8)
  $entries["META-INF/com/google/android/update-binary"] = "$mod\update-binary"
  $entries["META-INF/com/google/android/updater-script"] = "$mod\updater-script"
  if ($jar) { $entries["wifilock.jar"] = $jar }
  $zip = Join-Path $Work "hy300tweaks.zip"
  New-Zip $zip $entries
  A push $zip "$Remote/hy300tweaks.zip" | Out-Null
  # /data/adb is only writable through the Magisk daemon on this device, not su -c
  Su "magisk --install-module $Remote/hy300tweaks.zip"
}

# ---------- labels / timezone ----------
if (Step "labels") {
  Say "Labels, timezone, OTA rows"
  PushScript "labels.sh"
  # Values go through a file: quoting a name with spaces through adb shell + su -c is unreliable
  if ($DeviceName -match "[`"'`$\\/&|;]") { throw "-DeviceName must not contain quotes, `$, \, /, &, | or ;" }
  $conf = Join-Path $Work "labels.conf"
  [IO.File]::WriteAllText($conf, "NAME='$DeviceName'`nTZ_ID='$TimeZone'`n", (New-Object Text.UTF8Encoding $false))
  A push $conf "$Remote/labels.conf" | Out-Null
  Su "sh $Remote/labels.sh $Remote/labels.conf"
}

# ---------- apps ----------
if (Step "apps") {
  Say "Apps (official sources, armeabi-v7a)"
  $apk = Join-Path $Work "apks"
  New-Item -ItemType Directory -Force $apk | Out-Null
  $list = @(
    @{ Name = "SmartTube";      Repo = "yuliskov/SmartTube";   Match = { $_.name -match 'stable' -and $_.name -match 'armeabi-v7a' -and $_.name -like '*.apk' } },
    @{ Name = "Material Files"; Repo = "zhanghai/MaterialFiles"; Match = { $_.name -like '*.apk' } },
    @{ Name = "PhairPlay";      Repo = "mazer666/PhairPlay";   Match = { $_.name -like '*GoogleTV.apk' } }
  )
  foreach ($x in $list) {
    try {
      $a = Get-GitHubAsset $x.Repo $x.Match
      $out = Join-Path $apk $a.Name
      Get-File $a.Url $out
      Write-Host "  $($x.Name) $($a.Tag)"
      A install -r $out
    } catch { Warn "$($x.Name): $($_.Exception.Message)" }
  }
  try {
    $p = Invoke-RestMethod -Headers @{ 'User-Agent' = 'hy300-setup' } "https://f-droid.org/api/v1/packages/com.aurora.store"
    $out = Join-Path $apk "com.aurora.store_$($p.suggestedVersionCode).apk"
    Get-File "https://f-droid.org/repo/com.aurora.store_$($p.suggestedVersionCode).apk" $out
    Write-Host "  Aurora Store vc $($p.suggestedVersionCode)"
    A install -r $out
  } catch { Warn "Aurora Store: $($_.Exception.Message)" }
}

# ---------- launcher theme ----------
if (Step "theme") {
  Say "Launcher theme"
  $installed = Sh "pm list packages com.gathin.tvhome"
  if ("$installed" -notmatch "com.gathin.tvhome") {
    Warn "launcher not installed, theme skipped"
  } else {
    Sh "mkdir -p $Remote/theme/wallpapers" | Out-Null
    A push (Join-Path $Repo "assets\theme\config.json") "$Remote/theme/config.json" | Out-Null
    if ($WallpaperDir -and (Test-Path $WallpaperDir)) {
      Get-ChildItem $WallpaperDir -Filter *.jpg | ForEach-Object { A push $_.FullName "$Remote/theme/wallpapers/" | Out-Null }
    } else {
      Warn "no -WallpaperDir: pushing config only (e.g. cleanyourtv\themes\nature-calm\wallpapers)"
    }
    PushScript "theme-push.sh"
    Sh "sh $Remote/theme-push.sh $Remote/theme"
  }
}

# ---------- boot logo ----------
if (Step "logo") {
  Say "Boot logo + boot animation"
  $lw = Join-Path $Work "logo"
  Remove-Item $lw -Recurse -Force -ErrorAction SilentlyContinue
  New-Item -ItemType Directory -Force $lw | Out-Null
  # Cover-fit the logo onto a 1280x720 24-bit canvas (the panel resolution)
  $img = [System.Drawing.Image]::FromFile($Logo)
  $bmp = New-Object System.Drawing.Bitmap 1280, 720, ([System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.Clear([System.Drawing.Color]::Black)
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $s = [Math]::Max(1280 / $img.Width, 720 / $img.Height)
  $w = [int]($img.Width * $s); $h = [int]($img.Height * $s)
  $g.DrawImage($img, [int]((1280 - $w) / 2), [int]((720 - $h) / 2), $w, $h)
  $g.Dispose(); $img.Dispose()
  $bmp.Save("$lw\bootlogo.bmp", [System.Drawing.Imaging.ImageFormat]::Bmp)
  $bmp.Save("$lw\0000.png", [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  [IO.File]::WriteAllText("$lw\desc.txt", "1280 720 15`np 0 0 part0`n", (New-Object Text.UTF8Encoding $false))
  # The boot animation zip must be STORED (no compression)
  New-Zip "$lw\bootanimation.zip" ([ordered]@{ "desc.txt" = "$lw\desc.txt"; "part0/0000.png" = "$lw\0000.png" }) -Store
  Sh "mkdir -p $Remote/logo" | Out-Null
  A push "$lw\bootlogo.bmp" "$Remote/logo/bootlogo.bmp" | Out-Null
  A push "$lw\bootanimation.zip" "$Remote/logo/bootanimation.zip" | Out-Null
  PushScript "bootlogo.sh"
  Su "sh $Remote/bootlogo.sh $Remote/logo"
  $backup = Join-Path $Work ("bootlogo_before_{0:yyyyMMdd_HHmmss}.bmp" -f (Get-Date))
  A pull "$Remote/logo/bootlogo_before.bmp" $backup | Out-Null
  Write-Host "  previous logo backed up to $backup (on a first run this is the stock logo: keep it)"
}

# ---------- reboot + verify ----------
if (Step "reboot") {
  Say "Reboot + verify"
  A reboot
  A wait-for-device
  $i = 0
  do { Start-Sleep 3; $b = "$(Sh 'getprop sys.boot_completed')".Trim(); $i++ } until ($b -eq '1' -or $i -gt 60)
  Start-Sleep 25   # let the module's service.sh bring the launcher forward
  PushScript "verify.sh"
  & $Adb shell su -M -c "sh $Remote/verify.sh"
}

Say "Done. Still manual: Wi-Fi, keystone calibration, Private DNS, root grant for the Hub (docs/05-post-root.md)."
