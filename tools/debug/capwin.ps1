# Captures a window by process name with PrintWindow (works for background borderless DirectX windows).
# Saves at half size; -Full keeps the window's resolution (release screenshots).
param([string]$ProcName = "SB-Win64-Shipping", [string]$Out, [switch]$Full)
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class CapWin {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
"@
[void][CapWin]::SetProcessDPIAware()
$p = Get-Process -Name $ProcName -ErrorAction Stop | Select-Object -First 1
$h = $p.MainWindowHandle
$r = New-Object CapWin+RECT
[void][CapWin]::GetClientRect($h, [ref]$r)
$w = $r.R - $r.L; $hh = $r.B - $r.T
$bmp = New-Object System.Drawing.Bitmap $w, $hh
$g = [System.Drawing.Graphics]::FromImage($bmp)
$hdc = $g.GetHdc()
$ok = [CapWin]::PrintWindow($h, $hdc, 3)
$g.ReleaseHdc($hdc); $g.Dispose()
if ($Full) { $small = $bmp } else { $small = New-Object System.Drawing.Bitmap $bmp, ([int]($w / 2)), ([int]($hh / 2)) }
$small.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png); $small.Dispose(); if (-not $Full) { $bmp.Dispose() }
"$ok ${w}x$hh -> $Out"
