Set-StrictMode -Version Latest

if (-not ([System.Management.Automation.PSTypeName]'LogiHidNative').Type) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32.SafeHandles;

public class LogiDeviceInfo {
    public string DevicePath;
    public ushort VendorId;
    public ushort ProductId;
    public ushort UsagePage;
    public ushort Usage;
    public ushort ReportLength;
    public string Transport;
    public byte DeviceIndex;
    public byte ChangeHostFeatureIndex;
    public int NumHosts;
    public int CurrentHost;
}

public class LogiSwitchResult {
    public string DevicePath;
    public ushort ProductId;
    public string Transport;
    public byte DeviceIndex;
    public byte FeatureIndex;
    public int TargetChannel;
    public bool Success;
    public string Error;
}

public static class LogiHidNative {
    private const uint DIGCF_PRESENT = 0x02;
    private const uint DIGCF_DEVICEINTERFACE = 0x10;
    private const uint GENERIC_READ = 0x80000000;
    private const uint GENERIC_WRITE = 0x40000000;
    private const uint FILE_SHARE_READ = 0x01;
    private const uint FILE_SHARE_WRITE = 0x02;
    private const uint OPEN_EXISTING = 3;
    private const uint FILE_FLAG_OVERLAPPED = 0x40000000;
    private const ushort LOGITECH_VID = 0x046D;

    [StructLayout(LayoutKind.Sequential)]
    private struct SP_DEVICE_INTERFACE_DATA {
        public int cbSize;
        public Guid InterfaceClassGuid;
        public int Flags;
        public IntPtr Reserved;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct HIDD_ATTRIBUTES {
        public int Size;
        public ushort VendorID;
        public ushort ProductID;
        public ushort VersionNumber;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct HIDP_CAPS {
        public ushort Usage;
        public ushort UsagePage;
        public ushort InputReportByteLength;
        public ushort OutputReportByteLength;
        public ushort FeatureReportByteLength;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 17)]
        public ushort[] Reserved;
        public ushort NumberLinkCollectionNodes;
        public ushort NumberInputButtonCaps;
        public ushort NumberInputValueCaps;
        public ushort NumberInputDataIndices;
        public ushort NumberOutputButtonCaps;
        public ushort NumberOutputValueCaps;
        public ushort NumberOutputDataIndices;
        public ushort NumberFeatureButtonCaps;
        public ushort NumberFeatureValueCaps;
        public ushort NumberFeatureDataIndices;
    }

    [DllImport("hid.dll")]
    private static extern void HidD_GetHidGuid(out Guid hidGuid);

    [DllImport("hid.dll")]
    private static extern bool HidD_GetAttributes(SafeFileHandle hidDeviceObject, ref HIDD_ATTRIBUTES attributes);

    [DllImport("hid.dll")]
    private static extern bool HidD_GetPreparsedData(SafeFileHandle hidDeviceObject, out IntPtr preparsedData);

    [DllImport("hid.dll")]
    private static extern bool HidD_FreePreparsedData(IntPtr preparsedData);

    [DllImport("hid.dll")]
    private static extern int HidP_GetCaps(IntPtr preparsedData, out HIDP_CAPS capabilities);

    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr SetupDiGetClassDevs(ref Guid classGuid, string enumerator, IntPtr hwndParent, uint flags);

