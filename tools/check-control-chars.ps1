<#
.SYNOPSIS
    Block raw ASCII control characters in staged text files. Exit 0 = clean, 1 = found.

.DESCRIPTION
    🔔 2026-08-11. Ported from ComeOnOverUno, where this guard has already caught real damage.

    THE BUG CLASS. A BEL (0x07) has been committed to that repo three times, always the same way:
    a Windows path written through a backslash-escaping language, where `\app-dev` silently becomes
    `<BEL>pp-dev`. It is invisible in a diff, invisible in review, and an exact-match edit cannot
    even target it - you cannot type the character you are trying to replace. One sat unnoticed in a
    document from April until the check went in and found it on the first run.

    ⭐ THIS REPO ALREADY HAD ONE, AND NOTHING HAD EVER NOTICED. Found 2026-08-11 while baselining:

        ROADMAP.md:83   0x0C FORMFEED

    The line read "...before the scan starts, and <FF>alse + updates TotalDiskGb when done." Someone
    wrote `alse` in a backslash-escaping context, `` became a formfeed, and it ate the `f` of
    "false". It had been sitting in a committed roadmap, invisible in every diff and review since.

    That is repaired in the same change, which takes the baseline to ZERO - and a clean baseline is
    the cheapest moment a hard gate will ever have. The guard is not hypothetical here; it is the
    thing that would have caught the instance that was already present.

.PARAMETER StagedOnly
    Check only files staged for commit. How the pre-commit hook runs it.

.PARAMETER FailOnViolation
    Exit 1 when anything is found. Without it the script reports and exits 0.

.EXAMPLE
    ./tools/check-control-chars.ps1 -StagedOnly -FailOnViolation
#>

# ─── GUARD SCOPE ────────────────────────────────────────────────────────────────────────────
# 2026-08-11
#
#   COVERS   - bytes 0x00-0x1F except TAB/LF/CR, plus 0x7F (DEL), in tracked text files.
#              FORMFEED (0x0C) is deliberately INCLUDED: in source here it is always an accident.
#
#   MISSES   - binary assets, which are MADE of these bytes, so they are excluded by extension.
#            - .patch/.diff files, which legitimately carry whatever they are patching. This repo
#              has none today; the exclusion is inherited from the original so the two stay alike.
#
#   ANCHORED - $repoRoot is the parent of $PSScriptRoot, so it reads the worktree it lives in.
#
#   PROVEN   - 2026-08-11: found a REAL one on its first run - ROADMAP.md:83, a FORMFEED where the
#              `f` of "false" should be. Repaired in the same change, taking the tree to 0, which is
#              what justifies the hard gate. A staged file containing a literal BEL fails and names
#              file, line and character; the same file without it passes.
# ────────────────────────────────────────────────────────────────────────────────────────────

param(
    [switch]$StagedOnly,
    [switch]$FailOnViolation
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

$textExtensions = @(
    '.cs', '.ps1', '.psm1', '.md', '.json', '.js', '.mjs', '.ts', '.css', '.html',
    '.yml', '.yaml', '.csproj', '.props', '.targets', '.sh', '.txt', '.xml', '.sln', '.axaml'
)

# ⚡ Built as a char[] for String.IndexOfAny rather than scanned byte-by-byte. The obvious per-byte
#    PowerShell loop is correct and unusably slow, because every iteration crosses the interpreter.
#    IndexOfAny does the same work inside .NET. A guard nobody will wait for is a guard nobody runs.
$badChars = [char[]](@(0..31 | Where-Object { $_ -ne 9 -and $_ -ne 10 -and $_ -ne 13 }) + @(127) |
            ForEach-Object { [char]$_ })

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
    $idx = $text.IndexOfAny($badChars)
    if ($idx -lt 0) { continue }   # the overwhelmingly common case: one native scan and done

    while ($idx -ge 0) {
        $b = [int]$text[$idx]
        $name = switch ($b) {
            0 { 'NUL' } 7 { 'BEL' } 8 { 'BACKSPACE' }
            11 { 'VTAB' } 12 { 'FORMFEED' } 27 { 'ESC' } 127 { 'DEL' }
            default { '0x{0:X2}' -f $b }
        }
        $violations += [pscustomobject]@{
            File = $r
            Line = ($text.Substring(0, $idx).Split("`n").Length)
            Char = $name
        }
        $idx = $text.IndexOfAny($badChars, $idx + 1)
    }
}

if ($violations.Count -eq 0) {
    Write-Host '[OK] No raw control characters in tracked text files.' -ForegroundColor Green
    exit 0
}

Write-Host ''
Write-Host "[FAIL] $($violations.Count) raw control character(s):" -ForegroundColor Red
foreach ($v in ($violations | Select-Object -First 25)) {
    Write-Host ("  {0}:{1}  {2}" -f $v.File, $v.Line, $v.Char) -ForegroundColor Yellow
}
if ($violations.Count -gt 25) { Write-Host "  ... and $($violations.Count - 25) more" -ForegroundColor Yellow }
Write-Host ''
Write-Host '  These are invisible in a diff and in review, and an exact-match edit cannot target' -ForegroundColor DarkGray
Write-Host '  them. The usual source is a Windows path through a backslash-escaping language:' -ForegroundColor DarkGray
Write-Host '  "\app-dev" becomes "<BEL>pp-dev". Rewrite the line rather than trying to delete it.' -ForegroundColor DarkGray
Write-Host ''

if ($FailOnViolation) { exit 1 }
exit 0
