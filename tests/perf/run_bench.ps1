param(
    [string]$SardPath = '',
    [int]$Runs = 3,
    [string]$Only = '',
    [switch]$UpdateBaseline,
    [switch]$NoBaseline
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $SardPath) {
    $SardPath = Join-Path (Join-Path $root 'bin') 'sard.exe'
}

if (-not (Test-Path $SardPath)) {
    throw "Interpreter not found: $SardPath. Build it first from src/compile.cmd."
}

$baselinePath = Join-Path $PSScriptRoot 'baseline.json'
$files = @(Get-ChildItem $PSScriptRoot -Filter '*.sard' |
    Where-Object { $_.BaseName -notlike '_*' } | Sort-Object Name)
if ($Only) {
    $files = @($files | Where-Object { $_.BaseName -like "*$Only*" })
}
if ($files.Count -eq 0) {
    throw "No benchmark .sard files found in $PSScriptRoot"
}

$baseline = $null
if ((-not $UpdateBaseline) -and (-not $NoBaseline) -and (Test-Path $baselinePath)) {
    $baseline = Get-Content $baselinePath -Raw | ConvertFrom-Json
}

$results = [ordered]@{}
$regressed = 0

foreach ($file in $files) {
    $bestMs = [double]::MaxValue

    for ($run = 1; $run -le $Runs; $run++) {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $null = & $SardPath $file.FullName
            if ($LASTEXITCODE -ne 0) {
                throw "Benchmark failed: $($file.Name)"
            }
        } finally {
            $stopwatch.Stop()
        }
        $bestMs = [Math]::Min($bestMs, $stopwatch.Elapsed.TotalMilliseconds)
    }

    $results[$file.Name] = [Math]::Round($bestMs, 3)
    $line = "{0,-32} {1,9:N3} ms" -f $file.Name, $bestMs

    if ($null -ne $baseline) {
        $previous = $baseline.$($file.Name)
        if ($null -ne $previous) {
            $deltaPct = (($bestMs - $previous) / $previous) * 100.0
            $line += "  ({0:+0.0;-0.0} vs baseline)" -f $deltaPct
            if ($deltaPct -gt 10.0) {
                $regressed++
            }
        }
    }

    Write-Host $line
}

Write-Host ''

if ($UpdateBaseline) {
    $json = $results | ConvertTo-Json
    $json = $json -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($baselinePath, $json + "`n", [System.Text.UTF8Encoding]::new($false))
    Write-Host "Baseline updated: $baselinePath"
} elseif ($regressed -gt 0) {
    Write-Host "$regressed benchmark(s) are more than 10% slower than the baseline."
    exit 1
} else {
    Write-Host "All benchmarks completed."
}
