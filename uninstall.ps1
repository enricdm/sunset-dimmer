# Removes the scheduled tasks created by install.ps1. Leaves your files and monitor settings alone.
$taskPath = "\SunsetDimmer\"
Get-ScheduledTask -TaskPath $taskPath -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false
Write-Host "Scheduled tasks removed."