    [DllImport("setupapi.dll", SetLastError = true)]
    private static extern bool SetupDiEnumDeviceInterfaces(IntPtr deviceInfoSet, IntPtr deviceInfoData, ref Guid interfaceClassGuid, uint memberIndex, ref SP_DEVICE_INTERFACE_DATA deviceInterfaceData);

    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr deviceInfoSet, ref SP_DEVICE_INTERFACE_DATA deviceInterfaceData, IntPtr deviceInterfaceDetailData, uint deviceInterfaceDetailDataSize, out uint requiredSize, IntPtr deviceInfoData);

    [DllImport("setupapi.dll", SetLastError = true)]
    private static extern bool SetupDiDestroyDeviceInfoList(IntPtr deviceInfoSet);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern SafeFileHandle CreateFile(string fileName, uint desiredAccess, uint shareMode, IntPtr securityAttributes, uint creationDisposition, uint flagsAndAttributes, IntPtr templateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool WriteFile(SafeFileHandle hFile, byte[] lpBuffer, uint nNumberOfBytesToWrite, out uint lpNumberOfBytesWritten, ref NativeOverlapped lpOverlapped);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool ReadFile(SafeFileHandle hFile, byte[] lpBuffer, uint nNumberOfBytesToRead, out uint lpNumberOfBytesRead, ref NativeOverlapped lpOverlapped);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetOverlappedResult(SafeFileHandle hFile, ref NativeOverlapped lpOverlapped, out uint lpNumberOfBytesTransferred, bool bWait);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CancelIoEx(SafeFileHandle hFile, IntPtr lpOverlapped);

    public static byte[] BuildGetFeatureReport(int reportLength, byte deviceIndex, ushort featureId, byte swId) {
        int len = Math.Max(20, reportLength);
        byte[] buf = new byte[len];
        buf[0] = 0x11;
        buf[1] = deviceIndex;
        buf[2] = 0x00;
        buf[3] = (byte)(swId & 0x0F);
        buf[4] = (byte)((featureId >> 8) & 0xFF);
        buf[5] = (byte)(featureId & 0xFF);
        return buf;
    }

    public static byte[] BuildGetHostInfoReport(int reportLength, byte deviceIndex, byte featureIndex, byte swId) {
        int len = Math.Max(20, reportLength);
        byte[] buf = new byte[len];
        buf[0] = 0x11;
        buf[1] = deviceIndex;
        buf[2] = featureIndex;
        buf[3] = (byte)(swId & 0x0F);
        return buf;
    }

    public static byte[] BuildSetCurrentHostReport(int reportLength, byte deviceIndex, byte featureIndex, byte targetHostZeroBased, byte swId) {
        int len = Math.Max(20, reportLength);
        byte[] buf = new byte[len];
        buf[0] = 0x11;
        buf[1] = deviceIndex;
        buf[2] = featureIndex;
        buf[3] = (byte)(0x10 | (swId & 0x0F));
        buf[4] = targetHostZeroBased;
        return buf;
    }

    private static bool WriteOnly(SafeFileHandle h, byte[] req, int timeoutMs, out int win32Error) {
        win32Error = 0;
        using (var writeEvt = new ManualResetEvent(false)) {
            var ovW = new NativeOverlapped { EventHandle = writeEvt.SafeWaitHandle.DangerousGetHandle() };
            uint written;
            if (!WriteFile(h, req, (uint)req.Length, out written, ref ovW)) {
                int err = Marshal.GetLastWin32Error();
                if (err != 997) {
                    win32Error = err;
                    return false;
                }
                if (!writeEvt.WaitOne(timeoutMs)) {
                    CancelIoEx(h, IntPtr.Zero);
                    win32Error = 1460;
                    return false;
                }
                if (!GetOverlappedResult(h, ref ovW, out written, false)) {
                    win32Error = Marshal.GetLastWin32Error();
                    return false;
                }
            }
        }
        return true;
    }

    private static bool SendAndRead(SafeFileHandle h, byte[] req, int inputLen, out byte[] resp, int timeoutMs) {
        resp = null;
        int writeErr;
        if (!WriteOnly(h, req, timeoutMs, out writeErr)) {
            return false;
        }

        int readLen = Math.Max(20, inputLen);
        int deadline = Environment.TickCount + timeoutMs;
        while (Environment.TickCount < deadline) {
            int rem = Math.Max(40, deadline - Environment.TickCount);
            byte[] buf = new byte[readLen];
            using (var readEvt = new ManualResetEvent(false)) {
                var ovR = new NativeOverlapped { EventHandle = readEvt.SafeWaitHandle.DangerousGetHandle() };
                uint read = 0;
                if (!ReadFile(h, buf, (uint)buf.Length, out read, ref ovR)) {
                    int err = Marshal.GetLastWin32Error();
                    if (err != 997) {
                        return false;
                    }
                    if (!readEvt.WaitOne(rem)) {
                        CancelIoEx(h, IntPtr.Zero);
                        return false;
                    }
                    if (!GetOverlappedResult(h, ref ovR, out read, false)) {
                        return false;
                    }
                }
                if (read < 7) continue;

                // Matching HID++ 2.0 response
                if (buf[0] == 0x11 && buf[1] == req[1] && buf[2] == req[2] && (buf[3] & 0x0F) == (req[3] & 0x0F)) {
                    resp = buf;
                    return true;
                }
                // HID++ 2.0 error (feature 0xFF) or HID++ 1.0 receiver error (subId 0x8F) for our device index
                if (buf[1] == req[1] && ((buf[0] == 0x11 && buf[2] == 0xFF) || (buf[0] == 0x10 && buf[2] == 0x8F))) {
                    resp = buf;
                    return true;
                }
            }
        }
        return false;
    }

    private static LogiDeviceInfo ProbeSlot(SafeFileHandle h, string path, HIDD_ATTRIBUTES attrs, HIDP_CAPS caps, string transport, byte devIdx, int timeoutMs) {
        byte[] reqFeat = BuildGetFeatureReport(caps.OutputReportByteLength, devIdx, 0x1814, 0x0A);
        byte[] respFeat;
        if (!SendAndRead(h, reqFeat, caps.InputReportByteLength, out respFeat, timeoutMs)) {
            return null;
        }
        if (respFeat[0] != 0x11 || respFeat[2] == 0xFF || respFeat[2] == 0x8F || respFeat[4] == 0x00) {
            return null;
        }

        byte featIdx = respFeat[4];
        int numHosts = 3;
        int currentHost = -1;

        byte[] reqInfo = BuildGetHostInfoReport(caps.OutputReportByteLength, devIdx, featIdx, 0x0B);
        byte[] respInfo;
        if (SendAndRead(h, reqInfo, caps.InputReportByteLength, out respInfo, timeoutMs)) {
            if (respInfo[0] == 0x11 && respInfo[2] == featIdx) {
                numHosts = respInfo[4];
                currentHost = respInfo[5];
            }
        }

        return new LogiDeviceInfo {
            DevicePath = path,
            VendorId = attrs.VendorID,
            ProductId = attrs.ProductID,
            UsagePage = caps.UsagePage,
            Usage = caps.Usage,
            ReportLength = caps.OutputReportByteLength,
            Transport = transport,
            DeviceIndex = devIdx,
            ChangeHostFeatureIndex = featIdx,
            NumHosts = numHosts,
            CurrentHost = currentHost
        };
    }

    public static LogiDeviceInfo[] DiscoverDevices(string transportFilter, ushort[] allowedPids) {
        var results = new List<LogiDeviceInfo>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        bool allowBle = string.IsNullOrEmpty(transportFilter) ||
                        transportFilter.Equals("auto", StringComparison.OrdinalIgnoreCase) ||
                        transportFilter.Equals("ble", StringComparison.OrdinalIgnoreCase);
        bool allowReceiver = string.IsNullOrEmpty(transportFilter) ||
                             transportFilter.Equals("auto", StringComparison.OrdinalIgnoreCase) ||
                             transportFilter.Equals("receiver", StringComparison.OrdinalIgnoreCase) ||
                             transportFilter.Equals("dongle", StringComparison.OrdinalIgnoreCase);

        var pidSet = new HashSet<ushort>();
        if (allowedPids != null) {
            foreach (ushort p in allowedPids) pidSet.Add(p);
        }

        Guid hidGuid;
        HidD_GetHidGuid(out hidGuid);
        IntPtr devInfo = SetupDiGetClassDevs(ref hidGuid, null, IntPtr.Zero, DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
        if (devInfo == IntPtr.Zero) {
            return results.ToArray();
        }

        try {
            for (uint i = 0; ; i++) {
                var ifData = new SP_DEVICE_INTERFACE_DATA();
                ifData.cbSize = Marshal.SizeOf(ifData);
                if (!SetupDiEnumDeviceInterfaces(devInfo, IntPtr.Zero, ref hidGuid, i, ref ifData)) break;

                uint reqSize = 0;
                SetupDiGetDeviceInterfaceDetail(devInfo, ref ifData, IntPtr.Zero, 0, out reqSize, IntPtr.Zero);
                IntPtr detailBuf = Marshal.AllocHGlobal((int)reqSize);
                try {
                    Marshal.WriteInt32(detailBuf, IntPtr.Size == 8 ? 8 : 6);
                    if (!SetupDiGetDeviceInterfaceDetail(devInfo, ref ifData, detailBuf, reqSize, out reqSize, IntPtr.Zero)) continue;
                    string path = Marshal.PtrToStringUni(IntPtr.Add(detailBuf, 4));
                    if (path.IndexOf("046d", StringComparison.OrdinalIgnoreCase) < 0) continue;

                    using (var h = CreateFile(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, IntPtr.Zero, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, IntPtr.Zero)) {
                        if (h.IsInvalid) continue;

                        var attrs = new HIDD_ATTRIBUTES();
                        attrs.Size = Marshal.SizeOf(attrs);
                        if (!HidD_GetAttributes(h, ref attrs) || attrs.VendorID != LOGITECH_VID) continue;
                        if (pidSet.Count > 0 && !pidSet.Contains(attrs.ProductID)) continue;

                        IntPtr ppd;
                        if (!HidD_GetPreparsedData(h, out ppd)) continue;
                        HIDP_CAPS caps;
                        try { HidP_GetCaps(ppd, out caps); }
                        finally { HidD_FreePreparsedData(ppd); }

                        if (caps.OutputReportByteLength < 20) continue;

                        if (allowBle && caps.UsagePage == 0xFF43) {
                            string dedupKey = "BLE:" + attrs.ProductID + ":" + path;
                            if (seen.Contains(dedupKey)) continue;
                            var dev = ProbeSlot(h, path, attrs, caps, "BLE", 0xFF, 800);
                            if (dev != null) {
                                results.Add(dev);
                                seen.Add(dedupKey);
                            }
                        }
                        else if (allowReceiver && caps.UsagePage == 0xFF00) {
                            // Receiver (Logi Bolt / Unifying): probe slots 1..6; also try 0xFF for direct USB wired HID++
                            for (byte slot = 1; slot <= 6; slot++) {
                                string dedupKey = "RCV:" + path + ":" + slot;
                                if (seen.Contains(dedupKey)) continue;
                                var dev = ProbeSlot(h, path, attrs, caps, "Receiver", slot, 250);
                                if (dev != null) {
                                    results.Add(dev);
                                    seen.Add(dedupKey);
                                }
                            }
                        }
                    }
                }
                finally {
                    Marshal.FreeHGlobal(detailBuf);
                }
            }
        }
        finally {
            SetupDiDestroyDeviceInfoList(devInfo);
        }

        return results.ToArray();
    }

    public static LogiSwitchResult[] SwitchAllToChannel(int targetChannelOneBased, string transportFilter, ushort[] allowedPids) {
        if (targetChannelOneBased < 1 || targetChannelOneBased > 3) {
            throw new ArgumentOutOfRangeException("targetChannelOneBased", "Channel must be 1, 2, or 3.");
        }

        byte targetZeroBased = (byte)(targetChannelOneBased - 1);
        var devices = DiscoverDevices(transportFilter, allowedPids);
        var outcomes = new List<LogiSwitchResult>();

        // Open handles first so setCurrentHost writes fire back-to-back across all devices
        var handles = new List<SafeFileHandle>();
        var validDevices = new List<LogiDeviceInfo>();
        try {
            foreach (var d in devices) {
                var h = CreateFile(d.DevicePath, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, IntPtr.Zero, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, IntPtr.Zero);
                if (h.IsInvalid) {
                    outcomes.Add(new LogiSwitchResult {
                        DevicePath = d.DevicePath,
                        ProductId = d.ProductId,
                        Transport = d.Transport,
                        DeviceIndex = d.DeviceIndex,
                        FeatureIndex = d.ChangeHostFeatureIndex,
                        TargetChannel = targetChannelOneBased,
                        Success = false,
                        Error = "CreateFile failed with Win32 error " + Marshal.GetLastWin32Error()
                    });
                    continue;
                }
                handles.Add(h);
                validDevices.Add(d);
            }

            for (int i = 0; i < validDevices.Count; i++) {
                var d = validDevices[i];
                var h = handles[i];
                byte[] req = BuildSetCurrentHostReport(d.ReportLength, d.DeviceIndex, d.ChangeHostFeatureIndex, targetZeroBased, 0x0C);
                int err;
                bool ok = WriteOnly(h, req, 500, out err);
                outcomes.Add(new LogiSwitchResult {
                    DevicePath = d.DevicePath,
                    ProductId = d.ProductId,
                    Transport = d.Transport,
                    DeviceIndex = d.DeviceIndex,
                    FeatureIndex = d.ChangeHostFeatureIndex,
                    TargetChannel = targetChannelOneBased,
                    Success = ok,
                    Error = ok ? "" : ("WriteFile failed with Win32 error " + err)
                });
            }
        }
        finally {
            foreach (var h in handles) {
                h.Dispose();
            }
        }

        return outcomes.ToArray();
    }
}
"@
}

