[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SgRawPath,
    [string]$Drive = 'D:'
)
$ErrorActionPreference = 'Stop'
if ($Drive -notmatch '^[A-Za-z]:$') { throw 'Specify a drive letter, e.g. D:' }
$SgRawPath = (Resolve-Path -LiteralPath $SgRawPath).Path
$device = @(Get-CimInstance Win32_CDROMDrive | Where-Object { $_.Drive -eq $Drive })
if ($device.Count -ne 1) { throw 'Optical drive not found or ambiguous.' }
if ($device[0].Name -notlike '*BU40N*' -or $device[0].PNPDeviceID -notlike '*REV_1.03*') {
    throw 'Expected BU40N revision 1.03.'
}
if (-not $device[0].MediaLoaded) { throw 'No media loaded.' }
# MMC GET CONFIGURATION, header only; no user-data sectors are read.
$old = $ErrorActionPreference
try {
    $ErrorActionPreference = 'Continue'
    $lines = @(& $SgRawPath --request=8 --verbose $Drive '46' '00' '00' '00' '00' '00' '00' '00' '08' '00' 2>&1)
    $rc = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $old
}
if ($rc -ne 0) { throw "GET CONFIGURATION failed: $rc" }
$pattern = '^\s*0{2,8}\s+((?:[0-9A-Fa-f]{2}\s+){7}[0-9A-Fa-f]{2})(?:\s|$)'
$header = $null
foreach ($line in $lines) {
    if ([string]$line -match $pattern) {
        $header = @($Matches[1] -split '\s+')
        break
    }
}
if ($null -eq $header -or $header.Count -ne 8) { throw 'Cannot parse profile header.' }
$profile = [Convert]::ToInt32(($header[6] + $header[7]), 16)
[PSCustomObject]@{
    Drive = $Drive
    Model = 'BU40N'
    Revision = '1.03'
    Profile = ('0x{0:X4}' -f $profile)
    IsDvdRom = ($profile -eq 0x0010)
}
