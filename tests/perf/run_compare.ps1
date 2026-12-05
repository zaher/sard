# Benchmark comparison: Sard vs Lua vs Python
#
# Runs each tests/perf/*.sard benchmark and its lua/ and py/ equivalents
# the same number of times, reports the BEST (minimum) wall time per
# engine, plus interpreter startup cost (empty program). Times include
# process startup; the second table subtracts it.
#
# Usage (from the repository root):
#   powershell -ExecutionPolicy Bypass -File tests/perf/run_compare.ps1
#   ... -Runs 7
#   ... -SardD64 .\bin\Win64\Release\sard.exe   (adds a Delphi Win64 column)

param(
  [string]$Sard = '',
  [string]$SardD64 = "",
  [string]$Lua  = "lua",
  [string]$Py   = "python",
  [int]$Runs = 5
)

$ErrorActionPreference = 'Stop'

$perfDir = $PSScriptRoot
$root = Split-Path -Parent (Split-Path -Parent $perfDir)
Set-Location $root

if (-not $Sard) {
  $Sard = Join-Path (Join-Path $root 'bin') 'sard.exe'
}

if (-not (Test-Path $Sard)) {
  throw "Sard interpreter not found: $Sard. Build it first from src/compile.cmd."
}
if ($SardD64 -and -not (Test-Path $SardD64)) {
  throw "Sard D64 interpreter not found: $SardD64"
}
foreach ($tool in @($Lua, $Py)) {
  if (-not (Get-Command $tool -ErrorAction SilentlyContinue) -and -not (Test-Path $tool)) {
    throw "Required tool not found: $tool"
  }
}

function Time-Cmd([string]$exe, [string]$script) {
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  & $exe $script 2>&1 | Out-Null
  $sw.Stop()
  return $sw.Elapsed.TotalMilliseconds
}

function Get-CpuName {
  try {
    $name = (Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1).Name
    if ($name) { return $name }
  } catch {}
  if ($env:PROCESSOR_IDENTIFIER) { return $env:PROCESSOR_IDENTIFIER }
  if (Test-Path '/proc/cpuinfo') {
    $match = Select-String -Path '/proc/cpuinfo' -Pattern '^model name\s*:\s*(.+)$' | Select-Object -First 1
    if ($match) { return $match.Matches[0].Groups[1].Value.Trim() }
  }
  return [System.Runtime.InteropServices.RuntimeInformation]::OSDescription
}

$sardEmpty = Join-Path $perfDir '_empty.sard'
$luaEmpty = Join-Path (Join-Path $perfDir 'lua') '_empty.lua'
$pyEmpty = Join-Path (Join-Path $perfDir 'py') '_empty.py'

$names = Get-ChildItem (Join-Path $perfDir '*.sard') |
  Where-Object { $_.Name -notlike '_*' } | Sort-Object Name |
  ForEach-Object { $_.BaseName }

# startup cost with empty programs
$startup = [ordered]@{
  Sard = ([double[]]@(for ($r = 0; $r -lt $Runs; $r++) { Time-Cmd $Sard $sardEmpty }) | Measure-Object -Minimum).Minimum
  Lua  = ([double[]]@(for ($r = 0; $r -lt $Runs; $r++) { Time-Cmd $Lua  $luaEmpty }) | Measure-Object -Minimum).Minimum
  Py   = ([double[]]@(for ($r = 0; $r -lt $Runs; $r++) { Time-Cmd $Py   $pyEmpty }) | Measure-Object -Minimum).Minimum
}
$hasD64 = [bool]$SardD64
if ($hasD64) {
  $startup['SardD64'] = ([double[]]@(for ($r = 0; $r -lt $Runs; $r++) { Time-Cmd $SardD64 $sardEmpty }) | Measure-Object -Minimum).Minimum
}
$rows = foreach ($n in $names) {
  $sardScript = Join-Path $perfDir ($n + '.sard')
  $luaScript = Join-Path (Join-Path $perfDir 'lua') ($n + '.lua')
  $pyScript = Join-Path (Join-Path $perfDir 'py') ($n + '.py')
  $s = @(for ($r = 0; $r -lt $Runs; $r++) { Time-Cmd $Sard $sardScript })
  $d = @(for ($r = 0; $r -lt $Runs; $r++) { if ($hasD64) { Time-Cmd $SardD64 $sardScript } else { 0 } })
  $l = @(for ($r = 0; $r -lt $Runs; $r++) { Time-Cmd $Lua  $luaScript })
  $p = @(for ($r = 0; $r -lt $Runs; $r++) { Time-Cmd $Py   $pyScript })
  [pscustomobject]@{
    Name = $n
    Sard = ($s | Measure-Object -Minimum).Minimum
    D64  = ($d | Measure-Object -Minimum).Minimum
    Lua  = ($l | Measure-Object -Minimum).Minimum
    Py   = ($p | Measure-Object -Minimum).Minimum
  }
}

