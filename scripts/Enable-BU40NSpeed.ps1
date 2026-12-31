[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory=$true)][string]$SgRawPath,
    [string]$MakeMKVPath = "$([Environment]::GetFolderPath('ProgramFilesX86'))\MakeMKV\makemkvcon64.exe",
    [string]$Drive = 'D:'
)
$ErrorActionPreference = 'Stop'
$SgRawPath = (Resolve-Path -LiteralPath $SgRawPath).Path
$MakeMKVPath = (Resolve-Path -LiteralPath $MakeMKVPath).Path
$profile = & "$PSScriptRoot\Get-OpticalDriveProfile.ps1" -SgRawPath $SgRawPath -Drive $Drive
if (-not $profile.IsDvdRom) { throw 'Only DVD-ROM profile 0x0010 was tested.' }
if (Get-Process -Name 'makemkv','makemkvcon','makemkvcon64','DVD Shrink 3.2','DVD Shrink','MusicBee','OptiDriveControl' -ErrorAction SilentlyContinue) {
    throw 'Close other optical drive applications first.'
}
if (-not $PSCmdlet.ShouldProcess($Drive, 'Initialize and request rated DVD read speed')) { return }
function Invoke-NativeChecked {
    param([string]$Executable, [string[]]$Arguments)
    $old = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = @(& $Executable @Arguments 2>&1)
        $rc = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $old
    }
    if ($rc -ne 0) { throw "Native command failed: exit $rc" }
    ($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
}
# This is the order observed on the test unit. The internal semantics
# of vendor-specific READ BUFFER mode are not verified.
$info = Invoke-NativeChecked $MakeMKVPath @('info', "dev:$Drive")
if ($info -notmatch 'Using LibreDrive mode') { throw 'Expected initialization not reported.' }
# Check the device/profile again before the vendor-specific request.
$profile = & "$PSScriptRoot\Get-OpticalDriveProfile.ps1" -SgRawPath $SgRawPath -Drive $Drive
if (-not $profile.IsDvdRom) { throw 'Media changed.' }
$response = Invoke-NativeChecked $SgRawPath @('--request=4','--verbose',$Drive,'3C','01','44','14','2C','01','00','00','04','00')
if ($response -notmatch '(?im)^\s*0{2,8}\s+08\s+(04|08)\s+40\s+00(?:\s|$)' -or $response -notmatch 'SCSI Status:\s*Good') {
    throw 'Unexpected vendor-specific response; no further speed requests sent.'
}
foreach ($speed in @('FF','2C')) {
    $write = if ($speed -eq 'FF') { 'FF' } else { '00' }
    $reply = Invoke-NativeChecked $SgRawPath @('--verbose',$Drive,'BB','00',$speed,$write,'FF','FF','00','00','00','00','00','00')
    if ($reply -notmatch 'SCSI Status:\s*Good') { throw 'SET CD SPEED did not report Good.' }
}
Write-Output 'Speed requests accepted. Actual transfer speed is not verified by this script.'
