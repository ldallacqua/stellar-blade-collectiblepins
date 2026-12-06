# Resolves offsets inside UE4SS.dll (from tools/debug/dmp.js) to function names with UE4SS.pdb,
# through Windows' own dbghelp.dll.
# Usage: powershell -ExecutionPolicy Bypass -File tools\debug\sym.ps1 0xdefce3 0x469bb ...
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Offsets,
      [string]$Dll = "C:\Program Files (x86)\Steam\steamapps\common\StellarBlade\SB\Binaries\Win64\ue4ss\UE4SS.dll")
$src = @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class Sym {
  [DllImport("dbghelp.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  public static extern bool SymInitializeW(IntPtr h, string path, bool invade);
  [DllImport("dbghelp.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  public static extern ulong SymLoadModuleExW(IntPtr h, IntPtr file, string image, string module, ulong baseOfDll, uint size, IntPtr data, uint flags);
  [DllImport("dbghelp.dll", SetLastError=true)]
  public static extern uint SymSetOptions(uint o);
  [DllImport("dbghelp.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  public static extern bool SymFromAddrW(IntPtr h, ulong addr, out ulong disp, IntPtr info);
  [DllImport("dbghelp.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  public static extern bool SymGetLineFromAddrW64(IntPtr h, ulong addr, out uint disp, ref IMAGEHLP_LINEW64 line);
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct IMAGEHLP_LINEW64 { public uint SizeOfStruct; public IntPtr Key; public uint LineNumber; public IntPtr FileName; public ulong Address; }
  public static string Name(IntPtr h, ulong addr) {
    int max = 1024;
    IntPtr p = Marshal.AllocHGlobal(88 + max * 2);
    try {
      for (int i = 0; i < 88 + max * 2; i++) Marshal.WriteByte(p, i, 0);
      Marshal.WriteInt32(p, 0, 88);          // SizeOfStruct (SYMBOL_INFOW without the name)
      Marshal.WriteInt32(p, 80, max);        // MaxNameLen
      ulong disp;
      if (!SymFromAddrW(h, addr, out disp, p)) return "?";
      string name = Marshal.PtrToStringUni(new IntPtr(p.ToInt64() + 84));
      var line = new IMAGEHLP_LINEW64(); line.SizeOfStruct = (uint)Marshal.SizeOf(typeof(IMAGEHLP_LINEW64));
      uint ld; string where = "";
      if (SymGetLineFromAddrW64(h, addr, out ld, ref line)) where = "  " + Marshal.PtrToStringUni(line.FileName) + ":" + line.LineNumber;
      return name + "+0x" + disp.ToString("x") + where;
    } finally { Marshal.FreeHGlobal(p); }
  }
}
"@
Add-Type -TypeDefinition $src
$h = [IntPtr]1234
[void][Sym]::SymSetOptions(0x2 -bor 0x10)   # UNDNAME | LOAD_LINES
if (-not [Sym]::SymInitializeW($h, (Split-Path $Dll), $false)) { throw "SymInitialize failed" }
$base = [uint64]0x180000000
$b = [Sym]::SymLoadModuleExW($h, [IntPtr]::Zero, $Dll, "UE4SS", $base, 0, [IntPtr]::Zero, 0)
if ($b -eq 0) { throw ("SymLoadModuleEx failed, error " + [Runtime.InteropServices.Marshal]::GetLastWin32Error()) }
foreach ($o in $Offsets) {
  $off = [Convert]::ToUInt64(($o -replace '^0x', ''), 16)
  "{0,-10} {1}" -f $o, [Sym]::Name($h, $base + $off)
}
