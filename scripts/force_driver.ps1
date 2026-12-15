# Bind the installed Amazon driver to one present fastboot interface.
# Use -List first. Run the binding in a separate elevated process.
param([switch]$List)
$ErrorActionPreference = 'Stop'
& python.exe -B (Join-Path $PSScriptRoot 'identity.py') bound
if ($LASTEXITCODE -ne 0) { throw 'Check stage 00 session ownership' }
$d = @(Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -like 'USB\VID_1949&PID_000C\*' })
if ($d.Count -ne 1) { throw "Expected one Fire interface, got $($d.Count)" }
$InstanceId = $d[0].InstanceId
if (($InstanceId -split '\\')[-1] -cne $env:ANDROID_SERIAL) { throw 'Wrong fastboot USB identity' }
$infFiles = @(Get-ChildItem -Path "$env:SystemRoot\INF\oem*.inf" | Where-Object {
  (Select-String -LiteralPath $_.FullName -Pattern 'Amazon\.NTamd64' -Quiet) -and
  (Select-String -LiteralPath $_.FullName -Pattern 'PID_000C&MI_01' -Quiet)
})
if ($infFiles.Count -ne 1) { throw 'Expected one installed Amazon INF. Review in Device Manager.' }
$inf = $infFiles[0]
"Using $($inf.Name)"
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class FD {
  [StructLayout(LayoutKind.Sequential)] public struct DEVINFO { public uint cbSize; public Guid ClassGuid; public uint DevInst; public IntPtr Reserved; }
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct INSTPARAMS {
    public uint cbSize; public uint Flags; public uint FlagsEx; public IntPtr hwndParent; public IntPtr InstallMsgHandler;
    public IntPtr InstallMsgHandlerContext; public IntPtr FileQueue; public UIntPtr ClassInstallReserved; public uint Reserved;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=260)] public string DriverPath; }
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct DRVINFO {
    public uint cbSize; public uint DriverType; public UIntPtr Reserved;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=256)] public string Description;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=256)] public string MfgName;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=256)] public string ProviderName;
    public long DriverDate; public ulong DriverVersion; }
  [DllImport("setupapi.dll", SetLastError=true)] public static extern IntPtr SetupDiCreateDeviceInfoList(IntPtr g, IntPtr hwnd);
  [DllImport("setupapi.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool SetupDiOpenDeviceInfo(IntPtr set, string id, IntPtr hwnd, uint flags, ref DEVINFO d);
  [DllImport("setupapi.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool SetupDiGetDeviceInstallParams(IntPtr set, ref DEVINFO d, ref INSTPARAMS p);
  [DllImport("setupapi.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool SetupDiSetDeviceInstallParams(IntPtr set, ref DEVINFO d, ref INSTPARAMS p);
  [DllImport("setupapi.dll", SetLastError=true)] public static extern bool SetupDiBuildDriverInfoList(IntPtr set, ref DEVINFO d, uint type);
  [DllImport("setupapi.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool SetupDiEnumDriverInfo(IntPtr set, ref DEVINFO d, uint type, uint i, ref DRVINFO r);
  [DllImport("setupapi.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool SetupDiSetSelectedDriver(IntPtr set, ref DEVINFO d, ref DRVINFO r);
  [DllImport("setupapi.dll", SetLastError=true)] public static extern bool SetupDiDestroyDeviceInfoList(IntPtr set);
  [DllImport("newdev.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool DiInstallDevice(IntPtr hwnd, IntPtr set, ref DEVINFO d, ref DRVINFO r, uint flags, out bool reboot);
}
'@

try {
$set = [FD]::SetupDiCreateDeviceInfoList([IntPtr]::Zero, [IntPtr]::Zero)
$dev = New-Object FD+DEVINFO; $dev.cbSize = [Runtime.InteropServices.Marshal]::SizeOf($dev)
if (-not [FD]::SetupDiOpenDeviceInfo($set, $InstanceId, [IntPtr]::Zero, 0, [ref]$dev)) { throw "OpenDeviceInfo failed $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }

$p = New-Object FD+INSTPARAMS; $p.cbSize = [Runtime.InteropServices.Marshal]::SizeOf($p)
if (-not [FD]::SetupDiGetDeviceInstallParams($set, [ref]$dev, [ref]$p)) { throw "GetInstallParams failed $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
$p.Flags = $p.Flags -bor 0x00010000
$p.FlagsEx = $p.FlagsEx -bor 0x00000800
$p.DriverPath = $inf.FullName
if (-not [FD]::SetupDiSetDeviceInstallParams($set, [ref]$dev, [ref]$p)) { throw "SetInstallParams failed $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
$SPDIT_CLASSDRIVER = 1
if (-not [FD]::SetupDiBuildDriverInfoList($set, [ref]$dev, $SPDIT_CLASSDRIVER)) { throw "BuildDriverInfoList failed $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
$pick = $null; $i = 0
while ($true) {
  $r = New-Object FD+DRVINFO; $r.cbSize = [Runtime.InteropServices.Marshal]::SizeOf($r)
  if (-not [FD]::SetupDiEnumDriverInfo($set, [ref]$dev, $SPDIT_CLASSDRIVER, $i, [ref]$r)) { break }
  "  Candidate[$i] $($r.Description) / $($r.ProviderName)"
  if (-not $pick -and $r.Description -eq 'Android Composite ADB Interface') { $pick = $r }
  $i++
}
if (-not $pick) { throw 'Missing Android Composite ADB Interface' }
if ($List) { 'LIST OK (no changes)'; return }

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Administrator required' }
if (-not [FD]::SetupDiSetSelectedDriver($set, [ref]$dev, [ref]$pick)) { throw "SetSelectedDriver failed $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
$reboot = $false
if (-not [FD]::DiInstallDevice([IntPtr]::Zero, $set, [ref]$dev, [ref]$pick, 0, [ref]$reboot)) { throw "DiInstallDevice failed $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
"DONE driver bound reboot=$reboot"
} finally {
  if ($set -and $set -ne [IntPtr](-1)) { [void][FD]::SetupDiDestroyDeviceInfoList($set) }
}
