<#
Installs the desk helper on a Windows PC, for the person signed in to it. In PowerShell:

  irm __HOB_URL__/desk/install.ps1 | iex

It asks for a code from the Hob app: More, My day, Add a computer. To remove it:

  & "$env:LOCALAPPDATA\hob-desk\install.ps1" -Remove
#>
param([switch]$Remove, [string]$Code = $env:HOB_CODE)
& {
    param($Remove, $Code)
    $ErrorActionPreference = 'Stop'
    $url = '__HOB_URL__'
    $folder = Join-Path $env:LOCALAPPDATA 'hob-desk'
    $task = @{ TaskPath = '\Hob\'; TaskName = 'Desk helper' }

    # Stopping the task leaves the powershell under conhost running.
    if (Get-ScheduledTask @task -ErrorAction SilentlyContinue) { Stop-ScheduledTask @task }
    Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
        Where-Object { $_.CommandLine -like '*hob-desk\desk.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

    if ($Remove) {
        if (Get-ScheduledTask @task -ErrorAction SilentlyContinue) { Unregister-ScheduledTask @task -Confirm:$false }
        if (Test-Path $folder) { Remove-Item $folder -Recurse -Force }
        'Removed. Remove this PC in the Hob app too.'
        return
    }

    New-Item -ItemType Directory -Force $folder | Out-Null
    foreach ($file in 'Desk.cs', 'Firefox.cs', 'desk.ps1', 'install.ps1') {
        Invoke-WebRequest "$url/desk/$file" -UseBasicParsing -OutFile (Join-Path $folder $file)
    }

    # Already paired: this is an update, unless a code is given.
    $config = Join-Path $folder 'config.json'
    if ($Code -or -not (Test-Path $config)) {
        if (-not $Code) { $Code = Read-Host 'Code from the Hob app' }
        $body = @{ code = $Code; name = $env:COMPUTERNAME.ToLower(); platform = 'windows' } | ConvertTo-Json
        try { $paired = Invoke-RestMethod "$url/v1/computers/pair" -Method Post -ContentType 'application/json' -Body $body }
        catch { throw "hob said no: $(if ($_.ErrorDetails) { $_.ErrorDetails.Message } else { $_ })" }
        @{ url = $url; token = $paired.token } | ConvertTo-Json | Set-Content $config -Encoding ASCII
    }

    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name   # $env:USERDOMAIN is WORKGROUP over ssh
    # conhost --headless keeps a console window from showing.
    $action = New-ScheduledTaskAction -Execute 'conhost.exe' -WorkingDirectory $folder `
        -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$folder\desk.ps1`""
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask @task -Force -Action $action -Settings $settings `
        -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $user) `
        -Principal (New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited) | Out-Null
    Start-ScheduledTask @task
    "This PC now tells hob which app is in front, while your presence or log is on."
    "If you turn on browsing in the Hob app, it also tells hob which sites Firefox has been to."
    "Its log: $folder\desk.log"
} $Remove $Code
