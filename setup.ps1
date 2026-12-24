# setup.ps1
#
# cephalo setup script (Windows PowerShell).
# Creates project structure based on user choices.
#
# Usage:
#   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
#   .\setup.ps1

[CmdletBinding()]
param(
    [string]$WorkType = "",        # empty = ask interactively
    [string]$Structure = "",
    [string]$Scaffolding = "",
    [string]$Target = "",          # empty = ask or stay here
    [switch]$NonInteractive = $false
)

# ==========================================================
# Error handling (terminating errors)
# ==========================================================
# When the script is launched by double-click or "Run with PowerShell",
# Windows auto-closes the window on exit. The trap below prints a clear
# message for a terminating error and pauses, so the user can read it.
# It does not run on Ctrl+C: PowerShell stops the pipeline without
# invoking trap or catch blocks (only finally blocks run), so after
# Ctrl+C a double-clicked window still closes at once.

$script:SetupInterrupted = $false

# Pause-BeforeClose must be defined BEFORE the trap: PowerShell traps are
# scope-wide, but function definitions execute in order, so if an early
# statement throws, the trap must not reference a function that does not
# exist yet.
function Pause-BeforeClose($Reason = "done") {
    # Only pause if we have an interactive console; in CI / piped runs, exit.
    if ($Host.UI.RawUI -and -not $NonInteractive) {
        Write-Host ""
        switch ($Reason) {
            "cancelled" { Write-Host "Press Enter to close..." }
            "error"     { Write-Host "Press Enter to close (check the messages above)..." }
            default     { Write-Host "Press Enter to close..." }
        }
        try { $null = Read-Host } catch { Start-Sleep -Seconds 3 }
    }
}

# Keep Ctrl+C a signal (the default), not console input. Under redirected
# stdio (CI, pipes, no console) touching the console handle throws 'The
# handle is invalid', so it must be guarded, or every -NonInteractive/
# automation run dies before doing any work.
try {
    [Console]::TreatControlCAsInput = $false
} catch {
    # No real console (redirected stdio). Ctrl+C handling is irrelevant here.
}
$null = Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action {
    # Only called on actual exit; used only to hint at the pause below
} -ErrorAction SilentlyContinue

trap {
    # Runs on any terminating error (not on Ctrl+C, see above)
    $script:SetupInterrupted = $true
    Write-Host ""
    Write-Host ""
    Write-Host "! Setup cancelled or failed." -ForegroundColor Yellow
    Write-Host "  Any directories created up to this point remain in place." -ForegroundColor DarkGray
    Write-Host "  Re-run the script to resume; existing items will be skipped." -ForegroundColor DarkGray
    if ($_.Exception.Message) {
        Write-Host ""
        Write-Host "  Details: $($_.Exception.Message)" -ForegroundColor DarkGray
    }
    if (Get-Command Pause-BeforeClose -ErrorAction SilentlyContinue) {
        Pause-BeforeClose "cancelled"
    }
    exit 130
}

# ==========================================================
# Template location sanity check
# ==========================================================
# The script scaffolds into the CURRENT directory (and, with -Target,
# copies the template FROM it). If the current directory is not a cephalo
# template - e.g. the script was invoked by path from somewhere else -
# the result would be a project without agents, workflows, or templates.
# Mirrors the equivalent guard in setup.sh.

# Absolute paths with .NET checks: Windows PowerShell 5.1 resolves relative
# paths wrongly when the current folder contains [ ] (see Resolve-ProjectPath).
function Test-CephaloTemplate([string]$Dir) {
    return [bool]($Dir -and
        [System.IO.File]::Exists([System.IO.Path]::Combine($Dir, "setup.ps1")) -and
        [System.IO.Directory]::Exists([System.IO.Path]::Combine($Dir, ".claude")) -and
        [System.IO.Directory]::Exists([System.IO.Path]::Combine($Dir, "templates")))
}