function Resolve-LogiConfigPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$BaseDirectory,
        [string]$ExplicitPath,
        [string]$ComputerName = $env:COMPUTERNAME
    )

    if (-not [string]::IsNullOrWhiteSpace($ExplicitPath)) {
        if (-not (Test-Path -LiteralPath $ExplicitPath)) {
            throw "Configuration file not found: $ExplicitPath"
        }
        return (Resolve-Path -LiteralPath $ExplicitPath).Path
    }

    if (-not [string]::IsNullOrWhiteSpace($ComputerName)) {
        $machineConfig = Join-Path -Path $BaseDirectory -ChildPath ("config.{0}.json" -f $ComputerName)
        if (Test-Path -LiteralPath $machineConfig) {
            return (Resolve-Path -LiteralPath $machineConfig).Path
        }
    }

    $defaultConfig = Join-Path -Path $BaseDirectory -ChildPath "config.json"
    if (-not (Test-Path -LiteralPath $defaultConfig)) {
        throw "Configuration file not found in '$BaseDirectory'. Expected 'config.$ComputerName.json' or 'config.json'."
    }
    return (Resolve-Path -LiteralPath $defaultConfig).Path
}

function Read-LogiConfig {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Configuration file not found: $Path"
    }

    $config = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json

    if (-not $config.PSObject.Properties['edges'] -or $null -eq $config.edges) {
        throw "Invalid configuration: missing 'edges' mapping."
    }

    $validEdges = @("left", "right", "top", "bottom")
    foreach ($edgeProp in $config.edges.PSObject.Properties) {
        if ($validEdges -notcontains $edgeProp.Name.ToLowerInvariant()) {
            throw "Invalid configuration: unsupported edge '$($edgeProp.Name)'. Expected one of: $($validEdges -join ', ')."
        }
        $ch = [int]$edgeProp.Value
        if ($ch -lt 1 -or $ch -gt 3) {
            throw "Invalid configuration: edge '$($edgeProp.Name)' maps to invalid channel '$ch'. Expected 1, 2, or 3."
        }
    }

    return $config
}

