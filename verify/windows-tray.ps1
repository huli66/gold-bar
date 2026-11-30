param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = "Stop"

Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class TrayWindow {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string name);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);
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

try {
    $tray = Wait-Window 'SystrayClass'
    # The real tray window handles the same callback used for a right click.
    Start-Sleep -Seconds 1
    [void][TrayWindow]::PostMessage($tray, 0x401, [IntPtr]100, [IntPtr]0x205)
    $popup = Wait-Window '#32768'
    $menu = [TrayWindow]::SendMessage($popup, 0x1E1, [IntPtr]::Zero, [IntPtr]::Zero)
    $labels = for ($i = 0; $i -lt [TrayWindow]::GetMenuItemCount($menu); $i++) {
        $label = [Text.StringBuilder]::new(256)
        [void][TrayWindow]::GetMenuString($menu, $i, $label, 256, 0x400)
        $label.ToString()
    }
    if ('退出' -notin $labels -or '手动刷新' -notin $labels -or $labels -match '登录时启动') {
        throw "Unexpected tray menu: $labels"
    }
    Write-Output "Verified packaged Windows tray menu: $labels"
} finally {
    if (-not $app.HasExited) { $app.Kill(); $app.WaitForExit() }
}
