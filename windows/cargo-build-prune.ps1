# Keeps cargo disk use in check:
#  1) shared build dir (<CARGO_HOME>\build): if over MaxGB, delete least recently written
#     entries until under TargetGB
#  2) per-project target dirs under RepoRoots: delete any target dir not built in MaxAgeDays days
# Skips everything while cargo/rustc is running. Use -DryRun to only report.
# Works on Windows PowerShell 5.1 and PowerShell 7+.
# RepoRoots defaults to $env:CARGO_PRUNE_ROOTS (semicolon separated) or ~\git.
param(
  [int]$MaxGB = 20,
  [int]$TargetGB = 12,
  [int]$MaxAgeDays = 14,
  [string[]]$RepoRoots = $(if ($env:CARGO_PRUNE_ROOTS) { $env:CARGO_PRUNE_ROOTS -split ';' } else { @(Join-Path $env:USERPROFILE 'git') }),
  [switch]$DryRun
)
if (Get-Process cargo, rustc -ErrorAction SilentlyContinue) { 'cargo busy, skipping'; return }
function Get-GB($p) { [math]::Round((Get-ChildItem $p -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum / 1GB, 2) }

# 1) shared build dir
$cargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
$dir = Join-Path $cargoHome 'build'
if (Test-Path $dir) {
  if ((Get-GB $dir) -le $MaxGB) { "build dir $(Get-GB $dir) GB <= $MaxGB GB, ok" } else {
    $entries = Get-ChildItem $dir -Directory | ForEach-Object { Get-ChildItem $_.FullName -Directory } | ForEach-Object { Get-ChildItem $_.FullName -Directory } |
      Where-Object { $_.Parent.Name -in 'build', 'incremental' } | Sort-Object LastWriteTime
    foreach ($e in $entries) {
      if ((Get-GB $dir) -le $TargetGB) { break }
      if ($DryRun) { "would delete $($e.FullName)" } else { Remove-Item $e.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    }
    "build dir now $(Get-GB $dir) GB"
  }
}

# 2) per-project target dirs, identified by cargo's CACHEDIR.TAG; node_modules/.git/vendor are not searched
$skip = 'node_modules', '.git', 'target', 'vendor'
$cutoff = (Get-Date).AddDays(-$MaxAgeDays)
$stack = [Collections.Generic.Stack[string]]::new()
foreach ($r in $RepoRoots) { if (Test-Path $r) { $stack.Push($r) } }
$freed = 0
while ($stack.Count) {
  $d = $stack.Pop()
  try { $subs = [IO.Directory]::EnumerateDirectories($d) } catch { continue }
  foreach ($s in $subs) {
    $name = Split-Path $s -Leaf
    if ($name -eq 'target') {
      $tag = Join-Path $s 'CACHEDIR.TAG'
      if ((Test-Path $tag) -and ((Get-Content $tag -TotalCount 2) -match '8a477f597d28d172789f06886806bc55')) {
        $last = (Get-ChildItem $s -Directory -Force | ForEach-Object { $_.LastWriteTime; Get-ChildItem $_.FullName -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object LastWriteTime } | Measure-Object -Maximum).Maximum
        if ($last -and $last -lt $cutoff) {
          $gb = Get-GB $s; $freed += $gb
          if ($DryRun) { "would delete $s ($gb GB, last built $last)" } else { Remove-Item $s -Recurse -Force -ErrorAction SilentlyContinue; "deleted $s ($gb GB)" }
        }
      }
    } elseif ($name -notin $skip) { $stack.Push($s) }
  }
}
"per-project targets: $freed GB $(if ($DryRun) { 'reclaimable' } else { 'freed' })"