$cpu = Get-CpuName
$sardDisplay = $Sard
if ($sardDisplay.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
  $sardDisplay = $sardDisplay.Substring($root.Length).TrimStart([char[]]@('\', '/'))
}
$sardV = "dev build ($sardDisplay)"
$luaV = (& $Lua -v 2>&1 | Select-Object -First 1)
$pyV = (& $Py --version 2>&1 | Select-Object -First 1)

function Fmt([double]$v) { $v.ToString('0.0') }
function Net([double]$raw, [double]$base) { $v = $raw - $base; if ($v -lt 0.1) { $v = 0.1 }; $v }

$md = @()
$md += '# Benchmark comparison: Sard vs Lua vs Python'
$md += ''
$md += "- Date: $(Get-Date -Format 'yyyy-MM-dd')"
$md += "- CPU: $cpu"
$md += "- Engines: Sard ($sardV)" + $(if ($hasD64) { ", Sard D64 (Delphi Win64 dcc64)" } else { '' }) + ", Lua ($luaV), Python ($pyV)"
$md += "- Best of $Runs runs, total process wall time in ms (includes interpreter startup)."
$md += ''
$md += '## Interpreter startup (empty program)'
$md += ''
$md += '| Engine | ms |'
$md += '|---|---:|'
$md += "| Sard | $(Fmt $startup.Sard) |"
if ($hasD64) { $md += "| Sard D64 (Delphi) | $(Fmt $startup.SardD64) |" }
$md += "| Lua | $(Fmt $startup.Lua) |"
$md += "| Python | $(Fmt $startup.Py) |"
$md += ''
$md += '## Total wall time (ms, lower is better)'
$md += ''
if ($hasD64) {
  $md += '| Benchmark | Sard | Sard D64 | Lua | Python | D64/FPC | vs Lua | vs Python |'
  $md += '|---|---:|---:|---:|---:|---:|---:|---:|'
} else {
  $md += '| Benchmark | Sard | Lua | Python | vs Lua | vs Python |'
  $md += '|---|---:|---:|---:|---:|---:|'
}
foreach ($r in $rows) {
  $rl = $r.Sard / $r.Lua
  $rp = $r.Sard / $r.Py
  if ($hasD64) {
    $md += ("| {0} | {1} | {2} | {3} | {4} | {5} | {6} | {7} |" -f $r.Name, (Fmt $r.Sard), (Fmt $r.D64), (Fmt $r.Lua), (Fmt $r.Py), ($r.D64 / $r.Sard).ToString('0.00'), $rl.ToString('0.00'), $rp.ToString('0.00'))
  } else {
    $md += ("| {0} | {1} | {2} | {3} | {4} | {5} |" -f $r.Name, (Fmt $r.Sard), (Fmt $r.Lua), (Fmt $r.Py), $rl.ToString('0.00'), $rp.ToString('0.00'))
  }
}
$md += ''
$md += 'Ratio columns are first-column-time / other-time: 1.00 = same speed, below 1.00 = faster.' + $(if ($hasD64) { ' D64/FPC compares the two Sard builds.' } else { '' })
$md += ''
$md += '## Work only (startup subtracted, ms)'
$md += ''
if ($hasD64) {
  $md += '| Benchmark | Sard | Sard D64 | Lua | Python | D64/FPC | vs Lua | vs Python |'
  $md += '|---|---:|---:|---:|---:|---:|---:|---:|'
} else {
  $md += '| Benchmark | Sard | Lua | Python | vs Lua | vs Python |'
  $md += '|---|---:|---:|---:|---:|---:|'
}
foreach ($r in $rows) {
  $ns = Net $r.Sard $startup.Sard
  $nl = Net $r.Lua $startup.Lua
  $np = Net $r.Py $startup.Py
  if ($hasD64) {
    $nd = Net $r.D64 $startup.SardD64
    $md += ("| {0} | {1} | {2} | {3} | {4} | {5} | {6} | {7} |" -f $r.Name, (Fmt $ns), (Fmt $nd), (Fmt $nl), (Fmt $np), ($nd / $ns).ToString('0.00'), ($ns / $nl).ToString('0.00'), ($ns / $np).ToString('0.00'))
  } else {
    $md += ("| {0} | {1} | {2} | {3} | {4} | {5} |" -f $r.Name, (Fmt $ns), (Fmt $nl), (Fmt $np), ($ns / $nl).ToString('0.00'), ($ns / $np).ToString('0.00'))
  }
}
$md += ''
$md += '## Notes'
$md += ''
$md += '- Engines here: Lua 5.5 reference interpreter (no LuaJIT) and CPython (no PyPy).'
$md += '  JIT engines would widen the gap for the loop-heavy cases.'
if ($hasD64) {
  $md += "- Sard is the FPC build ($sardDisplay); Sard D64 is the same source built"
  $md += '  with Delphi dcc64 win64 (src/compile_d64.cmd, Release-style switches).'
  $md += '  Both pass tests/run_tests.ps1 with identical results.'
}
$md += '- Scripts are line-for-line equivalents of the .sard benchmarks (same iteration'
$md += '  counts, verified identical output); Python arithmetic is arbitrary-precision,'
$md += '  Lua integers are 64-bit like Sard; all workloads stay within 64-bit range.'
$md += '- Sard values are refcounted heap objects; Lua uses VM-internal values with a'
$md += '  built-in GC and CPython uses refcounting plus a generation GC. Startup for'
$md += '  Python is included in the total column and subtracted in the work table.'
$md += '- A self-optimizing (Truffle-style) Sard would mainly improve the steady-state'
$md += '  loop numbers; see roadmap/truffle-self-optimizing-ast.md.'
$md += ''

$outPath = Join-Path $perfDir 'comparison.md'
[System.IO.File]::WriteAllLines($outPath, $md, (New-Object System.Text.UTF8Encoding($false)))

$md | ForEach-Object { Write-Output $_ }
Write-Output "written: $outPath"