# A path as a single-quoted PowerShell literal, for the commands printed to
# paste: in double quotes, a $ or backtick in a folder name is evaluated
# (a pasted Remove-Item would delete a different folder). PowerShell also
# reads U+2018-U+201B as single quotes, so those are doubled too.
function ConvertTo-PSLiteral([string]$Text) {
    return "'" + ($Text -replace "['$([char]0x2018)$([char]0x2019)$([char]0x201A)$([char]0x201B)]", '$0$0') + "'"
}
$StartDir = (Get-Location).ProviderPath
# Windows PowerShell 5.1 started in a folder whose name contains [ ] (e.g.
# "powershell -File .\setup.ps1" there) cannot enter it and starts in its own
# $PSHOME instead. Then fall back to the folder the process was started in
# or, failing that, the folder of this script, and move there.
if (-not (Test-CephaloTemplate $StartDir)) {
    $ProcessDir = [System.Environment]::CurrentDirectory
    if (Test-CephaloTemplate $ProcessDir) {
        $StartDir = $ProcessDir
    } elseif ($StartDir.TrimEnd('\', '/') -eq "$PSHOME".TrimEnd('\', '/') -and (Test-CephaloTemplate $PSScriptRoot)) {
        $StartDir = $PSScriptRoot
    }
    if (Test-CephaloTemplate $StartDir) { Set-Location -LiteralPath $StartDir }
}
if (-not (Test-CephaloTemplate $StartDir)) {
    $ScriptDir = $PSScriptRoot
    Write-Host ""
    Write-Host "Error: the current directory does not look like a cephalo template" -ForegroundColor Red
    Write-Host "(setup.ps1, .claude/ and templates/ expected in: $(Get-Location))." -ForegroundColor Red
    if ($ScriptDir -and (Test-Path -LiteralPath (Join-Path $ScriptDir ".claude"))) {
        Write-Host "The template appears to be at: $ScriptDir" -ForegroundColor Yellow
        Write-Host "Run:  Set-Location -LiteralPath $(ConvertTo-PSLiteral $ScriptDir); .\setup.ps1 [args]" -ForegroundColor Yellow
        Write-Host "Use -Target PATH to create the project elsewhere." -ForegroundColor Yellow
    }
    Pause-BeforeClose "error"
    exit 2
}

# ==========================================================
# Helpers
# ==========================================================

function Write-Header($Text) {
    Write-Host ""
    Write-Host ("=" * 60) -ForegroundColor Cyan
    Write-Host $Text -ForegroundColor Cyan
    Write-Host ("=" * 60) -ForegroundColor Cyan
}

function Write-Step($Text) {
    Write-Host ""
    Write-Host "-> $Text" -ForegroundColor Yellow
}

function Ask-Choice($Question, $Options) {
    Write-Host ""
    Write-Host $Question -ForegroundColor Cyan
    for ($i = 0; $i -lt $Options.Length; $i++) {
        Write-Host "  $($i+1). $($Options[$i])"
    }
    do {
        $answer = Read-Host "Choice (1-$($Options.Length))"
        if ($null -eq $answer) {
            # EOF (stdin closed, e.g. an unattended run without -NonInteractive).
            # An empty Enter returns "", not $null, and is handled below.
            Write-Host ""
            Write-Host "Error: input closed before a choice was made." -ForegroundColor Red
            Write-Host "For unattended runs, pass -WorkType, -Structure, -Scaffolding and -NonInteractive." -ForegroundColor Red
            exit 2
        }
        $n = 0
        $ok = [int]::TryParse($answer, [ref]$n)
        $valid = $ok -and $n -ge 1 -and $n -le $Options.Length
        if (-not $valid) {
            Write-Host "Please enter a number between 1 and $($Options.Length)." -ForegroundColor Yellow
        }
    } while (-not $valid)
    return $Options[$n-1]
}

# Absolute path for a path relative to the project root. The helpers below
# work on absolute paths with .NET file APIs instead of Test-Path, New-Item
# and Copy-Item: Windows PowerShell 5.1 resolves RELATIVE paths wrongly when
# the current folder contains [ ] (e.g. "Thesis [final]"), and .NET knows no
# wildcards. They also stop on failure (a .NET exception or throw), so the
# trap above reports it and exits 130 instead of reporting success with
# parts of the structure missing.
$script:ProjectRoot = ""
function Resolve-ProjectPath([string]$Path) {
    $Path = $Path.Replace('\', [string][System.IO.Path]::DirectorySeparatorChar)
    if ([System.IO.Path]::IsPathRooted($Path)) { return $Path }
    return [System.IO.Path]::Combine($script:ProjectRoot, $Path)
}

function Create-DirSafe($Path) {
    $abs = Resolve-ProjectPath $Path
    if ([System.IO.Directory]::Exists($abs)) {
        Write-Host "  . $Path (exists)" -ForegroundColor Gray
        return
    }
    if ([System.IO.File]::Exists($abs)) {
        throw "Could not create directory '$Path': a file of that name is in the way"
    }
    [void][System.IO.Directory]::CreateDirectory($abs)
    Write-Host "  + $Path" -ForegroundColor Green
}

function Create-Gitkeep($Path) {
    $kp = [System.IO.Path]::Combine((Resolve-ProjectPath $Path), ".gitkeep")
    if (-not [System.IO.File]::Exists($kp)) { [System.IO.File]::WriteAllText($kp, "") }
}

function Write-Utf8NoBom($Path, $Content) {
    # PowerShell 5.1's "Set-Content -Encoding UTF8" writes a UTF-8 BOM.
    # For cross-platform compatibility (Linux tools, Git hooks), we avoid the BOM.
    #
    # Resolve relative paths against the project root, NOT the process working
    # directory: Set-Location (used by the -Target flow) changes only
    # PowerShell's location, and [IO.Path]::GetFullPath would silently write
    # .gitignore/.gitattributes into the original template folder.
    $encoding = New-Object System.Text.UTF8Encoding $false
    $absolute = Resolve-ProjectPath $Path
    [System.IO.File]::WriteAllText($absolute, $Content, $encoding)
}

function Merge-MissingLines([string]$TemplateFile, [string]$ProjectFile) {
    # Append to the project's file the rules of the template's file that it
    # lacks (blank and comment lines aside), under one comment line, as
    # setup.sh does. Returns how many rules were added. CR and a UTF-8 BOM
    # (dropped by ReadAllText) are ignored when comparing, so a file edited
    # on Windows is not filled with duplicates.
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $existing = [System.IO.File]::ReadAllText($ProjectFile, $utf8)
    $have = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($line in ($existing -split "`n")) { [void]$have.Add($line.TrimEnd("`r")) }
    $missing = New-Object System.Collections.Generic.List[string]
    foreach ($line in ([System.IO.File]::ReadAllText($TemplateFile, $utf8) -split "`n")) {
        $line = $line.TrimEnd("`r")
        if ($line -eq "" -or $line.StartsWith("#")) { continue }
        if ($have.Add($line)) { $missing.Add($line) }
    }
    if ($missing.Count -gt 0) {
        # Keep the file's last line intact if it has no line break.
        $text = ""
        if ($existing.Length -gt 0 -and -not $existing.EndsWith("`n")) { $text = "`n" }
        $text += "`n# Added by cephalo setup: template rules this file lacked`n" + ($missing -join "`n") + "`n"
        [System.IO.File]::AppendAllText($ProjectFile, $text, $utf8)
    }
    return $missing.Count
}

function Copy-TemplateIfExists($Template, $Destination, $FallbackContent) {
    # Never overwrite an existing state file. Re-running setup must preserve the
    # user's accumulated 00_Status.md / 00_Decisions.md / 00_Feedback_log.md
    # (the framework's central status document and append-only decisions log),
    # mirroring Create-DirSafe's skip-if-exists behavior.
    $DestinationAbs = Resolve-ProjectPath $Destination
    $TemplateAbs = Resolve-ProjectPath $Template
    if ([System.IO.File]::Exists($DestinationAbs)) {
        Write-Host "  . $Destination (exists, kept)" -ForegroundColor Gray
        return
    }
    if ([System.IO.File]::Exists($TemplateAbs)) {
        [System.IO.File]::Copy($TemplateAbs, $DestinationAbs)
        Write-Host "  + $Destination" -ForegroundColor Green
    } else {
        Write-Utf8NoBom $Destination $FallbackContent
        Write-Host "  + $Destination (minimal fallback)" -ForegroundColor Green
    }
}

function Install-GuardSettings([string]$Dir) {
    # .claude\settings.json runs the cephalo guard (docs\scripts.md, "cephalo
    # guard"). Copied only where it is missing (a byte copy, no BOM): a user's
    # own settings are kept, and "Next steps" names the template to merge when
    # they lack the guard. Mirrors install_guard_settings in setup.sh.
    $Template = Resolve-ProjectPath "templates\claude_settings.json"
    if (-not [System.IO.File]::Exists($Template)) { return }
    if ($Dir -eq ".") { $Rel = ".claude\settings.json" } else { $Rel = "$Dir\.claude\settings.json" }
    $Dest = Resolve-ProjectPath $Rel
    # also a link (one that points nowhere too) or a folder: kept, never copied into
    if ([System.IO.File]::Exists($Dest) -or [System.IO.Directory]::Exists($Dest) -or
        (Get-Item -LiteralPath $Dest -Force -ErrorAction SilentlyContinue)) {
        $HasGuard = $false
        try { $HasGuard = [System.IO.File]::ReadAllText($Dest) -cmatch 'cephalo_guard' } catch { $HasGuard = $false }
        if ($HasGuard) {
            Write-Host "  . $Rel (exists, kept)" -ForegroundColor Gray
        } else {
            Write-Host "  . $Rel (exists, kept: it does not run the cephalo guard)" -ForegroundColor Yellow
            $script:GuardMerge += $Rel
        }
        return
    }
    [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($Dest))
    [System.IO.File]::Copy($Template, $Dest)
    Write-Host "  + $Rel" -ForegroundColor Green
}

function Find-GuardShell {
    # The shell Claude Code runs a hook command in: on Windows Git Bash, never
    # the bash.exe of WSL in System32, elsewhere sh. "" without one.
    if ($env:OS -ne "Windows_NT") {
        $Sh = Get-Command sh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($Sh) { return $Sh.Source }
        return ""
    }
    $Candidates = @()
    if ($env:CLAUDE_CODE_GIT_BASH_PATH) { $Candidates += $env:CLAUDE_CODE_GIT_BASH_PATH }
    $Git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($Git) {
        # ...\Git\cmd\git.exe, ...\Git\bin\git.exe or ...\Git\mingw64\bin\git.exe
        $Up = [System.IO.Path]::GetDirectoryName($Git.Source)
        for ($i = 0; $i -lt 2; $i++) {
            $Up = [System.IO.Path]::GetDirectoryName($Up)
            if (-not $Up) { break }
            $Candidates += "$Up\bin\bash.exe"
        }
    }
    foreach ($Base in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) { if ($Base) { $Candidates += "$Base\Git\bin\bash.exe" } }
    if ($env:LOCALAPPDATA) { $Candidates += "$($env:LOCALAPPDATA)\Programs\Git\bin\bash.exe" }
    foreach ($c in $Candidates) { if ([System.IO.File]::Exists($c)) { return $c } }
    return ""
}

function Get-GuardState {
    # A test call through scripts/cephalo_guard.sh, as Claude Code's hook sends
    # one: an echo into a file, which rule S1 stops. "active", or why
    # nothing is checked. It changes no file of the project and never stops
    # setup. Mirrors probe_guard in setup.sh.
    if (-not [System.IO.File]::Exists((Resolve-ProjectPath "scripts\cephalo_guard.sh"))) { return "scripts/cephalo_guard.sh is missing" }
    $Shell = Find-GuardShell
    if (-not $Shell) { return "Git Bash was not found, which runs it (Git for Windows)" }
    $Call = '{"session_id":"setup-' + $PID + '","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"echo test > notes.md"}}'
    # Windows PowerShell turns a native command's stderr into an error record,
    # which would end the script under "Stop".
    $ErrorActionPreference = "Continue"
    $SavedDir = $env:CLAUDE_PROJECT_DIR
    $SavedOff = $env:CEPHALO_GUARD_OFF
    $Out = ""
    $Pushed = $false
    try {
        Push-Location -LiteralPath $script:ProjectRoot
        $Pushed = $true
        $env:CLAUDE_PROJECT_DIR = $script:ProjectRoot
        $env:CEPHALO_GUARD_OFF = $null
        $Out = ($Call | & $Shell -c 'exec sh scripts/cephalo_guard.sh' 2>$null) -join ""
    } catch {
        $Out = ""
    } finally {
        $env:CLAUDE_PROJECT_DIR = $SavedDir
        $env:CEPHALO_GUARD_OFF = $SavedOff
        if ($Pushed) { Pop-Location }
    }
    if ($Out -cmatch 'cephalo guard S1') { return "active" }
    if ($Out -cmatch 'cephalo guard: (.+?); nothing was checked') { return $Matches[1] }
    return "a test call was not stopped"
}

function Resolve-CephaloConfiguration {
    # Normalize + validate WorkType/Structure/Scaffolding (script scope).
    # Accept both the interactive menu strings (e.g. "Flat (single directory,
    # simple)") and the documented short CLI forms (e.g. "Flat"), then reject
    # anything else. Without this, a typo like -Structure Longform (or an unset
    # value under -NonInteractive) falls through every structure branch and the
    # script prints a false "Setup complete" with an empty workflow hint and
    # wrong next-step paths.
    # Idempotent: canonical values re-validate unchanged, so it is safe to call
    # this both early (before the -Target template copy) and again after the
    # interactive prompts.

    # An empty value can only get here under -NonInteractive (the prompts fill
    # in every missing value otherwise); name the missing parameters instead of
    # reporting an "invalid" empty value.
    if ($script:WorkType -eq "" -or $script:Structure -eq "" -or $script:Scaffolding -eq "") {
        Write-Host ""
        Write-Host "Error: -NonInteractive requires -WorkType, -Structure and -Scaffolding." -ForegroundColor Red
        Write-Host "  Example: .\setup.ps1 -WorkType `"Bachelor thesis`" -Structure Long-form -Scaffolding full -NonInteractive" -ForegroundColor Red
        exit 2
    }

    $validWorkTypes = @("Seminar paper", "Presentation", "Bachelor thesis", "Master thesis", "Dissertation")
    if ($validWorkTypes -notcontains $script:WorkType) {
        Write-Host ""
        Write-Host "Error: invalid work type '$($script:WorkType)'." -ForegroundColor Red
        Write-Host "  Valid options: $($validWorkTypes -join ', ')" -ForegroundColor Red
        exit 2
    }

    # Structure: normalize to the canonical short form that every downstream
    # branch and the next-steps hint compare against.
    if ($script:Structure -match "^Flat") {
        $script:Structure = "Flat"
    } elseif ($script:Structure -match "^Long-form") {
        $script:Structure = "Long-form"
    } elseif ($script:Structure -match "^Multi-project") {
        $script:Structure = "Multi-project"
    } else {
        Write-Host ""
        Write-Host "Error: invalid structure '$($script:Structure)'." -ForegroundColor Red
        Write-Host "  Valid options: Flat, Long-form, Multi-project" -ForegroundColor Red
        exit 2
    }

    # Seminar papers and presentations have flat workflows only: with
    # Long-form or Multi-project, setup would suggest a thesis workflow for
    # them. The interactive menu and the setup assistant pick Flat anyway.
    if ($script:WorkType -in @("Seminar paper", "Presentation") -and $script:Structure -ne "Flat") {
        Write-Host ""
        Write-Host "Error: '$($script:WorkType)' uses the Flat structure; there is no $($script:Structure) workflow for it." -ForegroundColor Red
        Write-Host "  Use: -Structure Flat" -ForegroundColor Red
        exit 2
    }

    # Scaffolding: accept "Minimal...", "Standard...", and the CLI shorthand "full".
    if ($script:Scaffolding -match "^Minimal") {
        $script:Scaffolding = "Minimal"
    } elseif ($script:Scaffolding -match "^Standard" -or $script:Scaffolding -match "^(full|Full)$") {
        $script:Scaffolding = "Standard"
    } else {
        Write-Host ""
        Write-Host "Error: invalid scaffolding '$($script:Scaffolding)'." -ForegroundColor Red
        Write-Host "  Valid options: Standard (or 'full'), Minimal" -ForegroundColor Red
        exit 2
    }
}

# ==========================================================
# Start
# ==========================================================

Write-Header "cephalo setup"
Write-Host ""
Write-Host "This script prepares a project directory for academic work."
Write-Host "Current location: $(Get-Location)"
Write-Host ""
Write-Host "NOTE: The agent files (in .claude/, workflows/, etc.) and the" -ForegroundColor Gray
Write-Host "project content will coexist in this directory. Claude Code needs" -ForegroundColor Gray
Write-Host "both. This is expected and correct." -ForegroundColor Gray
Write-Host ""
Write-Host "You can cancel at any time with Ctrl+C; already-created directories" -ForegroundColor Gray
Write-Host "will stay in place and the next run will skip them." -ForegroundColor Gray
Write-Host ""

# ==========================================================
# Early validation (before any template copy)
# ==========================================================
# When all three configuration values were supplied as parameters, or under
# -NonInteractive (where nothing will prompt for a missing value), validate
# them BEFORE the -Target template copy below: a typo in -WorkType/-Structure/
# -Scaffolding must fail fast instead of leaving a stray template copy at the
# target (which would then also block the corrected non-interactive retry with
# "Refusing to copy into non-empty directory"). Mirrors setup.sh, which
# validates its positional arguments up front. Interactive runs with missing
# values are validated after the prompts instead.

# An empty -Target (e.g. an unset variable: -Target $ThesisDir) is not the
# same as none: it must not fall through to a setup of the template folder
# itself. setup.sh rejects an empty --target the same way.
if ($PSBoundParameters.ContainsKey('Target') -and [string]::IsNullOrWhiteSpace($Target)) {
    Write-Host ""
    Write-Host "Error: -Target requires a path." -ForegroundColor Red
    exit 2
}

if ($NonInteractive -or ($WorkType -ne "" -and $Structure -ne "" -and $Scaffolding -ne "")) {
    Resolve-CephaloConfiguration
}

# ==========================================================
# Target directory handling
# ==========================================================
# If -Target is given or the user chooses a different directory
# interactively, we copy the cephalo template to that location and
# continue the setup there. The original directory is left intact;
# at the end the user is asked whether to delete it.

$script:SourceDirBeforeMove = ""

# The absolute form of a target path: ~ expanded, resolved against the
# PowerShell location, not the process working directory that GetFullPath
# alone would use (see Write-Utf8NoBom). A trailing separator is dropped
# (not that of a drive root such as C:\): Windows PowerShell 5.1 would pass
# "C:\My Thesis" to git with its closing quote escaped, and git init would
# fail.
function Resolve-TargetPath([string]$Path) {
    # Expand ~ manually for PowerShell (it does not do this by default)
    if ($Path.StartsWith("~")) {
        $Path = Join-Path $env:USERPROFILE $Path.Substring(1).TrimStart('\', '/')
    }
    $Path = [System.IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path))
    $Root = [System.IO.Path]::GetPathRoot($Path)
    if ($Path.Length -gt $Root.Length) { $Path = $Path.TrimEnd('\', '/') }
    return $Path
}

# Whether an absolute path lies inside the template folder (not equal to
# it), compared case-insensitively as on Windows.
function Test-InsideTemplate([string]$Path) {
    $Prefix = $StartDir.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
    return $Path.TrimEnd('\', '/').StartsWith($Prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

# Interactive Target prompt
if ($Target -eq "" -and -not $NonInteractive) {
    Write-Host ""
    Write-Host "Where should the project be created?" -ForegroundColor Cyan
    Write-Host "  1. Here (current location: $(Get-Location))"
    Write-Host "  2. Choose a different directory"
    Write-Host ""
    while ($true) {
        $locChoice = Read-Host "Your choice [1-2, default 1]"
        if ([string]::IsNullOrWhiteSpace($locChoice)) { $locChoice = "1" }
        if ($locChoice -eq "1") { break }
        if ($locChoice -eq "2") {
            Write-Host ""
            Write-Host "Enter a target path. The cephalo template will be copied there,"
            Write-Host "and the project structure will be created inside it."
            Write-Host "Example: C:\Users\You\Documents\Bachelorarbeit_KMU_OSS"
            while ($true) {
                $Target = Read-Host "Target path"
                # Explorer's "Copy as path" adds double quotes; a Windows path never contains them.
                if ($Target) { $Target = $Target.Trim().Trim('"') }
                if ([string]::IsNullOrWhiteSpace($Target)) {
                    Write-Host "Empty path - using current location instead." -ForegroundColor Yellow
                    $Target = ""
                    break
                }
                # A path that cannot be resolved (a drive letter that does not
                # exist, such as an unplugged USB stick) is asked for again too.
                try {
                    $InsidePath = Resolve-TargetPath $Target
                } catch {
                    $Why = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
                    Write-Host "Cannot use that path: $Why" -ForegroundColor Yellow
                    Write-Host "Enter a full path, such as the example above,"
                    Write-Host "or leave it empty to set up here."
                    continue
                }
                # A folder inside the template, such as a bare folder name, cannot
                # take a copy of it: ask again rather than end the run with the
                # error below, which a -Target gets.
                if (-not (Test-InsideTemplate $InsidePath)) { break }
                Write-Host "That folder lies inside the cephalo template folder:" -ForegroundColor Yellow
                Write-Host "  $InsidePath" -ForegroundColor Yellow
                Write-Host "Enter a full path outside it, such as the example above,"
                Write-Host "or leave it empty to set up here."
            }
            break
        }
        Write-Host "Please enter 1 or 2."
    }
}

# Process Target if specified
if ($Target -ne "") {
    try {
        $Target = Resolve-TargetPath $Target
    } catch {
        # Otherwise the script-level trap would report a cancelled run (exit 130).
        $Why = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
        Write-Host ""
        Write-Host "Error: cannot resolve target path '$Target': $Why" -ForegroundColor Red
        Pause-BeforeClose "error"
        exit 2
    }
    $SourceDir = $StartDir

    if ($Target -eq $SourceDir) {
        Write-Host "Target path equals current location - proceeding here." -ForegroundColor Gray
        $Target = ""
    } elseif ($Target.TrimEnd('\','/') -eq $SourceDir.TrimEnd('\','/')) {
        Write-Host "Target path equals current location - proceeding here." -ForegroundColor Gray
        $Target = ""
    } else {
        # Refuse a target INSIDE the template directory: the copy would try to
        # copy the source into one of its own subdirectories (self-copy), fail
        # mid-way, and leave a half-populated directory behind. Reject up front
        # (case-insensitive on Windows) with an actionable message.
        if (Test-InsideTemplate $Target) {
            Write-Host ""
            Write-Host "Error: the target directory must not be inside the cephalo template directory." -ForegroundColor Red
            Write-Host "  Template: $SourceDir" -ForegroundColor Red
            Write-Host "  Target:   $Target" -ForegroundColor Red
            Write-Host "  Choose a target outside the template folder, or run without -Target to set up here." -ForegroundColor Red
            Pause-BeforeClose "error"
            exit 2
        }
    }
}

# ==========================================================
# Interactive prompts
# ==========================================================

if (-not $NonInteractive) {
    if ($WorkType -eq "") {
        $WorkType = Ask-Choice "What kind of work is this? (A bachelor thesis with data of your own, such as a survey: choose Master thesis)" @(
            "Seminar paper",
            "Presentation",
            "Bachelor thesis",
            "Master thesis",
            "Dissertation"
        )
    }
    
    if ($Structure -eq "") {
        if ($WorkType -in @("Seminar paper", "Presentation")) {
            $Structure = "Flat"
            Write-Host ""
            Write-Host "For '$WorkType', using flat structure automatically." -ForegroundColor Gray
        } else {
            $Structure = Ask-Choice "What project structure?" @(
                "Flat (single directory, simple)",
                "Long-form (phase-based directories, centralized state)",
                "Multi-project (proposal + main work + defense, separated)"
            )
        }
    }
    
    if ($Scaffolding -eq "") {
        $Scaffolding = Ask-Choice "How much scaffolding should the script pre-create?" @(
            "Standard (full phase directories, ready to use)",
            "Minimal (only base structure; let the style-resolver add more based on your guidelines)"
        )
    }
}

# ==========================================================
# Normalize + validate configuration
# ==========================================================
# Re-validation after the interactive prompts (idempotent for values already
# canonicalized by the early-validation call above).

Resolve-CephaloConfiguration

Write-Host ""
Write-Host "Configuration:" -ForegroundColor Cyan
Write-Host "  Work type:   $WorkType" -ForegroundColor White
Write-Host "  Structure:   $Structure" -ForegroundColor White
Write-Host "  Scaffolding: $Scaffolding" -ForegroundColor White
if ($Target -ne "") { Write-Host "  Target:      $Target" -ForegroundColor White }
Write-Host ""
if ($NonInteractive) {
    Write-Host "(Non-interactive mode: proceeding without confirmation)" -ForegroundColor Gray
} else {
    $confirm = Read-Host "Proceed? (y/j = yes, n = no)"
    if ($null -eq $confirm) {
        # EOF (stdin closed): fail instead of reporting a successful "Cancelled."
        Write-Host ""
        Write-Host "Error: input closed before confirmation." -ForegroundColor Red
        Write-Host "For unattended runs, pass -WorkType, -Structure, -Scaffolding and -NonInteractive." -ForegroundColor Red
        exit 2
    }
    if ($confirm -notmatch '^(y|j|yes|ja)$') {
        Write-Host "Cancelled." -ForegroundColor Yellow
        exit 0
    }
}

# ==========================================================
# Copy the template to -Target (after the confirmation)
# ==========================================================
# Only now, so that a declined "Proceed?" or an interrupted prompt leaves
# no template copy behind (as in setup.sh).
# Paths use -LiteralPath: with -Path, PowerShell reads [ ] in a folder name
# (e.g. "Thesis [final]") as a wildcard pattern and misses the real folder.

if ($Target -ne "") {
    $SourceDir = $StartDir
    # Started from a project (set up here earlier), not a bare template: the
    # copy carries its own 00_Status.md, styleguide.md, chapters and so on.
    $SourceIsProject = @("00_Status.md", "00_Shared_Materials", "workspace", "styleguide.md" |
        Where-Object { Test-Path -LiteralPath (Join-Path $SourceDir $_) }).Count -gt 0
    
    # Create parent directory chain if needed
    $TargetParent = Split-Path -Parent $Target
    if ($TargetParent -and -not (Test-Path -LiteralPath $TargetParent)) {
        Write-Host "Creating parent directory: $TargetParent" -ForegroundColor Gray
        try {
            New-Item -ItemType Directory -Path $TargetParent -Force -ErrorAction Stop | Out-Null
        } catch {
            Write-Host "Error: cannot create parent directory '$TargetParent'." -ForegroundColor Red
            Pause-BeforeClose "error"
            exit 2
        }
    }
    
    # Handle existing target
    $TargetWasEmpty = $true
    if (Test-Path -LiteralPath $Target) {
        if (Test-Path -LiteralPath $Target -PathType Container) {
            # Folder metadata alone (Thumbs.db, desktop.ini, a .DS_Store from a
            # Mac) does not make the target non-empty, as in setup.sh.
            $existing = Get-ChildItem -LiteralPath $Target -Force -ErrorAction SilentlyContinue |
                Where-Object { @(".DS_Store", "Thumbs.db", "desktop.ini") -notcontains $_.Name }
            if ($existing) {
                $TargetWasEmpty = $false
                # Copied over another project, a project's own files would
                # replace that project's, though the warning below says they are kept.
                if ($SourceIsProject) {
                    Write-Host ""
                    Write-Host "Error: this folder is a project, not a bare template (it has 00_Status.md, workspace\ or the like)," -ForegroundColor Red
                    Write-Host "  and the target is not empty: this project's status files, styleguide and chapters would replace the target's." -ForegroundColor Red
                    Write-Host "  To update the target, run setup from a fresh cephalo template folder." -ForegroundColor Red
                    Pause-BeforeClose "error"
                    exit 2
                }
                Write-Host ""
                Write-Host "Warning: target directory already exists and is not empty:" -ForegroundColor Yellow
                Write-Host "  $Target" -ForegroundColor Yellow
                Write-Host ""
                Write-Host "Copying replaces files of the same name with the template's version:"
                Write-Host "  .claude\agents\, workflows\, checklists\, templates\, scripts\, docs\,"
                Write-Host "  CLAUDE.md, README.md and the template's other top-level files."
                Write-Host "Files the template does not contain (00_Status.md, phase folders,"
                Write-Host "guidelines\, styleguide.md, ...) are kept. The project's own .gitignore"
                Write-Host "and .gitattributes are kept too; template rules they lack are appended."
                Write-Host ""
                if (-not $NonInteractive) {
                    $overwriteAns = Read-Host "Continue and copy into this directory? [y/N]"
                    if ($overwriteAns -notmatch '^(y|Y|j|J|yes|Yes|ja|Ja)$') {
                        Write-Host "Aborted."
                        exit 1
                    }
                } else {
                    Write-Host "Refusing to copy into non-empty directory in non-interactive mode." -ForegroundColor Red
                    Write-Host "  Nothing was changed. Name a folder that does not exist yet or is empty, and put your own" -ForegroundColor Red
                    Write-Host "  files into the new project afterwards. To update a project that is already there, run" -ForegroundColor Red
                    Write-Host "  .\setup.ps1 without -NonInteractive: it then asks before it copies." -ForegroundColor Red
                    exit 2
                }
            }
        } else {
            Write-Host "Error: target path exists and is not a directory." -ForegroundColor Red
            Pause-BeforeClose "error"
            exit 2
        }
    } else {
        New-Item -ItemType Directory -Path $Target -Force | Out-Null
    }
    
    # Copy cephalo template, excluding .git and local build/runtime artifacts
    # that the repo's own .gitignore protects (__pycache__, *.pyc, venvs, and
    # Claude Code's own worktrees/local settings). These must not leak into
    # a freshly scaffolded project. The setup-wizard launcher
    # (cephalo-setup*, also a renamed re-download) is skipped too: it embeds the absolute path it was
    # generated for and would otherwise be committed with the project.
    Write-Verbose "Copying template from '$SourceDir' to target '$Target'"
    Write-Host ""
    Write-Host "Copying cephalo template to target..." -ForegroundColor Cyan
    $ExcludedTopLevelNames = @(".git", ".github", "__pycache__", ".venv", "venv")
    # The project's own .gitignore/.gitattributes may hold rules the user
    # added (docs/git_introduction.md suggests it): they are not replaced,
    # but completed with the template's rules after the copy.
    $KeepNames = @()
    if (-not $TargetWasEmpty) {
        foreach ($KeepName in ".gitignore", ".gitattributes") {
            if ([System.IO.File]::Exists([System.IO.Path]::Combine($Target, $KeepName)) -and
                [System.IO.File]::Exists([System.IO.Path]::Combine($SourceDir, $KeepName))) {
                $KeepNames += $KeepName
            }
        }
    }
    try {
        Get-ChildItem -LiteralPath $SourceDir -Force | Where-Object {
            $ExcludedTopLevelNames -notcontains $_.Name -and $KeepNames -notcontains $_.Name -and
            $_.Extension -ne ".pyc" -and $_.Name -notlike "cephalo-setup*"
        } | ForEach-Object {
            if ($_.Name -eq ".claude" -and $_.PSIsContainer) {
                # Copy .claude item by item, like setup.sh's tar excludes:
                # the template's Claude Code worktrees and local settings must
                # not land in (or, in a non-empty target, overwrite) the project's.
                $ClaudeTarget = [System.IO.Path]::Combine($Target, ".claude")
                [void][System.IO.Directory]::CreateDirectory($ClaudeTarget)
                Get-ChildItem -LiteralPath $_.FullName -Force | Where-Object {
                    $_.Name -ne "worktrees" -and $_.Name -ne "settings.local.json"
                } | ForEach-Object {
                    Copy-Item -LiteralPath $_.FullName -Destination $ClaudeTarget -Recurse -Force -ErrorAction Stop
                }
            } else {
                Copy-Item -LiteralPath $_.FullName -Destination $Target -Recurse -Force -ErrorAction Stop
            }
        }
    } catch {
        Write-Host "Error during copy: $($_.Exception.Message)" -ForegroundColor Red
        Pause-BeforeClose "error"
        exit 3
    }

    # The top-level filter above only excludes matches at the copy root;
    # Copy-Item -Recurse still pulls in nested __pycache__/.venv/etc. that
    # live inside copied subdirectories. Sweep those out of the target too,
    # but only if the target was empty or new: in a non-empty target the user
    # confirmed, these names may be the user's own files (e.g. a venv).
    if ($TargetWasEmpty) {
        Get-ChildItem -LiteralPath $Target -Recurse -Force -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -in @("__pycache__", ".venv", "venv") } |
            ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
        Get-ChildItem -LiteralPath $Target -Recurse -Force -File -Filter "*.pyc" -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }

    # Sanity check after copy
    if (-not (Test-Path -LiteralPath (Join-Path $Target "setup.ps1")) -or -not (Test-Path -LiteralPath (Join-Path $Target ".claude"))) {
        Write-Host "Error: copy appears incomplete. Aborting." -ForegroundColor Red
        Write-Host "  Source: $SourceDir" -ForegroundColor Red
        Write-Host "  Target: $Target" -ForegroundColor Red
        Pause-BeforeClose "error"
        exit 3
    }
    
    Write-Host "+ Template copied to: $Target" -ForegroundColor Green
    foreach ($KeepName in $KeepNames) {
        $KeepTemplate = [System.IO.Path]::Combine($SourceDir, $KeepName)
        try {
            $added = Merge-MissingLines $KeepTemplate ([System.IO.Path]::Combine($Target, $KeepName))
            Write-Host ". $KeepName kept (project's own); template rules added: $added" -ForegroundColor Gray
        } catch {
            Write-Host "! $KeepName kept, but the template's rules could not be added: compare it with $KeepTemplate" -ForegroundColor Yellow
        }
    }
    Write-Host ""
    
    $script:SourceDirBeforeMove = $SourceDir
    $script:ProjectRoot = $Target
    Set-Location -LiteralPath $Target
    Write-Verbose "Changed PowerShell location to target: $Target"
}
if (-not $script:ProjectRoot) { $script:ProjectRoot = $StartDir }

$IsMinimal = $Scaffolding -match "^Minimal"
# Multi-project: shared\ entries left from an earlier cephalo version.
$OldShared = @()
# Claude Code settings kept without the cephalo guard (Install-GuardSettings).
$GuardMerge = @()
Write-Verbose "Resolved configuration: WorkType='$WorkType', Structure='$Structure', Scaffolding='$Scaffolding' (minimal=$IsMinimal)."
Write-Verbose "Working location: $((Get-Location).Path)"

# ==========================================================
# Flat structure
# ==========================================================

if ($Structure -match "^Flat") {
    Write-Verbose "Scaffolding branch: Flat"
    Write-Step "Creating flat structure"
    
    Create-DirSafe "workspace"
    Create-DirSafe "workspace\sources"
    Create-DirSafe "workspace\sources\_guidelines"
    
    if (-not $IsMinimal) {
        Create-DirSafe "workspace\sources\extracts"
        Create-DirSafe "workspace\output"
        Create-DirSafe "workspace\output\chapters"
        Create-Gitkeep "workspace\sources\extracts"
        Create-Gitkeep "workspace\output\chapters"
        
        if ($WorkType -eq "Presentation") {
            Create-DirSafe "workspace\output\slides"
            Create-DirSafe "workspace\data"
        }
        
        if ($WorkType -in @("Master thesis", "Dissertation")) {
            Create-DirSafe "workspace\methods"
            Create-DirSafe "workspace\data"
            Create-DirSafe "workspace\data\raw"
            Create-DirSafe "workspace\data\processed"
            Create-DirSafe "workspace\data\scripts"
            Create-DirSafe "workspace\data\outputs"
            Create-Gitkeep "workspace\data\raw"
            Create-Gitkeep "workspace\data\processed"
        }
    }
    
    $WorkflowHint = switch ($WorkType) {
        "Seminar paper"  { "seminar_2agent.yaml" }
        "Presentation"   { "presentation_3agent.yaml" }
        "Bachelor thesis" { "bachelor_5agent.yaml" }
        "Master thesis"  { "master_7agent.yaml" }
        "Dissertation"   { "master_7agent.yaml (adapt as needed)" }
    }
}

# ==========================================================
# Long-form structure
# ==========================================================

elseif ($Structure -match "^Long-form") {
    Write-Verbose "Scaffolding branch: Long-form"
    Write-Step "Creating long-form structure"

    Create-DirSafe "guidelines"
    
    if (-not $IsMinimal) {
        Create-DirSafe "01_Proposal"
        Create-DirSafe "02_Literature"
        Create-DirSafe "02_Literature\extracts"
        Create-DirSafe "02_Literature\sources"
        Create-DirSafe "03_Theory_chapters"
        Create-DirSafe "06_Discussion_Conclusion"
        Create-DirSafe "07_Introduction"
        Create-DirSafe "08_Formal_Review"
        Create-DirSafe "08_Formal_Review\format_reports"
        Create-DirSafe "08_Formal_Review\submissions"
        
        if ($WorkType -in @("Master thesis", "Dissertation")) {
            Create-DirSafe "04_Methods"
            Create-DirSafe "05_Empirical"
            Create-DirSafe "05_Empirical\data"
            Create-DirSafe "05_Empirical\data\raw"
            Create-DirSafe "05_Empirical\data\processed"
            Create-DirSafe "05_Empirical\data\scripts"
            Create-DirSafe "05_Empirical\data\outputs"
            Create-Gitkeep "05_Empirical\data\raw"
            Create-Gitkeep "05_Empirical\data\processed"
        }
    }
    
    # Central state files always
    Write-Step "Creating central state files"
    Copy-TemplateIfExists "templates\status.md" "00_Status.md" "# Project Status`n"
    Copy-TemplateIfExists "templates\decisions.md" "00_Decisions.md" "# Architectural Decisions`n"
    Copy-TemplateIfExists "templates\feedback_log.md" "00_Feedback_log.md" "# Feedback Log`n"
    
    if ($WorkType -in @("Master thesis", "Dissertation")) {
        $WorkflowHint = "master_7agent_longform.yaml"
    } else {
        $WorkflowHint = "bachelor_5agent_longform.yaml"
    }
}

# ==========================================================
# Multi-project structure
# ==========================================================

elseif ($Structure -match "^Multi-project") {
    Write-Verbose "Scaffolding branch: Multi-project"
    Write-Step "Creating multi-project structure"

    $MainName = "02_Main_Work"
    
    # Shared materials
    Create-DirSafe "00_Shared_Materials"
    Create-DirSafe "00_Shared_Materials\guidelines"
    Create-DirSafe "00_Shared_Materials\course_materials"
    
    # Proposal
    Create-DirSafe "01_Proposal"
    if (-not $IsMinimal) {
        Create-DirSafe "01_Proposal\01_Research"
        Create-DirSafe "01_Proposal\02_Outline"
        Create-DirSafe "01_Proposal\03_Drafting"
        Create-DirSafe "01_Proposal\04_Submission"
    }
    
    # Main work
    Create-DirSafe $MainName
    if (-not $IsMinimal) {
        Create-DirSafe "$MainName\01_Proposal_Reference"
        Create-DirSafe "$MainName\02_Literature"
        Create-DirSafe "$MainName\02_Literature\extracts"
        Create-DirSafe "$MainName\02_Literature\sources"
        Create-DirSafe "$MainName\03_Theory_chapters"
        Create-DirSafe "$MainName\06_Discussion_Conclusion"
        Create-DirSafe "$MainName\07_Introduction"
        Create-DirSafe "$MainName\08_Formal_Review"
        Create-DirSafe "$MainName\08_Formal_Review\format_reports"
        Create-DirSafe "$MainName\08_Formal_Review\submissions"
        
        if ($WorkType -in @("Master thesis", "Dissertation")) {
            Create-DirSafe "$MainName\04_Methods"
            Create-DirSafe "$MainName\05_Empirical"
            Create-DirSafe "$MainName\05_Empirical\data"
            Create-DirSafe "$MainName\05_Empirical\data\raw"
            Create-DirSafe "$MainName\05_Empirical\data\processed"
            Create-DirSafe "$MainName\05_Empirical\data\scripts"
            Create-DirSafe "$MainName\05_Empirical\data\outputs"
            Create-Gitkeep "$MainName\05_Empirical\data\raw"
            Create-Gitkeep "$MainName\05_Empirical\data\processed"
        }
    }
    
    # Defense
    Create-DirSafe "03_Defense"
    if (-not $IsMinimal) {
        Create-DirSafe "03_Defense\01_Slides"
        Create-DirSafe "03_Defense\02_Speaker_Notes"
        Create-DirSafe "03_Defense\03_Defense_Prep"
        Create-DirSafe "03_Defense\04_Handout"
        Create-DirSafe "03_Defense\05_Rehearsals"
        Create-DirSafe "03_Defense\06_Defense_Day"
        Create-Gitkeep "03_Defense\04_Handout"
        Create-Gitkeep "03_Defense\05_Rehearsals"
    }
    
    # The agents read ..\00_Shared_Materials\ directly. Earlier versions
    # linked or copied it into each sub-project as shared\: name such an
    # entry in "Next steps" (a copy may hold changes), never delete it.
    foreach ($p in @("01_Proposal", $MainName, "03_Defense")) {
        $SharedPath = Resolve-ProjectPath "$p\shared"
        if ([System.IO.Directory]::Exists($SharedPath) -or [System.IO.File]::Exists($SharedPath)) { $OldShared += "$p\shared" }
    }
    
    # Central files per sub-project
    Write-Step "Creating central state files per sub-project"
    foreach ($p in @("01_Proposal", $MainName, "03_Defense")) {
        Copy-TemplateIfExists "templates\status.md" "$p\00_Status.md" "# Status: $p`n"
        Copy-TemplateIfExists "templates\decisions.md" "$p\00_Decisions.md" "# Decisions: $p`n"
        Copy-TemplateIfExists "templates\feedback_log.md" "$p\00_Feedback_log.md" "# Feedback Log: $p`n"
    }
    
    $WorkflowHint = "proposal_workflow.yaml, bachelor/master_*_longform.yaml, defense_workflow.yaml (per sub-project)"
}

# ==========================================================
# Claude Code hooks (cephalo guard)
# ==========================================================

Write-Step "Claude Code hooks (cephalo guard)"
Install-GuardSettings "."
if ($Structure -match "^Multi-project") {
    # Claude Code opens each sub-project as a project of its own and does not
    # read the settings of the folder above it.
    foreach ($p in @("01_Proposal", $MainName, "03_Defense")) { Install-GuardSettings $p }
}
$GuardState = Get-GuardState
if ($GuardState -ne "active") {
    Write-Host "  ! cephalo guard: installed, but inactive ($GuardState)" -ForegroundColor Yellow
} elseif ($GuardMerge.Count -gt 0) {
    Write-Host "  ! cephalo guard: works here, but the settings kept above do not run it" -ForegroundColor Yellow
} else {
    Write-Host "  + cephalo guard: active (a test call was stopped)" -ForegroundColor Green
}

# ==========================================================
# Git setup (always)
# ==========================================================

Write-Verbose "Initializing Git repository and ignore/attributes files"
Write-Step "Git repository"

$GitignoreContent = @"
# System files
.DS_Store
Thumbs.db
desktop.ini

# Temporary Office files
~`$*.docx
~`$*.pptx
~`$*.xlsx
~WRL*.tmp
.~lock.*#

# Editor directories
.vscode/
.idea/
*.swp

# Python
__pycache__/
*.pyc
.venv/
venv/

# Research data — never commit it: raw data may carry personal identifiers
**/data/raw/*
**/data/processed/*

# Keep placeholders
!**/data/raw/.gitkeep
!**/data/raw/README.md
!**/data/processed/.gitkeep

# Scratch files of the agents (they delete them before a chat ends)
_scratch/

# Claude Code runtime artifacts (in every folder: in a multi-project
# setup, Claude Code is opened on a sub-project)
**/.claude/worktrees/
**/.claude/settings.local.json
"@

if (-not [System.IO.File]::Exists((Resolve-ProjectPath ".gitignore"))) {
    # The here-string above inherits this .ps1 file's line endings (CRLF in a
    # Windows checkout with core.autocrlf=true), but the repo-root .gitignore
    # (and most POSIX tooling) uses LF. Normalize to LF and add the trailing
    # newline the here-string omits after its last line, so the generated file
    # matches the repo-root .gitignore byte-for-byte.
    $GitignoreContentLf = ($GitignoreContent -replace "`r`n", "`n") + "`n"
    Write-Utf8NoBom ".gitignore" $GitignoreContentLf
    Write-Host "  + .gitignore" -ForegroundColor Green
} else {
    Write-Host "  . .gitignore (exists)" -ForegroundColor Gray
}

$GitattributesContent = @"
*.docx filter=lfs diff=lfs merge=lfs -text
*.pptx filter=lfs diff=lfs merge=lfs -text
*.pdf filter=lfs diff=lfs merge=lfs -text
*.xlsx filter=lfs diff=lfs merge=lfs -text
*.png filter=lfs diff=lfs merge=lfs -text
*.jpg filter=lfs diff=lfs merge=lfs -text
"@

# As for .gitignore: LF endings plus the trailing newline the here-string
# omits. The template ships its own .gitattributes (line-ending rules only),
# so after a -Target copy or in an in-place setup the file usually exists
# already: append the LFS rules unless it has some (no duplicates on re-run).
$GitattributesContentLf = ($GitattributesContent -replace "`r`n", "`n") + "`n"
if (-not [System.IO.File]::Exists((Resolve-ProjectPath ".gitattributes"))) {
    Write-Utf8NoBom ".gitattributes" $GitattributesContentLf
    Write-Host "  + .gitattributes" -ForegroundColor Green
} else {
    $ExistingGitattributes = [System.IO.File]::ReadAllText((Resolve-ProjectPath ".gitattributes"), [System.Text.Encoding]::UTF8)
    if ($ExistingGitattributes -notmatch "filter=lfs") {
        if ($ExistingGitattributes -and -not $ExistingGitattributes.EndsWith("`n", [System.StringComparison]::Ordinal)) {
            $ExistingGitattributes += "`n"
        }
        Write-Utf8NoBom ".gitattributes" ($ExistingGitattributes + $GitattributesContentLf)
        Write-Host "  + .gitattributes (LFS rules appended)" -ForegroundColor Green
    } else {
        Write-Host "  . .gitattributes (exists)" -ForegroundColor Gray
    }
}

