param(
    [string]$SardPath = '',
    [ValidateSet('all', 'regression', 'conformance')]
    [string]$Suite = 'all',
    [switch]$UpdateExpected
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
if (-not $SardPath) {
    $SardPath = Join-Path (Join-Path $root 'bin') 'sard.exe'
}

if (-not (Test-Path $SardPath)) {
    throw "Interpreter not found: $SardPath. Build it first (see tests/README.md)."
}

$script:total = 0
$script:failed = 0

function Normalize-Output([string]$Text) {
    return ($Text -replace "`r`n", "`n").TrimEnd([char[]]"`r`n")
}

function Invoke-Sard([string]$Path) {
    $raw = & $SardPath $Path 2>&1 | Out-String
    return @{
        Output = (Normalize-Output $raw)
        ExitCode = $LASTEXITCODE
    }
}

# A test file may pin its integer/currency overflow policy (R-11) with a
# first-line directive comment:  // overflow: error | wrap | promote
# The harness then runs it with the matching --overflow=<policy> host flag.
# Files without the directive run under the interpreter default (opError).
function Get-OverflowDirective([string]$Path) {
    if (-not (Test-Path $Path)) { return $null }
    $first = Get-Content -Path $Path -TotalCount 1
    if ($null -eq $first) { return $null }
    if ($first -match '^\s*//\s*overflow:\s*(error|wrap|promote)\s*$') {
        return $Matches[1]
    }
    return $null
}

function Invoke-SardWithPolicy([string]$Path) {
    $policy = Get-OverflowDirective $Path
    if ($policy) {
        $raw = & $SardPath "--overflow=$policy" $Path 2>&1 | Out-String
    } else {
        $raw = & $SardPath $Path 2>&1 | Out-String
    }
    return @{
        Output = (Normalize-Output $raw)
        ExitCode = $LASTEXITCODE
    }
}

function Run-Regression {
    $dir = Join-Path $PSScriptRoot 'regression'
    $files = @(Get-ChildItem $dir -Filter '*.sard' | Sort-Object Name)
    if ($files.Count -eq 0) {
        throw "No regression tests found in $dir"
    }

    Write-Host '== Regression (exact output) =='
    foreach ($file in $files) {
        $script:total++
        $expectedPath = [System.IO.Path]::ChangeExtension($file.FullName, '.expected')
        $result = Invoke-SardWithPolicy $file.FullName

        if ($UpdateExpected) {
            $utf8NoBom = New-Object System.Text.UTF8Encoding $false
            [System.IO.File]::WriteAllText($expectedPath, $result.Output + "`n", $utf8NoBom)
            Write-Host "UPDATED $($file.Name)"
            continue
        }

        if (-not (Test-Path $expectedPath)) {
            Write-Host "FAIL $($file.Name): missing expected file"
            $script:failed++
            continue
        }

        # Files ending in _error.sard intentionally exercise a runtime error and
        # are expected to exit non-zero while still producing exact output.
        $expectError = $file.BaseName -like '*_error'
        $exitOk = if ($expectError) { $result.ExitCode -ne 0 } else { $result.ExitCode -eq 0 }

        $expected = Normalize-Output ([System.IO.File]::ReadAllText($expectedPath))
        if ($exitOk -and ($result.Output -ceq $expected)) {
            Write-Host "PASS $($file.Name)"
        } else {
            Write-Host "FAIL $($file.Name) (exit $($result.ExitCode))"
            Write-Host '--- expected'
            Write-Host $expected
            Write-Host '--- actual'
            Write-Host $result.Output
            $script:failed++
        }
    }
}

function Test-ExpectedOutput([string]$Name, [string]$Actual, [string]$ExpectedPath) {
    if (-not (Test-Path $ExpectedPath)) {
        return $true
    }

    $expected = Normalize-Output ([System.IO.File]::ReadAllText($ExpectedPath))
    if ($Actual -ceq $expected) {
        return $true
    }

    Write-Host "FAIL $Name (output mismatch)"
    Write-Host '--- expected'
    Write-Host $expected
    Write-Host '--- actual'
    Write-Host $Actual
    return $false
}

function Run-Conformance {
    $demosDir = Join-Path $PSScriptRoot 'demos'
    $passDir = Join-Path $demosDir 'pass'
    $errDir = Join-Path $demosDir 'err'
    $passFiles = @(Get-ChildItem $passDir -Filter '*.sard' |
        Where-Object { $_.BaseName -notlike '*_lib' } | Sort-Object Name)
    $errFiles = @(Get-ChildItem $errDir -Filter '*.sard' | Sort-Object Name)

    if (($passFiles.Count -eq 0) -and ($errFiles.Count -eq 0)) {
        throw "No conformance tests found in $passDir or $errDir"
    }

    Write-Host '== Conformance (PASS) =='
    foreach ($file in $passFiles) {
        $script:total++
        $result = Invoke-SardWithPolicy $file.FullName
        $expectedPath = [System.IO.Path]::ChangeExtension($file.FullName, '.expected')

        if ($result.ExitCode -ne 0) {
            Write-Host "FAIL $($file.Name) (expected success, exit $($result.ExitCode))"
            Write-Host $result.Output
            $script:failed++
            continue
        }

        # A PASS case may pin its exact output with an optional .expected file.
        if (-not (Test-ExpectedOutput $file.Name $result.Output $expectedPath)) {
            $script:failed++
            continue
        }

        Write-Host "PASS $($file.Name)"
    }

    # ERR10 is documented as valid by design: it demonstrates that the built-in
    # words being exercised are ordinary objects, not reserved words.
    $knownValid = @('ERR10.sard')

    Write-Host '== Conformance (ERR) =='
    foreach ($file in $errFiles) {
        $script:total++
        $result = Invoke-SardWithPolicy $file.FullName
        $expectedPath = [System.IO.Path]::ChangeExtension($file.FullName, '.expected')
        $isKnownValid = $knownValid -contains $file.Name

        if ($isKnownValid) {
            if ($result.ExitCode -ne 0) {
                Write-Host "FAIL $($file.Name) (known valid, but exit $($result.ExitCode))"
                Write-Host $result.Output
                $script:failed++
                continue
            }
        } else {
            if ($result.ExitCode -eq 0) {
                Write-Host "FAIL $($file.Name) (expected an error, exit 0)"
                Write-Host $result.Output
                $script:failed++
                continue
            }

            # A real error must carry a message; a silent non-zero exit is a
            # crash or an accidental success, not a useful conformance case.
            if ([string]::IsNullOrWhiteSpace($result.Output)) {
                Write-Host "FAIL $($file.Name) (expected an error message, got empty output)"
                $script:failed++
                continue
            }
        }

        # An ERR case may pin its exact message with an optional .expected file.
        if (-not (Test-ExpectedOutput $file.Name $result.Output $expectedPath)) {
            $script:failed++
            continue
        }

        $suffix = if ($isKnownValid) { ' (known valid)' } else { '' }
        Write-Host "PASS $($file.Name)$suffix"
    }
}

switch ($Suite) {
    'all' {
        Run-Regression
        Run-Conformance
    }
    'regression' {
        Run-Regression
    }
    'conformance' {
        Run-Conformance
    }
}

if ($script:failed -gt 0) {
    Write-Host "$script:failed of $script:total test(s) failed"
    exit 1
}

Write-Host "All $script:total tests passed"