function ConvertTo-UInt16ProductIds {
    param($ProductIds)

    $list = New-Object 'System.Collections.Generic.List[uint16]'
    if ($null -eq $ProductIds) {
        return $list.ToArray()
    }
    foreach ($item in @($ProductIds)) {
        if ($null -eq $item) { continue }
        $text = ([string]$item).Trim()
        if ([string]::IsNullOrWhiteSpace($text)) { continue }
        if ($text.StartsWith("0x", [System.StringComparison]::OrdinalIgnoreCase)) {
            $list.Add([System.Convert]::ToUInt16($text.Substring(2), 16))
        }
        else {
            $list.Add([uint16]$text)
        }
    }
    return $list.ToArray()
}

function Get-LogiHidDevices {
    param(
        [string]$Transport = "auto",
        $ProductIds = @()
    )

    $pids = ConvertTo-UInt16ProductIds -ProductIds $ProductIds
    return ,@([LogiHidNative]::DiscoverDevices($Transport, $pids))
}

function Invoke-LogiHostSwitch {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 3)]
        [int]$Channel,
        [string]$Transport = "auto",
        $ProductIds = @()
    )

    $pids = ConvertTo-UInt16ProductIds -ProductIds $ProductIds
    return ,@([LogiHidNative]::SwitchAllToChannel($Channel, $Transport, $pids))
}

Export-ModuleMember -Function @(
    'Resolve-LogiConfigPath',
    'Read-LogiConfig',
    'ConvertTo-UInt16ProductIds',
    'Get-LogiHidDevices',
    'Invoke-LogiHostSwitch'
)