$GitDir = Resolve-ProjectPath ".git"
if (-not ([System.IO.Directory]::Exists($GitDir) -or [System.IO.File]::Exists($GitDir))) {
    # Check git separately from git-lfs, so a missing LFS doesn't mask
    # a successful git init. Mirrors the behavior of setup.sh.
    $gitAvailable = $null -ne (Get-Command git -ErrorAction SilentlyContinue)
    if (-not $gitAvailable) {
        Write-Host "  ! Git not available. Install from https://git-scm.com" -ForegroundColor Yellow
    } else {
        # A native command does not throw on failure: check $LASTEXITCODE.
        $gitInitOk = $false
        try {
            git -C $script:ProjectRoot init | Out-Null
            $gitInitOk = ($LASTEXITCODE -eq 0)
        } catch { }
        if ($gitInitOk) {
            Write-Host "  + Git repository initialized" -ForegroundColor Green
        } else {
            Write-Host "  ! git init failed. Re-run manually to see the error: git init" -ForegroundColor Red
        }
        
        $lfsAvailable = $null -ne (Get-Command git-lfs -ErrorAction SilentlyContinue)
        if ($gitInitOk -and $lfsAvailable) {
            $lfsOk = $false
            try {
                # --local: the LFS filters go into this repository's config,
                # not into the user's global .gitconfig.
                git -C $script:ProjectRoot lfs install --local | Out-Null
                $lfsOk = ($LASTEXITCODE -eq 0)
            } catch { }
            if ($lfsOk) {
                Write-Host "  + Git LFS enabled" -ForegroundColor Green
            } else {
                Write-Host "  ! Git LFS present but 'git lfs install --local' failed. Large files will not use LFS." -ForegroundColor Yellow
            }
        } elseif ($gitInitOk) {
            Write-Host "  . Git LFS not available - skipping. Install from https://git-lfs.com if you expect large files." -ForegroundColor Gray
        }
    }
} else {
    Write-Host "  . Git repository exists" -ForegroundColor Gray
}

