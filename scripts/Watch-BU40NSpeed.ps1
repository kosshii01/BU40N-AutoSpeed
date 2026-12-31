[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SgRawPath,
    [string]$MakeMKVPath = "$([Environment]::GetFolderPath('ProgramFilesX86'))\MakeMKV\makemkvcon64.exe",
    [ValidateRange(3,60)][int]$IntervalSeconds = 3,
    [string]$LogPath = "$env:LOCALAPPDATA\BU40N-Speed\AutoSpeed.log"
)
$ErrorActionPreference = 'Stop'
$SgRawPath = (Resolve-Path -LiteralPath $SgRawPath).Path
$MakeMKVPath = (Resolve-Path -LiteralPath $MakeMKVPath).Path
$null = New-Item -ItemType Directory -Path (Split-Path -Parent $LogPath) -Force
function Write-Log([string]$Message) {
    Add-Content -LiteralPath $LogPath -Value ('{0:s} {1}' -f (Get-Date), $Message)
}
$mutex = New-Object System.Threading.Mutex($false, 'Local\BU40N-AutoSpeed')
$owns = $false
try {
    try { $owns = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $owns = $true }
    if (-not $owns) { return }
    Write-Log 'Watcher started.'
    $lastAttempt = $null
    while ($true) {
        try {
            $devices = @(Get-CimInstance Win32_CDROMDrive | Where-Object {
                $_.Name -like '*BU40N*' -and $_.PNPDeviceID -like '*REV_1.03*' -and $_.MediaLoaded
            })
            if ($devices.Count -ne 1) {
                $lastAttempt = $null
                continue
            }
            $drive = $devices[0].Drive
            if ($drive -notmatch '^[A-Za-z]:$') { continue }
            # Volume serial is only used in RAM for change detection, never logged.
            $volume = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$drive'" -ErrorAction SilentlyContinue
            if (-not $volume -or -not $volume.VolumeSerialNumber) { 
                $lastAttempt = $null
                continue
            }
            $key = "$($devices[0].PNPDeviceID)|$drive|$($volume.VolumeSerialNumber)"
            if ($key -eq $lastAttempt) { continue }
            if (Get-Process -Name 'makemkv','makemkvcon','makemkvcon64','DVD Shrink 3.2','DVD Shrink','MusicBee','OptiDriveControl' -ErrorAction SilentlyContinue) { continue }
            $lastAttempt = $key
            $profile = & "$PSScriptRoot\Get-OpticalDriveProfile.ps1" -SgRawPath $SgRawPath -Drive $drive
            if (-not $profile.IsDvdRom) { Write-Log 'Skipped: non-DVD-ROM profile.'; continue }
            & "$PSScriptRoot\Enable-BU40NSpeed.ps1" -SgRawPath $SgRawPath -MakeMKVPath $MakeMKVPath -Drive $drive -Confirm:$false | Out-Null
            Write-Log 'DVD-ROM speed request accepted (throughput unverified).'
        } catch {
            # Do not log raw native output or identifying paths.
            Write-Log 'Attempt failed; reinsert media before retrying.'
        } finally {
            Start-Sleep -Seconds $IntervalSeconds
        }
    }
} finally {
    if ($owns) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
