# Run every .exe in the out folder in its own empty directory, then show the output,
# the exit code and the exact names of the files it created.
# Usage: powershell -ExecutionPolicy Bypass -File test_windows.ps1
param([string]$arg_out_dir = (Join-Path $PSScriptRoot 'out'))

$ErrorActionPreference = 'Stop'
$G_TIMEOUT_MS = 60000

$l_exes = @(Get-ChildItem -Path $arg_out_dir -Filter '*.exe' | Sort-Object Name)
if ($l_exes.Count -eq 0) { Write-Host "No .exe files found in $arg_out_dir"; exit 1 }

$l_failed = 0
foreach ($l_exe in $l_exes) {
    Write-Host "=== $($l_exe.Name)"
    $l_run_dir = Join-Path ([IO.Path]::GetTempPath()) ("alien_test_" + [guid]::NewGuid().ToString('N'))
    $l_log = "$l_run_dir.log"
    $l_err = "$l_run_dir.err"
    New-Item -ItemType Directory -Path $l_run_dir | Out-Null

    $l_process = Start-Process -FilePath $l_exe.FullName -WorkingDirectory $l_run_dir -NoNewWindow -PassThru -RedirectStandardOutput $l_log -RedirectStandardError $l_err
    $null = $l_process.Handle    # Without this, ExitCode can be empty in Windows PowerShell 5.1
    if (-not $l_process.WaitForExit($G_TIMEOUT_MS)) {
        $l_process.Kill()        # Only the process started above
        $l_process.WaitForExit()
        Write-Host "TIMEOUT after $($G_TIMEOUT_MS / 1000) seconds"
        $l_failed++
    } else {
        Write-Host ("exit code: {0} (0x{0:X8})" -f $l_process.ExitCode)
        if ($l_process.ExitCode -ne 0) { $l_failed++ }
    }

    Get-Content -Path $l_log, $l_err -Encoding UTF8 | ForEach-Object { Write-Host "output: $_" }
    foreach ($l_file in Get-ChildItem -Path $l_run_dir) {
        $l_codes = ($l_file.Name.ToCharArray() | ForEach-Object { '{0:X4}' -f [int]$_ }) -join ' '
        Write-Host "created: $($l_file.Name)  [$l_codes]"    # Code points show the real name even if the console font does not
    }
    Remove-Item -Recurse -Force -Path $l_run_dir, $l_log, $l_err
}

Write-Host "=== $($l_exes.Count) programs run, $l_failed failed"
exit $l_failed