# ==========================================================
# Summary
# ==========================================================

Write-Header "Setup complete"
Write-Host ""
Write-Host "Work type:    $WorkType" -ForegroundColor White
Write-Host "Structure:    $Structure" -ForegroundColor White
Write-Host "Scaffolding:  $Scaffolding" -ForegroundColor White
Write-Host ""
Write-Host "Suggested workflow: $WorkflowHint" -ForegroundColor Cyan
Write-Host ""
Write-Host "Next steps:" -ForegroundColor Yellow
# Keep the step numbers contiguous whether or not the minimal-only step prints.
$stepNo = 1
Write-Host "$stepNo. Place institutional guidelines into:"
if ($Structure -eq "Flat") {
    Write-Host "   -> workspace\sources\_guidelines\"
} elseif ($Structure -match "Long-form") {
    Write-Host "   -> guidelines\"
} else {
    Write-Host "   -> 00_Shared_Materials\guidelines\"
    if ($OldShared.Count -gt 0) {
        Write-Host "   No longer used (the agents read ..\00_Shared_Materials\): $($OldShared -join ' ')" -ForegroundColor Yellow
        Write-Host "   Delete them in Explorer or Finder: on the command line, deleting a link can" -ForegroundColor Yellow
        Write-Host "   empty 00_Shared_Materials\. Move changes out of a copy first (docs\multiproject_structure.md)." -ForegroundColor Yellow
    }
}
Write-Host ""
$stepNo++
if ($Structure -match "^Multi-project") {
    Write-Host "$stepNo. Open a sub-project (e.g. 01_Proposal\) in Claude Code - not this root -"
    Write-Host "   and invoke the style-resolver:"
} elseif ($WorkType -in @("Seminar paper", "Presentation")) {
    # No orchestrator: the first message names the workflow (README.md, step 4).
    Write-Host "$stepNo. Open this directory in Claude Code; in the first message, name"
    Write-Host "   workflows\$WorkflowHint and ask for steps 0.0 and 0.5:"
    Write-Host "   (put your sources, PDF or plain text, into workspace\sources\ first)"
} else {
    Write-Host "$stepNo. Open this directory in Claude Code and invoke the style-resolver:"
}
Write-Host "   (see README.md, Quick start step 4)"
Write-Host ""

