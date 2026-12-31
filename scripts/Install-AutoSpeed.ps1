[CmdletBinding()]
param(
    [string]$SgRawPath,
    [string]$InstallDir = "$env:LOCALAPPDATA\BU40N-Speed"
)
$ErrorActionPreference = 'Stop'
$taskName = 'BU40N-AutoSpeed'
$dest = Join-Path $InstallDir 'sg3_utils'
$installedSg = Join-Path $dest 'sg_raw.exe'
if (-not $SgRawPath -and -not (Test-Path -LiteralPath $installedSg -PathType Leaf)) {
    $downloads = Join-Path $env:USERPROFILE 'Downloads'
    $candidates = @(Get-ChildItem -LiteralPath $downloads -Recurse -File -Filter sg_raw.exe -ErrorAction SilentlyContinue)
    if ($candidates.Count -ne 1) { throw 'Provide -SgRawPath pointing to an extracted sg3_utils 1.48 sg_raw.exe.' }
    $SgRawPath = $candidates[0].FullName
}
if ($SgRawPath) {
    $source = (Resolve-Path -LiteralPath $SgRawPath).Path
    if ((Split-Path -Leaf $source) -ine 'sg_raw.exe') { throw 'Specify sg_raw.exe.' }
    $null = New-Item -ItemType Directory -Path $dest -Force
    if ($source -ine $installedSg) {
        Get-ChildItem -LiteralPath (Split-Path -Parent $source) -Force |
            Copy-Item -Destination $dest -Recurse -Force
    }
}
if (-not (Test-Path -LiteralPath $installedSg -PathType Leaf)) { throw 'sg_raw.exe not installed.' }
& $installedSg --version
if ($LASTEXITCODE -ne 0) { throw 'sg_raw.exe failed to start; check dependencies.' }
$mk = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'MakeMKV\makemkvcon64.exe'
if (-not (Test-Path -LiteralPath $mk -PathType Leaf)) {
    Write-Warning 'MakeMKV is not installed at the default path. Cold-start fallback will be unavailable.'
}
$sourceScripts = $PSScriptRoot
foreach ($name in @('Get-OpticalDriveProfile.ps1','Enable-BU40NSpeed.ps1','Enable-BU40NAudioSpeed.ps1','Watch-BU40NSpeed.ps1')) {
    $candidate = Join-Path $sourceScripts $name
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { throw "Missing script: $name" }
    $tokens = $null
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($candidate, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw "Syntax error in $name at line $($errors[0].Extent.StartLineNumber): $($errors[0].Message)" }
}
# Compile the CD helper before replacing the installed watcher; no drive access.
& (Join-Path $sourceScripts 'Enable-BU40NAudioSpeed.ps1') -ValidateOnly
$null = New-Item -ItemType Directory -Path $InstallDir -Force
$existing = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($existing) { Stop-ScheduledTask -TaskName $taskName -ErrorAction Stop }
# Terminate only a leftover instance of our previous watcher, if any.
$old = Join-Path $InstallDir 'AutoSpeed.ps1'
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object {
    $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine.IndexOf($old,[StringComparison]::OrdinalIgnoreCase) -ge 0
} | ForEach-Object { Stop-Process -Id $_.ProcessId -ErrorAction SilentlyContinue }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
foreach ($name in @('AutoSpeed.ps1','SilentLauncher.vbs','Get-OpticalDriveProfile.ps1','Enable-BU40NSpeed.ps1','Enable-BU40NAudioSpeed.ps1')) {
    $p = Join-Path $InstallDir $name
    if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination "$p.$stamp.bak" }
}
foreach ($name in @('Get-OpticalDriveProfile.ps1','Enable-BU40NSpeed.ps1','Enable-BU40NAudioSpeed.ps1')) {
    Copy-Item -LiteralPath (Join-Path $sourceScripts $name) -Destination $InstallDir -Force
}
Copy-Item -LiteralPath (Join-Path $sourceScripts 'Watch-BU40NSpeed.ps1') -Destination $old -Force
$launcher = Join-Path $InstallDir 'SilentLauncher.vbs'
@'
Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
ps = shell.ExpandEnvironmentStrings("%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe")
cmd = Chr(34) & ps & Chr(34) & " -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File " & Chr(34) & dir & "\AutoSpeed.ps1" & Chr(34)
WScript.Quit shell.Run(cmd, 0, True)
'@ | Set-Content -LiteralPath $launcher -Encoding Unicode
$action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\wscript.exe" -Argument ('//B //Nologo "{0}"' -f $launcher)
$user = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Seconds 0) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
Start-ScheduledTask -TaskName $taskName
Write-Output "Installed v0.5.0. Log is $InstallDir\speed.log"
Write-Output 'After verifying the installed files, the extracted Downloads copies may be removed.'
