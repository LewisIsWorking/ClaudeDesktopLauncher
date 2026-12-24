<#
.SYNOPSIS
    No em dashes in files you are committing. Exit 0 = clean, 1 = an em dash in a staged file.

.DESCRIPTION
    ✏️ Lewis's standing rule across every repo: use a hyphen, never an em dash. Ported from
    ComeOnOverUno, where it went in on 2026-08-11 after re-applying a three-month-old branch nearly
    reintroduced 29 of them unnoticed.

    ⚠️ STAGED-ONLY, AND THAT IS A MEASUREMENT. Measured here on 2026-08-11: this repo holds
    104 em dashes across its tracked text, most of them in ROADMAP.md's release notes.

    A whole-tree hard gate would therefore fail EVERY commit in this repo from the moment it landed,
    which is how a good rule gets deleted instead of followed. Checking only what is being COMMITTED
    gives a hard failure with no grandfathered list to rot: untouched files never trip it, nothing
    new gets in, and the backlog burns down because touching a file means cleaning it.

    The sibling repos took the same rule at three different strictnesses, each set by their backlog:
    ComeOnOverJson swept its 47 and took a HARD gate, ComeOnOverIdle (185) and ComeOnOverUno (3,034)
    are staged-only. 104 puts this one in the same bracket as those two.

.PARAMETER StagedOnly
    Check only files staged for commit. How the pre-commit hook runs it.

.PARAMETER FailOnViolation
    Exit 1 when anything is found. Without it the script reports and exits 0.

.EXAMPLE
    ./tools/check-em-dashes.ps1 -StagedOnly -FailOnViolation
    ./tools/check-em-dashes.ps1              # report across the whole tree
#>

# ─── GUARD SCOPE ────────────────────────────────────────────────────────────────────────────
# 2026-08-11
#
#   COVERS   - U+2014 EM DASH in staged tracked text files.
#
#   MISSES   - U+2013 EN DASH and U+2015 HORIZONTAL BAR are NOT flagged. The rule is about the em
#              dash, and an en dash has legitimate uses in numeric ranges; flagging it would make
#              the guard argue with correct text, which is how guards get muted.
#            - the 104 already here. They are invisible until someone commits the file holding
#              them, which is the point: no baseline file to rot.
#            - anything committed with SKIP=1 or --no-verify.
#
#   ANCHORED - $repoRoot is the parent of $PSScriptRoot, so it reads the worktree it lives in.
#
#   PROVEN   - 2026-08-11: staging a file containing an em dash fails and names the file and line;
#              the hyphenated version passes; a whole-tree run reports 104, matching an independent
#              count made before the script existed.
# ────────────────────────────────────────────────────────────────────────────────────────────

param(
    [switch]$StagedOnly,
    [switch]$FailOnViolation
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$EM_DASH = [char]0x2014

$textExtensions = @(
    '.cs', '.ps1', '.psm1', '.md', '.json', '.js', '.mjs', '.ts', '.css', '.html',
    '.yml', '.yaml', '.csproj', '.props', '.targets', '.sh', '.txt', '.xml', '.sln', '.axaml'
)

if ($StagedOnly) {
    $rel = @(& git -C $repoRoot diff --cached --name-only --diff-filter=ACM) | Where-Object { $_ }
} else {
    $rel = @(& git -C $repoRoot ls-files) | Where-Object { $_ }
}
$rel = @($rel | Where-Object { $textExtensions -contains [System.IO.Path]::GetExtension($_).ToLowerInvariant() })

$violations = @()
foreach ($r in $rel) {
    $full = Join-Path $repoRoot $r
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
    $text = [System.IO.File]::ReadAllText($full)
    $idx = $text.IndexOf($EM_DASH)
    if ($idx -lt 0) { continue }
    while ($idx -ge 0) {
        $lineStart = $text.LastIndexOf("`n", $idx) + 1
        $lineEnd = $text.IndexOf("`n", $idx); if ($lineEnd -lt 0) { $lineEnd = $text.Length }
        $violations += [pscustomobject]@{
            File = $r
            Line = ($text.Substring(0, $idx).Split("`n").Length)
            Text = $text.Substring($lineStart, $lineEnd - $lineStart).Trim()
        }
        $idx = $text.IndexOf($EM_DASH, $idx + 1)
    }
}

# 🏷️ 2026-08-11: the label names the mode this run actually used. The version copied from the sibling
# said "staged" unconditionally, so a whole-tree audit reported 104 em dashes "in staged text" with
# nothing staged at all. A guard that misdescribes its own scope teaches you to distrust its number.
$scope = if ($StagedOnly) { 'staged text' } else { 'tracked text (whole tree)' }

if ($violations.Count -eq 0) {
    Write-Host "[OK] No em dashes in $scope." -ForegroundColor Green
    exit 0
}

Write-Host ''
Write-Host "[FAIL] $($violations.Count) em dash(es) in ${scope}:" -ForegroundColor Red
foreach ($v in ($violations | Select-Object -First 25)) {
    Write-Host ("  {0}:{1}" -f $v.File, $v.Line) -ForegroundColor Yellow
    Write-Host ("      {0}" -f ($v.Text -replace [regex]::Escape($EM_DASH), '>>>EM-DASH<<<')) -ForegroundColor DarkGray
}
if ($violations.Count -gt 25) { Write-Host "  ... and $($violations.Count - 25) more" -ForegroundColor Yellow }
Write-Host ''
Write-Host '  Use a hyphen. In prose a spaced hyphen reads the same: "the launcher - not the window".' -ForegroundColor DarkGray
if ($StagedOnly) {
    Write-Host '  This checks only what you are COMMITTING, so a file that trips it is one you touched.' -ForegroundColor DarkGray
} else {
    Write-Host '  This is a whole-tree AUDIT. The commit gate only checks staged files, so the backlog' -ForegroundColor DarkGray
    Write-Host '  below does not block anything - it shrinks as those files are next edited.' -ForegroundColor DarkGray
}
Write-Host ''

if ($FailOnViolation) { exit 1 }
exit 0
