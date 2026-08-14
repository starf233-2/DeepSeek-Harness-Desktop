param()
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class SplashWin {
  public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
  [DllImport("user32.dll")]
  public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  public static extern int GetWindowText(IntPtr hWnd, System.Text.StringBuilder lpString, int nMaxCount);
  [DllImport("user32.dll")]
  public static extern bool IsWindowVisible(IntPtr hWnd);
  public static bool FindTitle(string title) {
    bool found = false;
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      if (!found && IsWindowVisible(h)) {
        var sb = new System.Text.StringBuilder(256);
        GetWindowText(h, sb, 256);
        if (sb.ToString() == title) { found = true; return false; }
      }
      return true;
    }, IntPtr.Zero);
    return found;
  }
}
'@

$f = New-Object System.Windows.Forms.Form
$f.Text = "DSH_EXTRACTING"          # ASCII title; only used as the form's own caption
$f.ClientSize = New-Object System.Drawing.Size(380, 100)
$f.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$f.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
$f.TopMost = $true
$f.MaximizeBox = $false
$f.MinimizeBox = $false
$f.ShowInTaskbar = $false

$lbl = New-Object System.Windows.Forms.Label
$lbl.Text = "正在解压资源，请稍候..."
$lbl.Font = New-Object System.Drawing.Font("Microsoft YaHei", 11)
$lbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$lbl.Dock = [System.Windows.Forms.DockStyle]::Fill
$f.Controls.Add($lbl)

$started = Get-Date
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 400
$timer.Add_Tick({
  if ([SplashWin]::FindTitle("DeepSeek Harness")) { $timer.Stop(); $f.Close() }
  elseif (((Get-Date) - $started).TotalSeconds -gt 300) { $timer.Stop(); $f.Close() }
})
$timer.Start()

[System.Windows.Forms.Application]::Run($f)
