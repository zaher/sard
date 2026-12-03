param(
    [string]$SardPath = '',
    [switch]$UpdateExpected
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
if (-not $SardPath) {
    $SardPath = Join-Path $root 'pas\sard.exe'
}

if (-not (Test-Path $SardPath)) {
    throw "Interpreter not found: $SardPath. Build it first (see tests/README.md)."
}

$files = Get-ChildItem $PSScriptRoot -Filter '*.sard' | Sort-Object Name
if ($files.Count -eq 0) {
    throw "No .sard tests found in $PSScriptRoot"
}

$failed = 0
foreach ($file in $files) {
    $expectedPath = [System.IO.Path]::ChangeExtension($file.FullName, '.expected')
    $rawOutput = & $SardPath $file.FullName 2>&1 | Out-String
    $actual = ($rawOutput -replace "`r`n", "`n").TrimEnd([char[]]"`r`n")

    if ($UpdateExpected) {
        $utf8NoBom = New-Object System.Text.UTF8Encoding $false
        [System.IO.File]::WriteAllText($expectedPath, $actual + "`n", $utf8NoBom)
        Write-Host "UPDATED $($file.Name)"
        continue
    }

    if (-not (Test-Path $expectedPath)) {
        Write-Host "FAIL $($file.Name): missing expected file"
        $failed++
        continue
    }

    $expected = [System.IO.File]::ReadAllText($expectedPath)
    $expected = ($expected -replace "`r`n", "`n").TrimEnd([char[]]"`r`n")

    if ($actual -ceq $expected) {
        Write-Host "PASS $($file.Name)"
    } else {
        Write-Host "FAIL $($file.Name)"
        Write-Host "--- expected"
        Write-Host $expected
        Write-Host "--- actual"
        Write-Host $actual
        $failed++
    }
}

if ($failed -gt 0) {
    Write-Host "$failed test(s) failed"
    exit 1
}

Write-Host "All $($files.Count) tests passed"