if ($IsMinimal) {
    $stepNo++
    Write-Host "$stepNo. The style-resolver will propose additional subdirectories" -ForegroundColor Yellow
    Write-Host "   based on your guidelines. Review and confirm before creation." -ForegroundColor Yellow
    Write-Host ""
}

if ($GuardMerge.Count -gt 0) {
    $stepNo++
    Write-Host "$stepNo. These Claude Code settings were kept and do not run the cephalo guard:" -ForegroundColor Yellow
    Write-Host "   $($GuardMerge -join ' ')" -ForegroundColor Yellow
    Write-Host "   To use it, merge the hooks of templates\claude_settings.json into them" -ForegroundColor Yellow
    Write-Host "   (docs\scripts.md, `"cephalo guard`")." -ForegroundColor Yellow
    Write-Host ""
}

if ($GuardState -ne "active") {
    $stepNo++
    Write-Host "$stepNo. The cephalo guard is installed, but inactive: $GuardState." -ForegroundColor Yellow
    Write-Host "   A project works without it. The guard needs Python 3.9 or later (python.org);" -ForegroundColor Yellow
    Write-Host "   run setup again afterwards to test it (docs\scripts.md, `"cephalo guard`")." -ForegroundColor Yellow
    Write-Host ""
}

$stepNo++
Write-Host "$stepNo. Git commit:"
Write-Host "   git add ."
Write-Host "   git commit -m 'meta: initial setup ($WorkType, $Structure)'"
Write-Host ""

