[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory=$true)][string]$SgRawPath,
    [string]$MakeMKVPath,
    [string]$Drive = 'D:'
)
$ErrorActionPreference = 'Stop'
$SgRawPath = (Resolve-Path -LiteralPath $SgRawPath).Path
if (-not $MakeMKVPath) {
    $MakeMKVPath = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'MakeMKV\makemkvcon64.exe'
}
$profile = & "$PSScriptRoot\Get-OpticalDriveProfile.ps1" -SgRawPath $SgRawPath -Drive $Drive
if (-not $profile.IsDvdRom) { throw 'UNEXPECTED_RESPONSE: only DVD-ROM was tested.' }
if (-not $PSCmdlet.ShouldProcess($Drive, 'Request rated DVD read speed')) { return }

function Invoke-NativeResult {
    param([string]$Executable, [string[]]$Arguments)
    $old = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = @(& $Executable @Arguments 2>&1)
        $rc = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $old
    }
    [PSCustomObject]@{
        ExitCode = $rc
        Output = ($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
    }
}
function Test-GoodResponse($response) {
    return ($response.ExitCode -eq 0 -and $response.Output -match 'SCSI Status:\s*Good')
}

# Direct path first. Only the exact observed cold-start rejection triggers
# the limited drive-list fallback. Do not send further commands on other
# unexpected responses.
$cdb = @('--request=4','--verbose',$Drive,'3C','01','44','14','2C','01','00','00','04','00')
$response = Invoke-NativeResult $SgRawPath $cdb
$mode = 'direct'
if (-not (Test-GoodResponse $response)) {
    if ($response.Output -match 'Sense key:\s*Illegal Request' -and
        $response.Output -match 'Additional sense:\s*Invalid field in cdb') {
        if (-not (Test-Path -LiteralPath $MakeMKVPath -PathType Leaf)) {
            throw 'DEPENDENCY_MISSING: drive-list fallback requires MakeMKV.'
        }
        # This documented CLI operation lists drives; it does not request
        # individual disc titles. Its nonzero exit status is expected when
        # the sentinel disc index cannot be opened.
        $listing = Invoke-NativeResult $MakeMKVPath @('-r','--cache=1','info','disc:9999')
        $drivePattern = '(?im)^DRV:.*BU40N.*,"' + [regex]::Escape($Drive) + '"\s*$'
        if ($listing.Output -notmatch $drivePattern) {
            throw 'STAGE: drive-list fallback did not enumerate target.'
        }
        $profile = & "$PSScriptRoot\Get-OpticalDriveProfile.ps1" -SgRawPath $SgRawPath -Drive $Drive
        if (-not $profile.IsDvdRom) { throw 'UNEXPECTED_RESPONSE: media changed.' }
        $response = Invoke-NativeResult $SgRawPath $cdb
        $mode = 'drive-list fallback'
    } else {
        throw "STAGE: initial READ BUFFER failed (exit $($response.ExitCode))."
    }
}
if (-not (Test-GoodResponse $response)) {
    throw "STAGE: READ BUFFER after drive-list fallback failed (exit $($response.ExitCode))."
}
if ($response.Output -notmatch '(?im)^\s*0{2,8}\s+08\s+(04|08)\s+40\s+00(?:\s|$)') {
    throw 'UNEXPECTED_RESPONSE: no further speed requests sent.'
}
foreach ($speed in @('FF','2C')) {
    $low = if ($speed -eq 'FF') { 'FF' } else { '00' }
    $reply = Invoke-NativeResult $SgRawPath @('--verbose',$Drive,'BB','00',$speed,$low,'FF','FF','00','00','00','00','00','00')
    if (-not (Test-GoodResponse $reply)) { throw "STAGE: SET CD SPEED failed (exit $($reply.ExitCode))." }
}
[PSCustomObject]@{
    Drive = $Drive
    Mode = $mode
    Status = 'Speed requests accepted; actual throughput unverified.'
}
