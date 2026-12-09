# sunset-dimmer: dims external monitors over DDC/CI from sunset to bedtime.
#   - Daytime: does nothing (manual changes are respected)
#   - Sunset -> offTime: ramps brightness from maxBrightness down to 0
#   - offTime -> morningTime: brightness 0
#   - At sunrise (once a day, for PCs left on overnight): back to maxBrightness
#   - On logon/wake between morningTime and sunset: back to maxBrightness
# Settings live in config.json (copy config.example.json).
# Usage: dimmer.ps1 -Mode tick|wake [-At "2026-12-09 19:30"] [-DryRun]
param(
    [ValidateSet("tick", "wake")] [string]$Mode = "tick",
    [string]$At,
    [switch]$DryRun
)

$configPath = Join-Path $PSScriptRoot "config.json"
if (-not (Test-Path $configPath)) { $configPath = Join-Path $PSScriptRoot "config.example.json" }
$cfg = Get-Content $configPath -Raw | ConvertFrom-Json

$Lat = [double]$cfg.latitude; $Lon = [double]$cfg.longitude   # longitude: east positive
$MaxBrightness = [int]$cfg.maxBrightness
$OffTime = [TimeSpan]$cfg.offTime
$MorningTime = [TimeSpan]$cfg.morningTime
$LogFile = Join-Path $PSScriptRoot "dimmer.log"
$StateFile = Join-Path $PSScriptRoot "last-morning-reset.txt"

$now = if ($At) { [datetime]$At } else { Get-Date }

function Get-SunTime([datetime]$date, [int]$sign) {
    # NOAA approximation; returns local sunrise ($sign=1) or sunset ($sign=-1) for $date
    $n = $date.DayOfYear
    $g = 2 * [math]::PI / 365 * ($n - 1)
    $eq = 229.18 * (0.000075 + 0.001868 * [math]::Cos($g) - 0.032077 * [math]::Sin($g) - 0.014615 * [math]::Cos(2 * $g) - 0.040849 * [math]::Sin(2 * $g))
    $decl = 0.006918 - 0.399912 * [math]::Cos($g) + 0.070257 * [math]::Sin($g) - 0.006758 * [math]::Cos(2 * $g) + 0.000907 * [math]::Sin(2 * $g) - 0.002697 * [math]::Cos(3 * $g) + 0.00148 * [math]::Sin(3 * $g)
    $latR = $Lat * [math]::PI / 180
    $cosHa = [math]::Cos(90.833 * [math]::PI / 180) / ([math]::Cos($latR) * [math]::Cos($decl)) - [math]::Tan($latR) * [math]::Tan($decl)
    $ha = [math]::Acos($cosHa) * 180 / [math]::PI
    $utcMin = 720 - 4 * ($Lon + $sign * $ha) - $eq
    $utc = [datetime]::SpecifyKind($date.Date, [DateTimeKind]::Utc).AddMinutes($utcMin)
    return [TimeZoneInfo]::ConvertTimeFromUtc($utc, [TimeZoneInfo]::Local)
}

$sunrise = Get-SunTime $now 1
$sunset = Get-SunTime $now -1
$t = $now.TimeOfDay
$target = $null
$today = $now.ToString('yyyy-MM-dd')
$lastReset = if (Test-Path $StateFile) { (Get-Content $StateFile -Raw).Trim() } else { "" }
$isMorningReset = $false

if ($t -ge $OffTime -or $t -lt $MorningTime) {
    $target = 0
} elseif ($now -ge $sunset) {
    $total = ($now.Date + $OffTime - $sunset).TotalMinutes
    $left = ($now.Date + $OffTime - $now).TotalMinutes
    $target = [int][math]::Round($MaxBrightness * [math]::Max([double]0, [math]::Min([double]1, [double]$left / [math]::Max([double]1, [double]$total))))
} elseif ($Mode -eq "wake") {
    $target = $MaxBrightness; $isMorningReset = $true
} elseif ($now -ge $sunrise -and $lastReset -ne $today) {
    # PC stayed on overnight: one reset per day at sunrise, then manual changes are respected
    $target = $MaxBrightness; $isMorningReset = $true
}

$info = "sunrise $($sunrise.ToString('HH:mm')) sunset $($sunset.ToString('HH:mm'))"
if ($null -eq $target) { if ($DryRun) { "$now | $info | no change" }; return }

if ($DryRun) { "$now | $info | mode $Mode -> brightness $target$(if ($isMorningReset) {' (morning reset)'})"; return }

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;
public static class DdcDim {
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct PM { public IntPtr h; [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string d; }
    delegate bool EP(IntPtr m, IntPtr dc, IntPtr r, IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr dc, IntPtr c, EP cb, IntPtr p);
    [DllImport("dxva2.dll")] static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr m, out uint n);
    [DllImport("dxva2.dll")] static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr m, uint n, [Out] PM[] a);
    [DllImport("dxva2.dll")] static extern bool DestroyPhysicalMonitors(uint n, PM[] a);
    [DllImport("dxva2.dll")] static extern bool GetVCPFeatureAndVCPFeatureReply(IntPtr h, byte c, IntPtr t, out uint cur, out uint max);
    [DllImport("dxva2.dll")] static extern bool SetVCPFeature(IntPtr h, byte c, uint v);
    // returns "old->new" per monitor
    public static string SetBrightness(uint v) {
        var res = new List<string>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (m, a, b, c) => {
            uint n; if (GetNumberOfPhysicalMonitorsFromHMONITOR(m, out n) && n > 0) {
                var arr = new PM[n];
                if (GetPhysicalMonitorsFromHMONITOR(m, n, arr)) {
                    foreach (var pm in arr) {
                        uint cur, max;
                        if (GetVCPFeatureAndVCPFeatureReply(pm.h, 0x10, IntPtr.Zero, out cur, out max)) {
                            if (cur != v) res.Add(cur + "->" + v + (SetVCPFeature(pm.h, 0x10, v) ? "" : " FAILED"));
                        } else res.Add("read failed");
                    }
                    DestroyPhysicalMonitors(n, arr);
                }
            }
            return true;
        }, IntPtr.Zero);
        return string.Join(", ", res);
    }
}
"@

$result = [DdcDim]::SetBrightness([uint32]$target)
if ($isMorningReset) { Set-Content $StateFile $today }
if ($result) {
    "$($now.ToString('yyyy-MM-dd HH:mm')) [$Mode] $info brightness $result$(if ($isMorningReset) {' (morning reset)'})" | Add-Content $LogFile
    # keep the log short
    $lines = Get-Content $LogFile; if ($lines.Count -gt 500) { $lines | Select-Object -Last 300 | Set-Content $LogFile }
}
