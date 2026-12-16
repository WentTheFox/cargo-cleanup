# Registers the daily CargoBuildPrune scheduled task pointing at the script in this checkout,
# and removes an older standalone copy in ~\.cargo if there is one. Safe to re-run. No admin rights needed.
param([string[]]$RepoRoots = @(Join-Path $env:USERPROFILE 'git'), [string]$At = '4am')
$script = Join-Path $PSScriptRoot 'cargo-build-prune.ps1'
$roots = ($RepoRoots | ForEach-Object { "'$_'" }) -join ','
$arg = "-NoProfile -WindowStyle Hidden -File `"$script`" -RepoRoots $roots"
$ps = Get-Command pwsh -ErrorAction SilentlyContinue
if (-not $ps) { $ps = Get-Command powershell }
$action = New-ScheduledTaskAction -Execute $ps.Source -Argument $arg
$trigger = New-ScheduledTaskTrigger -Daily -At $At
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 1)
Register-ScheduledTask -TaskName 'CargoBuildPrune' -Action $action -Trigger $trigger -Settings $settings -Force | Select-Object TaskName, State
$old = "$env:USERPROFILE\.cargo\cargo-build-prune.ps1"
if (Test-Path $old) { Remove-Item $old; "removed old copy $old" }
$cfg = "$env:USERPROFILE\.cargo\config.toml"
if (-not (Test-Path $cfg)) { Copy-Item (Join-Path $PSScriptRoot '..\cargo-config.example.toml') $cfg; "created $cfg" } else { "$cfg exists, left alone (see cargo-config.example.toml)" }
