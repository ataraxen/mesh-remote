#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet(100, 125, 150, 175, 200, 225, 250, 300)]
    [int]$ScalePercent = 150,

    [string]$MonitorIdPattern = "ZAK2333"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class VirtualDisplayDpiHelper {
    [StructLayout(LayoutKind.Sequential)]
    public struct LUID { public uint LowPart; public int HighPart; }

    [StructLayout(LayoutKind.Sequential)]
    public struct DISPLAYCONFIG_PATH_SOURCE_INFO {
        public LUID adapterId; public uint id; public uint modeInfoIdx; public uint statusFlags;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct DISPLAYCONFIG_PATH_TARGET_INFO {
        public LUID adapterId; public uint id; public uint modeInfoIdx; public uint outputTechnology;
        public uint rotation; public uint scaling; public ulong refreshRate; public uint scanLineOrdering;
        public int targetAvailable; public uint statusFlags;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct DISPLAYCONFIG_PATH_INFO {
        public DISPLAYCONFIG_PATH_SOURCE_INFO sourceInfo;
        public DISPLAYCONFIG_PATH_TARGET_INFO targetInfo;
        public uint flags;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct DISPLAYCONFIG_MODE_INFO {
        public uint infoType; public uint id; public LUID adapterId;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 48)]
        public byte[] data;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct DISPLAYCONFIG_DEVICE_INFO_HEADER {
        public int type; public uint size; public LUID adapterId; public uint id;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct DISPLAYCONFIG_SOURCE_DPI_SCALE_GET {
        public DISPLAYCONFIG_DEVICE_INFO_HEADER header;
        public int minScaleRel; public int curScaleRel; public int maxScaleRel;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct DISPLAYCONFIG_SOURCE_DPI_SCALE_SET {
        public DISPLAYCONFIG_DEVICE_INFO_HEADER header;
        public int scaleRel;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DISPLAYCONFIG_SOURCE_DEVICE_NAME {
        public DISPLAYCONFIG_DEVICE_INFO_HEADER header;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string viewGdiDeviceName;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);

    [DllImport("user32.dll")]
    public static extern int GetDisplayConfigBufferSizes(uint flags, out uint numPaths, out uint numModes);

    [DllImport("user32.dll")]
    public static extern int QueryDisplayConfig(uint flags, ref uint numPaths, [Out] DISPLAYCONFIG_PATH_INFO[] paths, ref uint numModes, [Out] DISPLAYCONFIG_MODE_INFO[] modes, IntPtr curTopo);

    [DllImport("user32.dll")]
    public static extern int DisplayConfigGetDeviceInfo(ref DISPLAYCONFIG_SOURCE_DPI_SCALE_GET requestPacket);

    [DllImport("user32.dll")]
    public static extern int DisplayConfigGetDeviceInfo(ref DISPLAYCONFIG_SOURCE_DEVICE_NAME requestPacket);

    [DllImport("user32.dll")]
    public static extern int DisplayConfigSetDeviceInfo(ref DISPLAYCONFIG_SOURCE_DPI_SCALE_SET setPacket);

    public static string SetVirtualDisplayScale(int scalePercent, string monitorIdPattern, string[] screenNames) {
        int[] steps = new int[] { 100, 125, 150, 175, 200, 225, 250, 300 };
        int targetIdx = Array.IndexOf(steps, scalePercent);
        if (targetIdx < 0) {
            throw new ArgumentException("Unsupported scale percent: " + scalePercent);
        }

        var matchedScreens = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (string sName in screenNames) {
            var dd = new DISPLAY_DEVICE();
            dd.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
            if (EnumDisplayDevices(sName, 0, ref dd, 0)) {
                string id = dd.DeviceID ?? "";
                if (id.IndexOf(monitorIdPattern, StringComparison.OrdinalIgnoreCase) >= 0) {
                    matchedScreens.Add(sName);
                }
            }
        }
        if (matchedScreens.Count == 0) {
            throw new InvalidOperationException(string.Format("No active virtual display matching '{0}' found. Connect a streaming session first; physical displays will not be modified.", monitorIdPattern));
        }

        uint np, nm;
        int rc = GetDisplayConfigBufferSizes(2, out np, out nm);
        if (rc != 0) throw new InvalidOperationException("GetDisplayConfigBufferSizes failed: " + rc);

        var paths = new DISPLAYCONFIG_PATH_INFO[np];
        var modes = new DISPLAYCONFIG_MODE_INFO[nm];
        rc = QueryDisplayConfig(2, ref np, paths, ref nm, modes, IntPtr.Zero);
        if (rc != 0) throw new InvalidOperationException("QueryDisplayConfig failed: " + rc);

        for (int i = 0; i < np; i++) {
            var srcName = new DISPLAYCONFIG_SOURCE_DEVICE_NAME();
            srcName.header.type = 1; // DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME
            srcName.header.size = (uint)Marshal.SizeOf(typeof(DISPLAYCONFIG_SOURCE_DEVICE_NAME));
            srcName.header.adapterId = paths[i].sourceInfo.adapterId;
            srcName.header.id = paths[i].sourceInfo.id;
            int nrc = DisplayConfigGetDeviceInfo(ref srcName);
            if (nrc != 0) continue;

            string gdiName = srcName.viewGdiDeviceName ?? "";
            if (!matchedScreens.Contains(gdiName)) continue;

            var dpiGet = new DISPLAYCONFIG_SOURCE_DPI_SCALE_GET();
            dpiGet.header.type = -3; // DISPLAYCONFIG_DEVICE_INFO_GET_DPI_SCALE
            dpiGet.header.size = (uint)Marshal.SizeOf(typeof(DISPLAYCONFIG_SOURCE_DPI_SCALE_GET));
            dpiGet.header.adapterId = paths[i].sourceInfo.adapterId;
            dpiGet.header.id = paths[i].sourceInfo.id;
            int grc = DisplayConfigGetDeviceInfo(ref dpiGet);
            if (grc != 0) throw new InvalidOperationException("DisplayConfigGetDeviceInfo(-3) failed: " + grc);

            int targetRel = targetIdx + dpiGet.minScaleRel;
            if (targetRel < dpiGet.minScaleRel || targetRel > dpiGet.maxScaleRel) {
                throw new InvalidOperationException("Target scale out of monitor range.");
            }

            var dpiSet = new DISPLAYCONFIG_SOURCE_DPI_SCALE_SET();
            dpiSet.header.type = -4; // DISPLAYCONFIG_DEVICE_INFO_SET_DPI_SCALE
            dpiSet.header.size = (uint)Marshal.SizeOf(typeof(DISPLAYCONFIG_SOURCE_DPI_SCALE_SET));
            dpiSet.header.adapterId = paths[i].sourceInfo.adapterId;
            dpiSet.header.id = paths[i].sourceInfo.id;
            dpiSet.scaleRel = targetRel;
            int src = DisplayConfigSetDeviceInfo(ref dpiSet);
            if (src != 0) throw new InvalidOperationException("DisplayConfigSetDeviceInfo(-4) failed: " + src);

            var verifyGet = new DISPLAYCONFIG_SOURCE_DPI_SCALE_GET();
            verifyGet.header.type = -3;
            verifyGet.header.size = (uint)Marshal.SizeOf(typeof(DISPLAYCONFIG_SOURCE_DPI_SCALE_GET));
            verifyGet.header.adapterId = paths[i].sourceInfo.adapterId;
            verifyGet.header.id = paths[i].sourceInfo.id;
            DisplayConfigGetDeviceInfo(ref verifyGet);

            int actualIdx = verifyGet.curScaleRel - verifyGet.minScaleRel;
            int actualPct = (actualIdx >= 0 && actualIdx < steps.Length) ? steps[actualIdx] : -1;
            return string.Format("OK screen={0} prevRel={1} newRel={2} actualPercent={3}%", gdiName, dpiGet.curScaleRel, verifyGet.curScaleRel, actualPct);
        }

        throw new InvalidOperationException("Could not match the virtual display to an active DisplayConfig source path.");
    }
}
"@

$screenNames = @([System.Windows.Forms.Screen]::AllScreens | ForEach-Object { $_.DeviceName })
$result = [VirtualDisplayDpiHelper]::SetVirtualDisplayScale($ScalePercent, $MonitorIdPattern, $screenNames)
Write-Output $result
[System.Windows.Forms.Screen]::AllScreens | Select-Object DeviceName, Primary, Bounds, WorkingArea | Format-Table -AutoSize
