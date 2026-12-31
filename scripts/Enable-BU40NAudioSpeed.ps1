[CmdletBinding()]
param(
    [string]$SgRawPath,
    [string]$Drive = 'D:',
    [switch]$ValidateOnly
)
$ErrorActionPreference = 'Stop'
if (-not ('BU40NAudioWarmup' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class BU40NAudioWarmup
{
    [StructLayout(LayoutKind.Sequential)]
    struct SPTD
    {
        public ushort Length;
        public byte ScsiStatus, PathId, TargetId, Lun;
        public byte CdbLength, SenseInfoLength, DataIn;
        public uint DataTransferLength, TimeOutValue;
        public IntPtr DataBuffer;
        public uint SenseInfoOffset;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst=16)]
        public byte[] Cdb;
    }

    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    static extern SafeFileHandle CreateFile(string name, uint access, uint share,
        IntPtr security, uint creation, uint flags, IntPtr template);

    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool DeviceIoControl(SafeFileHandle handle, uint code,
        IntPtr input, uint inputSize, IntPtr output, uint outputSize,
        out uint returned, IntPtr overlapped);

    const int Blocks = 16;
    const int Requests = 192;
    const int SectorBytes = 2352;
    const int BufferBytes = Blocks * SectorBytes;
    const int StartLba = 512;

    static uint Transfer(SafeFileHandle handle, IntPtr control, IntPtr data,
        byte[] cdb, byte cdbLength, uint size)
    {
        int hs = Marshal.SizeOf(typeof(SPTD));
        SPTD s = new SPTD();
        s.Length = (ushort)hs;
        s.CdbLength = cdbLength;
        s.SenseInfoLength = 64;
        s.DataIn = 1;
        s.DataTransferLength = size;
        s.TimeOutValue = 10;
        s.DataBuffer = data;
        s.SenseInfoOffset = (uint)hs;
        s.Cdb = cdb;
        Marshal.StructureToPtr(s, control, false);
        uint ret;
        bool ok = DeviceIoControl(handle, 0x4D014, control, (uint)(hs+64),
            control, (uint)(hs+64), out ret, IntPtr.Zero);
        int error = Marshal.GetLastWin32Error();
        if (!ok) throw new Win32Exception(error);
        s = (SPTD)Marshal.PtrToStructure(control, typeof(SPTD));
        if (s.ScsiStatus != 0)
            throw new InvalidOperationException("SCSI status " + s.ScsiStatus);
        return s.DataTransferLength;
    }

    static bool IsAudioToc(IntPtr data, uint received)
    {
        if (received < 20 || received > 804) return false;
        // Copy TOC metadata only, never audio sectors.
        byte[] toc = new byte[(int)received];
        Marshal.Copy(data, toc, 0, toc.Length);
        int length = (toc[0] << 8) + toc[1] + 2;
        if (length > toc.Length || length < 20 || (length - 4) % 8 != 0)
            return false;
        int first = toc[2], last = toc[3], tracks = 0, leadOut = -1;
        if (first < 1 || last < first || last > 99) return false;
        int previous = -1;
        for (int i = 4; i + 7 < length; i += 8)
        {
            int track = toc[i+2];
            if ((toc[i+1] >> 4) != 1) return false;
            int lba = (toc[i+4] << 24) | (toc[i+5] << 16) |
                (toc[i+6] << 8) | toc[i+7];
            if (lba < 0 || lba <= previous) return false;
            previous = lba;
            if (track == 0xAA)
            {
                if (i + 8 != length) return false;
                leadOut = lba;
            }
            else
            {
                // Control bit 2 means data track; mixed-mode discs are skipped.
                if ((toc[i+1] & 4) != 0 || track != first + tracks)
                    return false;
                if (tracks == 0 && lba > StartLba) return false;
                tracks++;
            }
        }
        return tracks == last - first + 1 &&
            leadOut >= StartLba + Blocks * Requests;
    }

    // A negative result means unsupported TOC; no audio was read.
    // The only user-data operation is READ CD with CD-DA sector type.
    public static double Run(string drive)
    {
        if (drive == null || drive.Length != 2 || !Char.IsLetter(drive[0]) ||
            drive[1] != ':') throw new ArgumentException("Invalid drive letter");
        using (SafeFileHandle h = CreateFile(@"\\.\" + drive, 0xC0000000, 3,
            IntPtr.Zero, 3, 0, IntPtr.Zero))
        {
            if (h.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
            IntPtr raw = Marshal.AllocHGlobal(BufferBytes + 4096);
            IntPtr data = new IntPtr((raw.ToInt64() + 4095) & ~4095L);
            IntPtr control = IntPtr.Zero;
            try
            {
                control = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(SPTD)) + 64);
                for (int i = 0; i < 804; i++) Marshal.WriteByte(data, i, 0);
                byte[] toc = new byte[16];
                toc[0] = 0x43; // READ TOC, format 0, LBA addressing
                toc[7] = 0x03;
                toc[8] = 0x24;
                uint received = Transfer(h, control, data, toc, 10, 804);
                if (!IsAudioToc(data, received)) return -1;

                Stopwatch sw = Stopwatch.StartNew();
                for (int i = 0; i < Requests; i++)
                {
                    int lba = StartLba + i * Blocks;
                    byte[] cdb = new byte[16];
                    cdb[0] = 0xBE;
                    cdb[1] = 0x04;
                    cdb[2] = (byte)(lba >> 24);
                    cdb[3] = (byte)(lba >> 16);
                    cdb[4] = (byte)(lba >> 8);
                    cdb[5] = (byte)lba;
                    cdb[8] = Blocks;
                    cdb[9] = 0xF0;
                    if (Transfer(h, control, data, cdb, 12, BufferBytes) != BufferBytes)
                        throw new InvalidOperationException("Short READ CD transfer");
                }
                sw.Stop();
                return Requests * Blocks / 75.0 / sw.Elapsed.TotalSeconds;
            }
            finally
            {
                if (control != IntPtr.Zero) Marshal.FreeHGlobal(control);
                for (int i = 0; i < BufferBytes; i++) Marshal.WriteByte(data, i, 0);
                Marshal.FreeHGlobal(raw);
            }
        }
    }
}
'@
}
if ($ValidateOnly) { return }
if (-not $SgRawPath) { $SgRawPath = Join-Path $PSScriptRoot 'sg3_utils\sg_raw.exe' }
$profile = & "$PSScriptRoot\Get-OpticalDriveProfile.ps1" -SgRawPath $SgRawPath -Drive $Drive
if ($profile.Profile -ne '0x0008') {
    throw 'UNEXPECTED_RESPONSE: audio warmup requires CD-ROM profile.'
}
try {
    $speed = [BU40NAudioWarmup]::Run($Drive)
} catch {
    throw 'STAGE: audio CD TOC or warmup failed.'
}
if ($speed -lt 0) {
    [PSCustomObject]@{ Mode = 'audio CD warmup'; Skipped = $true }
    return
}
[PSCustomObject]@{
    Mode = 'audio CD warmup'
    Skipped = $false
    WarmupSpeedX = [Math]::Round($speed, 2)
    Status = 'Warmup complete; application throughput unverified.'
}
