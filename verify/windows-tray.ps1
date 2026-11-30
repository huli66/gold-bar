param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string]$Version)
$ErrorActionPreference = "Stop"

$info = (Get-Item -LiteralPath $Exe).VersionInfo
if ($info.FileVersion -ne $Version -or $info.ProductVersion -ne $Version) {
    throw "Wrong EXE version: $($info.FileVersion), $($info.ProductVersion), expected $Version"
}

Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class TrayWindow {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string name);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern uint GetMenuItemID(IntPtr menu, int index);
    [DllImport("user32.dll")] public static extern int GetMenuItemCount(IntPtr menu);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetMenuString(IntPtr menu, uint item, StringBuilder text, int count, uint flags);
    public static IntPtr Find(string cls, uint pid) {
        IntPtr hwnd = IntPtr.Zero;
        while ((hwnd = FindWindowEx(IntPtr.Zero, hwnd, cls, null)) != IntPtr.Zero) {
            uint owner;
            GetWindowThreadProcessId(hwnd, out owner);
            if (owner == pid) return hwnd;
        }
        return IntPtr.Zero;
    }
}
'@

$app = Start-Process -FilePath $Exe -PassThru
function Wait-Window([string]$class) {
    $limit = [DateTime]::UtcNow.AddSeconds(15)
    do {
        if ($app.HasExited) { throw "GoldBar exited with code $($app.ExitCode)" }
        $handle = [TrayWindow]::Find($class, $app.Id)
        if ($handle -ne [IntPtr]::Zero) { return $handle }
        Start-Sleep -Milliseconds 200
    } while ([DateTime]::UtcNow -lt $limit)
    throw "GoldBar did not create window $class"
}

function Invoke-TrayItem([string]$title) {
    [void][TrayWindow]::PostMessage($tray, 0x401, [IntPtr]100, [IntPtr]0x205)
    $popup = Wait-Window '#32768'
    $menu = [TrayWindow]::SendMessage($popup, 0x1E1, [IntPtr]::Zero, [IntPtr]::Zero)
    $commands = @{}
    for ($i = 0; $i -lt [TrayWindow]::GetMenuItemCount($menu); $i++) {
        $label = [Text.StringBuilder]::new(256)
        [void][TrayWindow]::GetMenuString($menu, $i, $label, 256, 0x400)
        $commands[$label.ToString()] = [TrayWindow]::GetMenuItemID($menu, $i)
    }
    foreach ($prefix in '浙商积存金','黄金9999','伦敦金','推送：','手动刷新','退出') {
        if (!($commands.Keys -like "$prefix*")) { throw "Missing tray item $prefix" }
    }
    if ($commands.Keys -like '登录时启动*') { throw 'Unexpected Mac login item' }
    [void][TrayWindow]::SendMessage($tray, 0x1F, [IntPtr]::Zero, [IntPtr]::Zero) # WM_CANCELMODE
    [void][TrayWindow]::PostMessage($tray, 0x111, [IntPtr]::new($commands[$title]), [IntPtr]::Zero)
}

try {
    $tray = Wait-Window 'SystrayClass'
    Start-Sleep -Seconds 1
    Invoke-TrayItem '手动刷新'
    Invoke-TrayItem '退出'
    if (!$app.WaitForExit(10000) -or $app.ExitCode -ne 0) { throw 'Tray quit failed' }
    Write-Output "Verified GoldBar $Version tray, refresh and quit"
} finally {
    if (-not $app.HasExited) { $app.Kill(); $app.WaitForExit() }
}
