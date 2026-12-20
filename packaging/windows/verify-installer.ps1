<#
.SYNOPSIS
  Verifies the cargo-cleanup Windows installer on a clean CI user.

.DESCRIPTION
  Installs the release installer silently, checks the installed files,
  Apps & features entry, daily CargoBuildPrune scheduled task and config
  handling, reinstalls over the existing install, then uninstalls and checks
  that the task and installed files are gone while ~/.cargo/config.toml is
  preserved.

  It refuses to run when cargo-cleanup (or its scheduled task) is already
  installed so it cannot overwrite a developer's installation.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Installer,

    [Parameter(Mandatory = $true)]
    [string]$Version
)

$ErrorActionPreference = 'Stop'

function Assert {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "ASSERT FAILED: $Message" }
    Write-Host "PASS: $Message"
}

function Get-Sha256 {
    param([string]$Path)
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$installDir = Join-Path $env:LOCALAPPDATA 'cargo-cleanup'
$uninst = Join-Path $installDir 'unins000.exe'
$arpKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{FC6DEBF9-9099-4747-B6E5-91ABA41B1D98}_is1'
$taskName = 'CargoBuildPrune'
$cargoDir = Join-Path $env:USERPROFILE '.cargo'
$config = Join-Path $cargoDir 'config.toml'
$oldCopy = Join-Path $cargoDir 'cargo-build-prune.ps1'
$exampleConfig = Join-Path $repoRoot 'cargo-config.example.toml'
$sourceScript = Join-Path $repoRoot 'windows\cargo-build-prune.ps1'
$sourceActions = Join-Path $repoRoot 'packaging\windows\installer-actions.ps1'

Assert (Test-Path -LiteralPath $Installer) "installer exists: $Installer"
Assert (Test-Path -LiteralPath $exampleConfig) 'example config exists in repo'
Assert (Test-Path -LiteralPath $sourceScript) 'prune script exists in repo'
Assert (Test-Path -LiteralPath $sourceActions) 'installer-actions.ps1 exists in repo'
if (Test-Path -LiteralPath $arpKey) { throw 'cargo-cleanup is already installed (ARP entry exists); uninstall it before verifying the installer.' }
if (Test-Path -LiteralPath $installDir) { throw 'cargo-cleanup install directory already exists; remove it before verifying the installer.' }
if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) {
    throw "scheduled task $taskName already exists; unregister it before verifying the installer."
}

$configExisted = Test-Path -LiteralPath $config
$configHashBefore = if ($configExisted) { Get-Sha256 $config } else { $null }
$cargoDirExisted = Test-Path -LiteralPath $cargoDir
$oldExisted = Test-Path -LiteralPath $oldCopy
$oldBytes = if ($oldExisted) { [System.IO.File]::ReadAllBytes($oldCopy) } else { $null }
if (-not $oldExisted) {
    New-Item -ItemType Directory -Force -Path $cargoDir | Out-Null
    Set-Content -LiteralPath $oldCopy -Value '# old standalone copy used by verify-installer' -Encoding ascii
}

$logDir = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { $env:TEMP }
$installLog = Join-Path $logDir ("cargo-cleanup-install-" + [guid]::NewGuid().ToString('N') + '.log')
$uninstallLog = Join-Path $logDir ("cargo-cleanup-uninstall-" + [guid]::NewGuid().ToString('N') + '.log')
$installed = $false

function Invoke-Installer {
    param([string]$LogPath)
    $p = Start-Process -FilePath $Installer `
        -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=$LogPath" `
        -Wait -PassThru
    return $p.ExitCode
}

