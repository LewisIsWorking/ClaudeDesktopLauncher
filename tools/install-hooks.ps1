<#
.SYNOPSIS
    Install this repo's git hooks from tools/hooks/, or report drift.

.DESCRIPTION
    🪝 2026-08-11. Git hooks live in the hooks directory, which is NOT version controlled, so a hook
    committed to tools/hooks/ changes nothing until somebody copies it. That gap has bitten the
    sibling repo: a merged fix sat uninstalled for weeks while the bug it fixed kept firing, and
    nothing announced it, because the FILE in the repo was correct.

    ⚠️ This repo is checked out as a WORKTREE in places, where `.git` is a file rather than a
    directory - see the note on $dstDir below for why that decides how the destination is resolved.

    So the hook body is a plain file under tools/hooks/ and this is the only thing that installs it.
    -Verify reports drift without copying, which is what makes the gap visible instead of silent.

.PARAMETER Verify
    Report drift and exit non-zero if the installed hook differs. Copies nothing.

.PARAMETER Force
    Overwrite without asking. Required in a non-interactive session.

.EXAMPLE
    pwsh -File tools/install-hooks.ps1
    pwsh -File tools/install-hooks.ps1 -Verify
#>
[CmdletBinding()]
param(
    [switch]$Verify,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$srcDir   = Join-Path $PSScriptRoot 'hooks'
$hooks    = @('pre-commit')

# ⚠️ 2026-08-11: ASK GIT WHERE THE HOOKS GO. Never `Join-Path $repoRoot '.git/hooks'`.
#
# In a git WORKTREE, `.git` is an 88-byte FILE containing "gitdir: ...", not a directory. Joining a
# path onto it does not error - it produces a path that cannot exist, so the installer either fails
# confusingly or creates a stray `hooks` folder and reports success while installing nothing. The
# sibling repo's installer had exactly this bug, and it surfaced only when run from a worktree.
#
# `--git-path hooks` resolves the shared hooks directory AND honours core.hooksPath, which a
# hardcoded join cannot. Note the consequence: hooks are shared by every worktree of this repo, so
# installing from here installs for the main checkout too. That is correct - a gate that applied to
# one checkout only would be escaped by working in another.
$dstDir = (& git -C $repoRoot rev-parse --git-path hooks 2>$null)
if (-not $dstDir) { Write-Error "Not a git repository: $repoRoot"; exit 1 }
if (-not [System.IO.Path]::IsPathRooted($dstDir)) { $dstDir = Join-Path $repoRoot $dstDir }

function Get-Sha([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    # Compare CONTENT, not bytes: the repo may check out CRLF while a file written by other means is
    # LF. A raw hash would report permanent, meaningless drift and train everyone to ignore it.
    $text = (Get-Content -LiteralPath $Path -Raw) -replace "`r`n", "`n"
    $stream = [System.IO.MemoryStream]::new([System.Text.Encoding]::UTF8.GetBytes($text))
    return (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash
}

if (-not (Test-Path -LiteralPath $dstDir)) {
    Write-Error "Hooks directory does not exist: $dstDir"
    exit 1
}

$drift = @()
foreach ($h in $hooks) {
    $src = Join-Path $srcDir $h
    $dst = Join-Path $dstDir $h
    if (-not (Test-Path -LiteralPath $src)) { Write-Error "Missing in repo: $src"; exit 1 }

    $same = (Get-Sha $src) -eq (Get-Sha $dst)
    $status = if ($same) { 'up to date' } elseif (Test-Path -LiteralPath $dst) { 'DRIFTED' } else { 'NOT INSTALLED' }

    if ($Verify) {
        '{0,-14} {1}' -f $h, $status
        if (-not $same) { $drift += $h }
        continue
    }
    if ($same) { '{0,-14} unchanged' -f $h; continue }

    if ((Test-Path -LiteralPath $dst) -and -not $Force) {
        Write-Host "$h already exists and differs. Re-run with -Force to overwrite." -ForegroundColor Yellow
        continue
    }
    # Stage through a temp file: a direct write that fails part-way leaves a TRUNCATED hook, and a
    # zero-byte hook exits 0, which is the worst possible outcome for a safety gate.
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) "cdl-hook-$h"
    Copy-Item -LiteralPath $src -Destination $tmp -Force
    Move-Item -LiteralPath $tmp -Destination $dst -Force
    if ($IsLinux -or $IsMacOS) { chmod +x $dst }
    '{0,-14} installed ({1})' -f $h, $status
}

if ($Verify) {
    if ($drift.Count) {
        Write-Host ''
        Write-Host "DRIFTED or NOT INSTALLED: $($drift -join ', ')" -ForegroundColor Red
        Write-Host 'Run: pwsh -File tools/install-hooks.ps1 -Force'
        exit 1
    }
    Write-Host ''
    Write-Host '[OK] installed hooks match the repo.' -ForegroundColor Green
    exit 0
}

Write-Host ''
Write-Host '[OK] hooks installed. Verify any time with -Verify.' -ForegroundColor Green
