[CmdletBinding()]
param(
    [string]$SgRawPath,
    [string]$MakeMKVPath,
    [ValidateRange(3,60)][int]$IntervalSeconds = 3,
    [string]$LogPath
)
$ErrorActionPreference = 'Stop'
# Resolve script-relative defaults in the body, not the param block.
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if ([string]::IsNullOrWhiteSpace($scriptDir)) { throw 'Cannot resolve script directory.' }
if (-not $SgRawPath) { $SgRawPath = Join-Path $scriptDir 'sg3_utils\sg_raw.exe' }
if (-not $LogPath) { $LogPath = Join-Path $scriptDir 'speed.log' }
$LogPath = [IO.Path]::GetFullPath($LogPath)
$logDir = Split-Path -Parent $LogPath
if (-not (Test-Path -LiteralPath $logDir -PathType Container)) {
    $null = New-Item -ItemType Directory -Path $logDir -Force
}
function Write-Log([string]$Message) {
    Add-Content -LiteralPath $LogPath -Value ('{0:s} {1}' -f (Get-Date), $Message)
}
$mutex = New-Object System.Threading.Mutex($false, 'Local\BU40N-AutoSpeed')
$owns = $false
try {
    try { $owns = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $owns = $true }
    if (-not $owns) { return }
    Write-Log 'Watcher started (v0.4.0).'
    if (-not (Test-Path -LiteralPath $SgRawPath -PathType Leaf)) {
        Write-Log 'Dependency missing; reinstall rather than repeatedly retrying.'
        exit 1
    }
    $key = $null
    $done = $false
    $attempt = 0
    $next = [DateTime]::MinValue
    $delays = @(3,5,15,30)
    while ($true) {
        try {
            $devices = @(Get-CimInstance Win32_CDROMDrive | Where-Object {
                $_.Name -like '*BU40N*' -and $_.PNPDeviceID -like '*REV_1.03*' -and $_.MediaLoaded
            })
            if ($devices.Count -ne 1) { $key = $null; continue }
            $d = $devices[0]
            $drive = $d.Drive
            if ($drive -notmatch '^[A-Za-z]:$') { continue }
            # Never log the device ID or volume identifiers.
            $newKey = "$($d.PNPDeviceID)|$drive|$($d.VolumeSerialNumber)|$($d.VolumeName)"
            if ($newKey -ne $key) {
                $key = $newKey
                $done = $false
                $attempt = 0
                $next = [DateTime]::MinValue
            }
            if ($done -or (Get-Date) -lt $next) { continue }
            $attempt++
            Write-Log "Attempt $attempt/5 on $drive"
            $timer = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                $profile = & "$PSScriptRoot\Get-OpticalDriveProfile.ps1" -SgRawPath $SgRawPath -Drive $drive
                if (-not $profile.IsDvdRom) {
                    Write-Log "Skipped: profile $($profile.Profile)"
                    $done = $true
                    continue
                }
                # Do not block merely because a named application is open.
                # The native commands may fail if the device is genuinely busy.
                $result = & "$PSScriptRoot\Enable-BU40NSpeed.ps1" -SgRawPath $SgRawPath -MakeMKVPath $MakeMKVPath -Drive $drive -Confirm:$false
                $done = $true
                $timer.Stop()
                Write-Log "High-speed commands completed: $drive in $($timer.ElapsedMilliseconds) ms; mode=$($result.Mode) (throughput unverified)"
            } catch {
                $reason = $_.Exception.Message
                if ($reason -match '^(STAGE|DEPENDENCY_MISSING|UNEXPECTED_RESPONSE):') { Write-Log $reason }
                elseif ($reason -match '^GET CONFIGURATION failed: \d+
                    $done = $true
                    Write-Log 'Unexpected vendor response; stopped for this insertion.'
                } elseif ($attempt -ge 5) {
                    $done = $true
                    Write-Log 'Retry limit reached; reinsert media or restart watcher.'
                } else {
                    $delay = $delays[$attempt-1]
                    $next = (Get-Date).AddSeconds($delay)
                    Write-Log "Attempt failed; retry in $delay seconds."
                }
            }
        } catch {
            $next = (Get-Date).AddSeconds(15)
            Write-Log 'Device detection failed; waiting.'
        } finally {
            Start-Sleep -Seconds $IntervalSeconds
        }
    }
} finally {
    if ($owns) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
) { Write-Log $reason }
                else { Write-Log 'Attempt failed during device/profile or command processing.' }
                if ($reason -like 'DEPENDENCY_MISSING:*') {
                    $done = $true
                    Write-Log 'Missing fallback dependency; stopped for this insertion.'
                } elseif ($reason -like 'UNEXPECTED_RESPONSE:*') {
                    $done = $true
                    Write-Log 'Unexpected vendor response; stopped for this insertion.'
                } elseif ($attempt -ge 5) {
                    $done = $true
                    Write-Log 'Retry limit reached; reinsert media or restart watcher.'
                } else {
                    $delay = $delays[$attempt-1]
                    $next = (Get-Date).AddSeconds($delay)
                    Write-Log "Attempt failed; retry in $delay seconds."
                }
            }
        } catch {
            $next = (Get-Date).AddSeconds(15)
            Write-Log 'Device detection failed; waiting.'
        } finally {
            Start-Sleep -Seconds $IntervalSeconds
        }
    }
} finally {
    if ($owns) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