# ==========================================================
# Offer to clean up the original source folder (if we copied)
# ==========================================================

if ($script:SourceDirBeforeMove -and (Test-Path -LiteralPath $script:SourceDirBeforeMove)) {
    # Started from a project ($SourceIsProject, set before the copy), not a
    # bare template: the copy left out its .git history and local Claude Code
    # files, so it is not offered for deletion.
    Write-Host "The original cephalo template folder is still at:" -ForegroundColor Gray
    Write-Host "  $($script:SourceDirBeforeMove)" -ForegroundColor Gray
    Write-Host ""
    if ($SourceIsProject) {
        Write-Host "! That folder is a project, not a bare template (it has 00_Status.md, workspace/ or the like)." -ForegroundColor Yellow
        Write-Host "  Kept: its Git history and local Claude Code files were not copied. Delete it only if you no longer need them." -ForegroundColor Yellow
    } elseif (-not $NonInteractive) {
        $delAns = Read-Host "Delete it now? [y/N]"
        if ($delAns -match '^(y|Y|j|J|yes|Yes|ja|Ja)$') {
            # Safety: only delete if it still looks like a cephalo template
            if ((Test-Path -LiteralPath (Join-Path $script:SourceDirBeforeMove "setup.ps1")) -and `
                (Test-Path -LiteralPath (Join-Path $script:SourceDirBeforeMove ".claude"))) {
                try {
                    # Set-Location moved only PowerShell's location: the process
                    # working directory is still the template folder, and Windows
                    # cannot delete a folder that is a process's working directory.
                    [System.Environment]::CurrentDirectory = $script:ProjectRoot
                    # -ErrorAction Stop: without it a failed (partial) deletion only
                    # printed errors and still reported the folder as deleted.
                    Remove-Item -LiteralPath $script:SourceDirBeforeMove -Recurse -Force -ErrorAction Stop
                    Write-Host "+ Original folder deleted." -ForegroundColor Green
                } catch {
                    Write-Host "! Could not delete original folder: $($_.Exception.Message)" -ForegroundColor Yellow
                    Write-Host "  Parts of it may be gone already. Close other windows open in it, then delete the rest manually." -ForegroundColor Yellow
                }
            } else {
                Write-Host "! Source folder no longer looks like a cephalo template." -ForegroundColor Yellow
                Write-Host "  Skipped for safety. Please review and delete manually if needed." -ForegroundColor Yellow
            }
        } else {
            Write-Host "Kept. You can delete it later manually." -ForegroundColor Gray
        }
    } else {
        Write-Host "Non-interactive run: keeping the original in place." -ForegroundColor Gray
        Write-Host "Delete manually if no longer needed:" -ForegroundColor Gray
        Write-Host "  Remove-Item -LiteralPath $(ConvertTo-PSLiteral $script:SourceDirBeforeMove) -Recurse -Force" -ForegroundColor Gray
    }
    Write-Host ""
}

Pause-BeforeClose "done"
