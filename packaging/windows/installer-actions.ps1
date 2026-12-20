<#
.SYNOPSIS
  Registers or removes cargo-cleanup's daily CargoBuildPrune scheduled task.

.DESCRIPTION
  Called by the Inno Setup installer:
  - stop:      before files are overwritten (if the daily task is running).
  - install:   after files are installed; registers the daily task pointing at
               the installed script with the default repo roots (~\git), removes
               an old standalone copy in ~\.cargo and creates ~\.cargo\config.toml
               from the example when the user has none.
  - uninstall: stops and unregisters the task. The user's ~\.cargo\config.toml is
               left in place.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('stop', 'install', 'uninstall')]
    [string]$Action,
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'cargo-cleanup'),
    [string[]]$RepoRoots = @(Join-Path $env:USERPROFILE 'git'),
    [string]$At = '4am'
)
$ErrorActionPreference = 'Stop'
$taskName = 'CargoBuildPrune'

function Stop-Prune {
    if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) {
        Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    }
}

switch ($Action) {
    'stop' {
        Stop-Prune
    }
    'install' {
        Stop-Prune
        $script = Join-Path $InstallDir 'cargo-build-prune.ps1'
        $roots = ($RepoRoots | ForEach-Object { "'$_'" }) -join ','
        $arg = "-NoProfile -WindowStyle Hidden -File `"$script`" -RepoRoots $roots"
        $ps = Get-Command pwsh -ErrorAction SilentlyContinue
        if (-not $ps) { $ps = Get-Command powershell }
        $taskAction = New-ScheduledTaskAction -Execute $ps.Source -Argument $arg
        $trigger = New-ScheduledTaskTrigger -Daily -At $At
        $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 1)
        Register-ScheduledTask -TaskName $taskName -Action $taskAction -Trigger $trigger -Settings $settings -Force | Out-Null

        $old = Join-Path $env:USERPROFILE '.cargo\cargo-build-prune.ps1'
        if (Test-Path $old) { Remove-Item $old }
        $cfg = Join-Path $env:USERPROFILE '.cargo\config.toml'
        if (-not (Test-Path $cfg)) {
            New-Item -ItemType Directory -Force (Split-Path $cfg) | Out-Null
            Copy-Item (Join-Path $InstallDir 'cargo-config.example.toml') $cfg
        }
    }
    'uninstall' {
        Stop-Prune
        if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
        }
    }
}