function Assert-InstalledState {
    Assert (Test-Path -LiteralPath (Join-Path $installDir 'cargo-build-prune.ps1')) 'prune script installed'
    Assert ((Get-Sha256 (Join-Path $installDir 'cargo-build-prune.ps1')) -eq (Get-Sha256 $sourceScript)) 'installed prune script matches repo'
    Assert ((Get-Sha256 (Join-Path $installDir 'cargo-config.example.toml')) -eq (Get-Sha256 $exampleConfig)) 'installed example config matches repo'
    Assert ((Get-Sha256 (Join-Path $installDir 'installer-actions.ps1')) -eq (Get-Sha256 $sourceActions)) 'installed installer-actions.ps1 matches repo'
    Assert (Test-Path -LiteralPath (Join-Path $installDir 'docs\README.md')) 'README docs installed'
    Assert (Test-Path -LiteralPath (Join-Path $installDir 'docs\LICENSE')) 'LICENSE docs installed'
    Assert (Test-Path -LiteralPath $uninst) 'uninstaller installed'

    $arp = Get-ItemProperty -Path $arpKey -ErrorAction SilentlyContinue
    Assert ($null -ne $arp) 'Apps & features entry exists'
    Assert ($arp.DisplayName -eq "cargo-cleanup $Version") "DisplayName is cargo-cleanup $Version (got $($arp.DisplayName))"
    Assert ($arp.DisplayVersion -eq $Version) "DisplayVersion is $Version (got $($arp.DisplayVersion))"
    Assert ($arp.Publisher -eq 'WentTheFox') "Publisher is WentTheFox (got $($arp.Publisher))"
    Assert ($arp.PSChildName -eq '{FC6DEBF9-9099-4747-B6E5-91ABA41B1D98}_is1') 'ARP product code matches the installer AppId'

    $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    Assert ($null -ne $task) 'CargoBuildPrune scheduled task exists'
    Assert ($task.Actions[0].Arguments -like "*$installDir\cargo-build-prune.ps1*") 'task runs the installed prune script'
    Assert ($task.Actions[0].Arguments -like "*-RepoRoots*$env:USERPROFILE\git*") 'task uses the default ~/git repo root'
    Assert ($task.Triggers[0].StartBoundary -match 'T04:00:00') 'task trigger is daily at 04:00'
    Assert (-not (Test-Path -LiteralPath $oldCopy)) 'old standalone ~/.cargo/cargo-build-prune.ps1 copy was removed'

    Assert (Test-Path -LiteralPath $config) '~/.cargo/config.toml exists'
    if ($configExisted) {
        Assert ((Get-Sha256 $config) -eq $configHashBefore) 'existing ~/.cargo/config.toml was not modified'
    } else {
        Assert ((Get-Sha256 $config) -eq (Get-Sha256 $exampleConfig)) '~/.cargo/config.toml was created from the example config'
    }
}

try {
    $code = Invoke-Installer $installLog
    $installed = $true
    Assert ($code -eq 0) "silent install exit code 0 (got $code)"
    Assert-InstalledState

    $code = Invoke-Installer $installLog
    Assert ($code -eq 0) "reinstall over existing exit code 0 (got $code)"
    Assert-InstalledState

    $p = Start-Process -FilePath $uninst `
        -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=$uninstallLog" `
        -Wait -PassThru
    Assert ($p.ExitCode -eq 0) "silent uninstall exit code 0 (got $($p.ExitCode))"
    $installed = $false

    $leftovers = @(Get-ChildItem -LiteralPath $installDir -Recurse -Force -ErrorAction SilentlyContinue)
    Assert ($leftovers.Count -eq 0) 'installed files removed by uninstall'
    Assert (-not (Test-Path -LiteralPath $arpKey)) 'Apps & features entry removed by uninstall'
    Assert ($null -eq (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue)) 'CargoBuildPrune scheduled task removed by uninstall'
    Assert (Test-Path -LiteralPath $config) '~/.cargo/config.toml preserved after uninstall'
    if ($configExisted) {
        Assert ((Get-Sha256 $config) -eq $configHashBefore) 'existing ~/.cargo/config.toml unchanged after uninstall'
    } else {
        Assert ((Get-Sha256 $config) -eq (Get-Sha256 $exampleConfig)) 'created ~/.cargo/config.toml preserved after uninstall'
    }
    Write-Host "cargo-cleanup $Version installer verified."
} finally {
    if ($installed -or (Test-Path -LiteralPath $uninst)) {
        if (Test-Path -LiteralPath $uninst) {
            Start-Process -FilePath $uninst -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -Wait | Out-Null
        }
        if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $installDir) { Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $arpKey) { Remove-Item -LiteralPath $arpKey -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if ($oldExisted) {
        if (Test-Path -LiteralPath $oldCopy) { Remove-Item -LiteralPath $oldCopy -Force -ErrorAction SilentlyContinue }
        if ($null -ne $oldBytes) { [System.IO.File]::WriteAllBytes($oldCopy, $oldBytes) }
    } elseif (Test-Path -LiteralPath $oldCopy) {
        Remove-Item -LiteralPath $oldCopy -Force -ErrorAction SilentlyContinue
    }
    if (-not $configExisted -and (Test-Path -LiteralPath $config)) {
        Remove-Item -LiteralPath $config -Force -ErrorAction SilentlyContinue
    }
    if (-not $cargoDirExisted -and (Test-Path -LiteralPath $cargoDir) -and -not (Get-ChildItem -LiteralPath $cargoDir -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $cargoDir -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $installLog) { Remove-Item -LiteralPath $installLog -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $uninstallLog) { Remove-Item -LiteralPath $uninstallLog -Force -ErrorAction SilentlyContinue }
}
