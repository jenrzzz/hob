# Runs for as long as you are signed in (install.ps1's task starts it), and
# tells hob which app is in front on this PC. What it does is in Desk.cs.
# Ignore: the USB ids of keyboards and mice that are not a person at the desk;
# these are a JetKVM's own, and the Logitech receiver it can pass itself off as.
param([string]$Ignore = 'VID_1D6B&PID_0104,VID_046D&PID_C52B')
$ErrorActionPreference = 'Stop'
$log = Join-Path $PSScriptRoot 'desk.log'
function Note($text) { Add-Content -Path $log -Value ("{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date), $text) }

# One at a time: stopping the task does not reach the powershell under conhost.
$mutex = New-Object System.Threading.Mutex($false, 'Local\HobDesk')
try { $mine = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $mine = $true }
if (-not $mine) { Note 'another is running'; exit 0 }
try {
    $config = Get-Content (Join-Path $PSScriptRoot 'config.json') -Raw | ConvertFrom-Json
    $libraries = 'System.Windows.Forms', 'System.Web.Extensions'
    $libraries | ForEach-Object { Add-Type -AssemblyName $_ }
    Add-Type -Path (Join-Path $PSScriptRoot 'Desk.cs'), (Join-Path $PSScriptRoot 'Firefox.cs') -ReferencedAssemblies $libraries
    $watcher = New-Object HobDesk.Watcher($config.url, $config.token, $Ignore, $log)
    [System.Windows.Forms.Application]::Run()
    exit 0
} catch {
    Note "died: $_"
    exit 1
}
