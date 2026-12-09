# Registers the two scheduled tasks for the current user (no admin needed).
# Re-run any time to update them; run uninstall.ps1 to remove them.
$ErrorActionPreference = "Stop"
$script = Join-Path $PSScriptRoot "dimmer.ps1"
$config = Join-Path $PSScriptRoot "config.json"
if (-not (Test-Path $config)) {
    Copy-Item (Join-Path $PSScriptRoot "config.example.json") $config
    Write-Host "Created config.json from config.example.json - edit latitude/longitude for your location."
}

$taskPath = "\SunsetDimmer\"
$user = "$env:USERDOMAIN\$env:USERNAME"
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 2) -MultipleInstances IgnoreNew
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
function New-DimAction($mode) {
    # conhost --headless keeps the console window from flashing every 5 minutes
    New-ScheduledTaskAction -Execute "conhost.exe" `
        -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`" -Mode $mode"
}

# Every 5 minutes: evening ramp, night off, sunrise reset
$tick = New-ScheduledTaskTrigger -Once -At (Get-Date).Date -RepetitionInterval (New-TimeSpan -Minutes 5)
Register-ScheduledTask -TaskName "Evening ramp" -TaskPath $taskPath -Action (New-DimAction tick) -Trigger $tick `
    -Settings $settings -Principal $principal -Force `
    -Description "sunset-dimmer: ramps monitor brightness down from sunset to bedtime." | Out-Null

# On logon and on wake from sleep
$logon = New-ScheduledTaskTrigger -AtLogOn -User $user
$logon.Delay = "PT15S"
$cls = Get-CimClass -Namespace Root/Microsoft/Windows/TaskScheduler -ClassName MSFT_TaskEventTrigger
$wake = New-CimInstance -CimClass $cls -ClientOnly
$wake.Enabled = $true
$wake.Delay = "PT15S"
$wake.Subscription = "<QueryList><Query Id='0' Path='System'><Select Path='System'>*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]</Select></Query></QueryList>"
Register-ScheduledTask -TaskName "Morning reset" -TaskPath $taskPath -Action (New-DimAction wake) -Trigger @($logon, $wake) `
    -Settings $settings -Principal $principal -Force `
    -Description "sunset-dimmer: restores brightness on logon/wake in the daytime." | Out-Null

Get-ScheduledTask -TaskPath $taskPath | Select-Object TaskName, State | Format-Table -AutoSize
Write-Host "Installed. Preview today's schedule with: .\dimmer.ps1 -DryRun"
