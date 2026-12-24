<#
.SYNOPSIS
    No run output in the repository. Exit 0 = clean, 1 = a transient file is tracked or staged.

.DESCRIPTION
    🧹 2026-08-11. THE FOOTGUN THIS EXISTS FOR: `git add -A`.

    It stages whatever happens to be in the tree, including the log the run you just did wrote next
    to the code. In the sibling repo one such command swept 19,936 lines of build output into a
    commit, and every pre-commit check there passed, because a giant log file breaks none of the
    rules they enforce. An audit the same day found 43 tracked files at that repo's root which had
    arrived the same way over several months, one of them added and missed that very night because
    it was zero bytes.

    ⭐ A HARD GATE, AND THAT IS A MEASUREMENT. ComeOnOverUno had 43 already tracked, so its check can
    only look at files being ADDED (--diff-filter=A) - a blanket rule would have failed every commit
    from the moment it landed. This repo has ZERO, so the gate demands zero outright: simpler,
    stricter, and it catches a case the other cannot - a transient file committed long ago and merely
    modified today.

    ⚠️ This repo is MORE exposed than most: .gitignore already carries COMMIT_MSG.tmp and *.commit.tmp
    with the note "(see v1.8.0 regression)", so scratch files reaching a commit has happened here
    before and was patched by prediction. This needs no prediction.

.PARAMETER StagedOnly
    Check only files staged for commit. How the pre-commit hook runs it, so an ordinary commit pays
    for one small diff rather than a whole-tree walk.

.PARAMETER FailOnViolation
    Exit 1 when anything is found. Without it the script reports and exits 0.

.EXAMPLE
    ./tools/check-transient-files.ps1 -StagedOnly -FailOnViolation
    ./tools/check-transient-files.ps1              # audit the whole tree
#>

# ─── GUARD SCOPE ────────────────────────────────────────────────────────────────────────────
# 2026-08-11
#
#   COVERS   - any tracked or staged file whose extension marks it as run output:
#              .log .err .out .tmp .bak .binlog .trx .pid, plus the .log.err double suffix that
#              detached runners produce.
#
#   MISSES   - a large file with an ORDINARY extension (a pasted dump into a .txt or .md). Extension
#              is a precise signal and a size threshold is not: this repo has legitimate long
#              docs, so a size rule would argue with correct commits, and a guard that argues gets
#              muted.
#            - anything committed with SKIP=1 or --no-verify.
#
#   ANCHORED - $repoRoot is the parent of $PSScriptRoot, so it reads the worktree it lives in.
#
#   PROVEN   - 2026-08-11: whole tree reports 0, which is what justifies the hard gate. Staging a
#              newly created run.log fails and names it with its line count; the same commit without
#              it passes.
# ────────────────────────────────────────────────────────────────────────────────────────────

param(
    [switch]$StagedOnly,
    [switch]$FailOnViolation
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

# Extensions that denote output rather than source. Explicit on purpose: a heuristic that guesses
# cries wolf, and the value here is that a hit is always worth acting on.
$transient = @('.log', '.err', '.out', '.tmp', '.bak', '.binlog', '.trx', '.pid')

if ($StagedOnly) {
    $files = @(& git -C $repoRoot diff --cached --name-only --diff-filter=ACM) | Where-Object { $_ }
} else {
    $files = @(& git -C $repoRoot ls-files) | Where-Object { $_ }
}

$violations = @()
foreach ($f in $files) {
    $name = [System.IO.Path]::GetFileName($f)
    $ext = [System.IO.Path]::GetExtension($name).ToLowerInvariant()
    if ($transient -notcontains $ext -and $name -notmatch '\.log\.err$') { continue }
    $full = Join-Path $repoRoot $f
    $lines = if (Test-Path -LiteralPath $full -PathType Leaf) {
        @(Get-Content -LiteralPath $full -ErrorAction SilentlyContinue).Count
    } else { 0 }
    $violations += [pscustomobject]@{ File = $f; Lines = $lines }
}

if ($violations.Count -eq 0) {
    Write-Host '[OK] No run output in the repository.' -ForegroundColor Green
    exit 0
}

$total = ($violations | Measure-Object Lines -Sum).Sum
Write-Host ''
Write-Host "[FAIL] $($violations.Count) transient file(s) ($total lines):" -ForegroundColor Red
foreach ($v in ($violations | Select-Object -First 20)) {
    Write-Host ("  {0,8} lines  {1}" -f $v.Lines, $v.File) -ForegroundColor Yellow
}
if ($violations.Count -gt 20) { Write-Host "  ... and $($violations.Count - 20) more" -ForegroundColor Yellow }
Write-Host ''
Write-Host '  These look like run output, not source. The usual cause is `git add -A` sweeping in a' -ForegroundColor DarkGray
Write-Host '  log the run you just did wrote next to the code.' -ForegroundColor DarkGray
Write-Host ''
Write-Host '    git restore --staged <file>    drop it from this commit' -ForegroundColor DarkGray
Write-Host '    then add the pattern to .gitignore so it cannot come back' -ForegroundColor DarkGray
Write-Host ''
Write-Host '  This repo has a ZERO baseline, which is why the gate is hard. If a transient file' -ForegroundColor DarkGray
Write-Host '  genuinely belongs here, commit it alone so the intent is visible in the history.' -ForegroundColor DarkGray
Write-Host ''

if ($FailOnViolation) { exit 1 }
exit 0
