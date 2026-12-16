# Read-only syntax check for setup scripts in the repo root. Parses only; never executes them.
# Run from the project root: powershell -NoProfile -ExecutionPolicy Bypass -File .testbench\checks\check_scripts.ps1

$ErrorActionPreference = 'Stop'
$root = (Get-Location).Path
$files = Get-ChildItem -Path $root -Recurse -File -Filter *.ps1 |
    Where-Object { $_.FullName -notmatch '\\(\.git|\.testbench|tmp)\\' }

if (-not $files) { Write-Output 'FAIL: no .ps1 files found'; exit 1 }

$bad = 0
foreach ($f in $files) {
    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
    if ($errors -and $errors.Count -gt 0) {
        $bad++
        foreach ($e in $errors) { Write-Output ("FAIL: {0}:{1}: {2}" -f $f.Name, $e.Extent.StartLineNumber, $e.Message) }
    }
}

$shFiles = Get-ChildItem -Path $root -Recurse -File -Filter *.sh |
    Where-Object { $_.FullName -notmatch '\\(\.git|\.testbench|tmp)\\' }
$bash = Get-Command bash -ErrorAction SilentlyContinue
foreach ($s in $shFiles) {
    if (-not $bash) { $bad++; Write-Output "FAIL: bash not found to syntax-check $($s.Name)"; continue }
    & bash -n $s.FullName
    if ($LASTEXITCODE -ne 0) { $bad++; Write-Output "FAIL: bash -n failed for $($s.Name)" }
}

if ($bad -gt 0) { exit 1 }
Write-Output ("OK: parsed {0} .ps1 file(s) ({1}) and {2} .sh file(s) with no syntax errors" -f $files.Count, (($files | ForEach-Object { $_.Name }) -join ', '), $shFiles.Count)
exit 0
