# Discard only disposable QA profiles and superseded, manifest-backed Windows runtime copies.
# No arguments = dry run. Reports, captured frames, baselines, installers and running copies stay intact.
[CmdletBinding()]
param([switch]$Execute, [ValidateRange(0, 1440)][int]$MinimumAgeMinutes = 5)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 required' }
$root = (Get-Item -LiteralPath (Split-Path $PSScriptRoot -Parent)).FullName
$qa = Join-Path $root 'qa\material\artifacts'
$runtime = Join-Path $root 'releases\windows\runtime'
$pin = 'bundle-eef7f60599fed7cb'
$kept = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$null = $kept.Add($pin)
function Protect-LxRuntime([string]$Path) {
  if ($Path -match '(?i)(bundle-[0-9a-f]{16})[\\/]') { $null = $kept.Add($Matches[1]) }
}
$active = (Get-Content -LiteralPath (Join-Path $runtime 'current.json') -Raw | ConvertFrom-Json).entry
if ($active -notmatch '^bundle-[0-9a-f]{16}[\\/]LxMine\.exe$' -or !(Test-Path -LiteralPath (Join-Path $runtime $active))) {throw 'Missing current runtime'}
Protect-LxRuntime $active
$lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'LxMine.lnk'
if (Test-Path -LiteralPath $lnk) { Protect-LxRuntime ((New-Object -ComObject WScript.Shell).CreateShortcut($lnk).TargetPath) }
$processes = Get-CimInstance Win32_Process -Filter "Name='LxMine.exe' OR Name='electron.exe'"
foreach ($process in $processes) {
  if (!$process.ExecutablePath -and $process.Name -eq 'LxMine.exe') { throw 'Unknown running LxMine path' }
  Protect-LxRuntime $process.ExecutablePath
  if ($process.CommandLine -match 'profile-\d{13}' -or ($process.Name -eq 'electron.exe' -and $process.ExecutablePath -eq (Join-Path $root 'apps\desktop\node_modules\electron\dist\electron.exe'))) { throw 'QA is running. Retry when it has finished.' }
}
$tracked = @(git -C $root ls-files -- qa/material/artifacts releases/windows/runtime)
if ($LASTEXITCODE -ne 0) { throw 'Cannot verify tracked files' }
$targets = [Collections.Generic.List[IO.DirectoryInfo]]::new()
$allowed = @('motion\optics','motion\app','motion\resize','stage-power','control-press','player-visibility','stage-background','dock-20261019')
$cutoff = [datetime]::UtcNow.AddMinutes(-$MinimumAgeMinutes)
foreach ($group in $allowed) {
  $path = Join-Path $qa $group
  if (!(Test-Path -LiteralPath $path)) {continue}
  foreach ($dir in (Get-ChildItem -LiteralPath $path -Directory -Force -Filter 'profile-*')) {
    if ($dir.Name -notmatch '^profile-\d{13}$' -or $dir.LastWriteTimeUtc -gt $cutoff) {continue}
    if (!(Test-Path -LiteralPath (Join-Path $dir.FullName 'startup-state.json') -PathType Leaf)) {continue}
    $extra = Get-ChildItem -LiteralPath $dir.FullName -Force | Where-Object Name -notin @('cache','startup-state.json','lansync-device.json','login-easter-egg.json','.qishui-qr-login.json','lxmine-downloads.json')
    if (!$extra) { $targets.Add($dir) }
  }
}
foreach ($dir in (Get-ChildItem -LiteralPath $runtime -Directory -Filter 'bundle-*')) {
  if ($dir.Name -notmatch '^bundle-[0-9a-f]{16}$' -or $kept.Contains($dir.Name)) { continue }
  $manifest = Join-Path $dir.FullName 'runtime-manifest.json'
  if (!(Test-Path -LiteralPath $manifest -PathType Leaf) -or !(Test-Path -LiteralPath (Join-Path $dir.FullName 'LxMine.exe'))) { continue }
  $json = [IO.File]::ReadAllText($manifest).Trim()
  $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($json)))
  if ($dir.Name -ne ('bundle-' + $digest.Substring(0,16))) {continue}
  $targets.Add($dir)
}
$bytes = 0L
$count = 0
$bundles = 0
foreach ($dir in $targets) {
  $abs = (Resolve-Path -LiteralPath $dir.FullName).Path
  $rel = [IO.Path]::GetRelativePath($root,$abs)
  $isRuntime = $rel -match '^releases\\windows\\runtime\\bundle-[0-9a-f]{16}$'
  if ($abs -ne $dir.FullName -or $kept.Contains($dir.Name) -or (!$isRuntime -and $rel -notmatch '^qa\\material\\artifacts\\(motion\\(optics|app|resize)|stage-power|control-press|player-visibility|stage-background|dock-20261019)\\profile-\d{13}$')) {throw "Unexpected target $abs"}
  for ($p = $dir; $p.FullName -ne $root; $p = $p.Parent) {
    if (!$p.Parent -or ($p.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw "Unsafe path $abs"}
  }
  if ($tracked -like ($rel.Replace('\','/')+'/*')) {throw "Tracked data in $abs"}
  $size = 0L
  if ($isRuntime) {
    $expected = @{'runtime-manifest.json'=-1; '.lxmine-installed-asset.json'=-1}
    foreach ($entry in ([IO.File]::ReadAllText((Join-Path $abs 'runtime-manifest.json')) | ConvertFrom-Json)) {
      $expected[$entry.path.Replace('/','\')] = $entry.size
    }
  }
  $valid = $true
  $todo = [Collections.Generic.Stack[IO.DirectoryInfo]]::new()
  $todo.Push($dir)
  while ($todo.Count -gt 0 -and $valid) {
    foreach ($item in $todo.Pop().EnumerateFileSystemInfos()) {
      if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { $valid = $false;break }
      if ($item -is [IO.DirectoryInfo]) { $todo.Push($item); continue }
      if ($isRuntime) {
        $key = [IO.Path]::GetRelativePath($abs,$item.FullName)
        if (!$expected.ContainsKey($key) -or ($expected[$key] -ge 0 -and $expected[$key] -ne $item.Length)) { $valid = $false; break }
      }
      $size += $item.Length
    }
  }
  if (!$valid) { Write-Warning "Skipping unrecognized contents in $rel";continue }
  if ($Execute) {
    if ($isRuntime) {
      $current = (Get-Content -LiteralPath (Join-Path $runtime 'current.json') -Raw | ConvertFrom-Json).entry
      if ($current -ne $active) {throw 'Current runtime changed'}
      if (Get-Process -Name LxMine -ErrorAction SilentlyContinue | Where-Object { !$_.Path -or $_.Path.StartsWith($abs+'\',[StringComparison]::OrdinalIgnoreCase) }) {continue}
    }
    Remove-Item -LiteralPath $abs -Recurse -Force
  }
  $bytes += $size
  $count++
  if ($isRuntime) { $bundles++ }
}
[pscustomobject]@{Executed=[bool]$Execute; Profiles=$count-$bundles; Runtimes=$bundles; GB=[math]::Round($bytes/1e9,3); Protected=($kept -join ',')}
