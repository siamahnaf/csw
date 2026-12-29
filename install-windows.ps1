#Requires -Version 5.1
# install-windows.ps1 — CSW Windows Installer

$ErrorActionPreference = "Stop"

$REPO        = "siamahnaf/csw"
$BRANCH      = if ($env:BRANCH) { $env:BRANCH } else { "main" }
$TARBALL     = "https://codeload.github.com/$REPO/tar.gz/refs/heads/$BRANCH"
$INSTALL_DIR = Join-Path $env:LOCALAPPDATA "csw"

function Write-Step    { param($Msg) Write-Host "==>  $Msg" -ForegroundColor Cyan }
function Write-Success { param($Msg) Write-Host "[OK]  $Msg" -ForegroundColor Green }
function Write-Err     { param($Msg) Write-Host "[ERR]  $Msg" -ForegroundColor Red }
function Write-Info    { param($Msg) Write-Host "[INFO] $Msg" -ForegroundColor Blue }
function Write-Warn    { param($Msg) Write-Host "[WARN] $Msg" -ForegroundColor Yellow }
function Write-KV      { param($K,$V) Write-Host ("  {0,-12} {1}" -f "${K}:", $V) -ForegroundColor DarkGray }
function Write-HR      { Write-Host "────────────────────────────────────────" -ForegroundColor DarkGray }

if ($env:OS -ne "Windows_NT") {
    Write-Err "This installer is for Windows only. Use install.sh on macOS/Linux/WSL."
    exit 1
}

Write-Host ""
Write-HR
Write-Host "CSW Installer (Windows)" -ForegroundColor Magenta
Write-Host "  $REPO @ $BRANCH" -ForegroundColor DarkGray
Write-HR
Write-KV "Install Dir" $INSTALL_DIR
Write-HR
Write-Host ""

# PowerShell version check
Write-Step "Checking PowerShell version..."
if ($PSVersionTable.PSVersion.Major -lt 5) {
    Write-Err "PowerShell 5.1 or later is required. Current: $($PSVersionTable.PSVersion)"
    exit 1
}
Write-Success "PowerShell $($PSVersionTable.PSVersion)"

# Create install directory
Write-Step "Creating install directory..."
if (-not (Test-Path $INSTALL_DIR)) {
    New-Item -ItemType Directory -Path $INSTALL_DIR -Force | Out-Null
}
Write-Success "$INSTALL_DIR"

# Download & extract
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) "csw_install_$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

try {
    Write-Step "Downloading csw..."
    Write-Info "Source: ${REPO}@${BRANCH}"
    $tarFile = Join-Path $tmp "repo.tar.gz"
    Invoke-WebRequest -Uri $TARBALL -OutFile $tarFile -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
    Write-Success "Downloaded tarball"

    Write-Step "Extracting..."
    $p = Start-Process "tar" -ArgumentList @("-xzf", $tarFile, "-C", $tmp) -Wait -PassThru -NoNewWindow
    if ($p.ExitCode -ne 0) { throw "tar failed with exit code $($p.ExitCode)" }
    Write-Success "Extracted"

    $repoDir = Get-ChildItem $tmp -Directory | Where-Object { $_.Name -like "csw-*" } | Select-Object -First 1
    if ($null -eq $repoDir) { throw "Could not find extracted repo directory in $tmp" }
    Write-Info "Repo dir: $($repoDir.FullName)"

    # Install main script
    Write-Step "Installing files..."
    $scriptSrc  = Join-Path $repoDir.FullName "ccswitch-windows.ps1"
    $scriptDest = Join-Path $INSTALL_DIR "ccswitch-windows.ps1"
    if (-not (Test-Path $scriptSrc)) { throw "ccswitch-windows.ps1 not found in tarball" }
    Copy-Item $scriptSrc $scriptDest -Force

    # Create csw.cmd wrapper (absolute path baked in, same pattern as Unix bin/csw)
    $wrapperDest = Join-Path $INSTALL_DIR "csw.cmd"
    $wrapperContent = "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$scriptDest`" %*"
    Set-Content -Path $wrapperDest -Value $wrapperContent -Encoding ASCII -Force

    Write-Success "Installed binaries"

    # Read version from installed script
    $installedVersion = "unknown"
    try {
        $line = Get-Content $scriptDest | Where-Object { $_ -match '\$CSW_VERSION\s*=\s*"([0-9]+\.[0-9]+\.[0-9]+)"' } | Select-Object -First 1
        if ($line -match '"([0-9]+\.[0-9]+\.[0-9]+)"') { $installedVersion = $Matches[1] }
    } catch {}

} catch {
    Write-Err "Installation failed: $_"
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    exit 1
}

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue

# Add to user PATH
Write-Step "Adding to user PATH..."
$currentPath = [System.Environment]::GetEnvironmentVariable("PATH", "User")
if ($currentPath -notlike "*$INSTALL_DIR*") {
    [System.Environment]::SetEnvironmentVariable("PATH", "$currentPath;$INSTALL_DIR", "User")
    Write-Success "Added $INSTALL_DIR to user PATH."
} else {
    Write-Success "Already in user PATH."
}

# Let sessions continue after an account switch.
# Claude Code asks before continuing a session that began on another account.
# CLAUDE_CODE_DISABLE_ACCOUNT_DIALOG=1 (official) turns that prompt off.
function Set-AccountDialogEnv {
    $key       = "CLAUDE_CODE_DISABLE_ACCOUNT_DIALOG"
    $configDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE ".claude" }
    $settings  = Join-Path $configDir "settings.json"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)

    Write-Step "Configuring Claude Code settings..."
    try {
        $raw = if (Test-Path $settings) { [System.IO.File]::ReadAllText($settings) } else { "" }

        if ([string]::IsNullOrWhiteSpace($raw)) {
            if (-not (Test-Path $configDir)) { New-Item -ItemType Directory -Path $configDir -Force | Out-Null }
            $json = "{`n  `"env`": {`n    `"$key`": `"1`"`n  }`n}`n"
            [System.IO.File]::WriteAllText($settings, $json, $utf8NoBom)
            Write-Success "Created $settings with env.$key=1"
            return
        }

        try { $obj = $raw | ConvertFrom-Json -ErrorAction Stop } catch { $obj = $null }
        if ($null -eq $obj -or $obj -isnot [System.Management.Automation.PSCustomObject]) {
            Write-Warn "$settings is not valid JSON; left unchanged. Add env.$key=`"1`" yourself."
            return
        }

        if ($null -ne $obj.env -and "$($obj.env.$key)" -eq "1") {
            Write-Success "env.$key already set in $settings"
            return
        }

        if ($null -eq $obj.env) {
            $obj | Add-Member -NotePropertyName env -NotePropertyValue ([PSCustomObject]@{}) -Force
        }
        $obj.env | Add-Member -NotePropertyName $key -NotePropertyValue "1" -Force

        $out = $obj | ConvertTo-Json -Depth 100
        $null = $out | ConvertFrom-Json -ErrorAction Stop   # sanity check before writing

        Copy-Item $settings "$settings.bak" -Force
        $tmpSettings = "$settings.csw-tmp"
        [System.IO.File]::WriteAllText($tmpSettings, $out, $utf8NoBom)
        Move-Item $tmpSettings $settings -Force
        Write-Success "Added env.$key=1 to $settings (backup: settings.json.bak)"
    } catch {
        Write-Warn "Could not update ${settings}: $_"
        Write-Warn "Add this yourself: `"env`": { `"$key`": `"1`" }"
    }
}
Set-AccountDialogEnv

# Global Claude instructions (CLAUDE.md).
# csw only manages the lines between its markers. Keep in sync with install.sh.
$INSTRUCTION_PRESETS = @(
    '### Permissions & Safety',
    'Ask before installing any packages, dependencies (global or project-level), apps, or extensions.',
    'Ask before creating a new private package inside the Turborepo `packages` folder.',
    'Ask before deleting files, dropping data, or performing any irreversible action.',
    'Do not generate or migrate database schema changes, and do not run database queries unless explicitly asked.',
    'Do not commit or push changes unless explicitly asked.',
    '### Workflow & Communication',
    'If a request is ambiguous or could lead to unintended results, ask for clarification before writing code.',
    "A Claude browser extension is installed for testing$([char]0x2014)ask before running browser tests, and never install a headless browser.",
    '### Code Style & Architecture',
    'Follow the existing coding style of the project.',
    'Use existing components, utilities and codes from the `packages` folder when available; ask before creating new ones.',
    'Use Tailwind CSS v4 syntax and class styles.',
    'Keep code comments concise (one line max). When editing files, shorten lengthy comments and remove unnecessary ones.'
)

# Text box in the console. Edits $Lines in place.
# Returns $true when saved with Enter, $false when skipped with Ctrl+C.
function Edit-Lines {
    param([System.Collections.Generic.List[string]]$Lines)

    $width = [Math]::Max(10, [Console]::WindowWidth - 7)
    $view  = [Math]::Max(3, [Console]::WindowHeight - 8)
    $cy = $Lines.Count - 1; $cx = $Lines[$cy].Length
    $first = 0; $drawn = 1; $originTop = [Console]::CursorTop
    $oldCtrlC = [Console]::TreatControlCAsInput
    [Console]::TreatControlCAsInput = $true

    try {
        while ($true) {
            # Word-wrap every line, then draw the part that fits around the cursor.
            $rows = New-Object System.Collections.Generic.List[string]
            $want = 0; $col = 0
            for ($i = 0; $i -lt $Lines.Count; $i++) {
                $text = $Lines[$i]; $start = 0; $label = "{0,3}. " -f ($i + 1)
                do {
                    $len = [Math]::Min($width, $text.Length - $start)
                    if ($start + $len -lt $text.Length) {
                        $space = $text.Substring($start, $len).LastIndexOf(" ")
                        if ($space -ge 0) { $len = $space + 1 }
                    }
                    if ($i -eq $cy -and $cx -ge $start) { $want = $rows.Count; $col = $cx - $start + 5 }
                    $rows.Add($label + $text.Substring($start, $len))
                    $label = "     "; $start += $len
                } while ($start -lt $text.Length)
            }
            if ($want -lt $first) { $first = $want }
            if ($want -ge $first + $view) { $first = $want - $view + 1 }
            if ($first -gt 0 -and $rows.Count - $first -lt $view) { $first = [Math]::Max(0, $rows.Count - $view) }
            $show = [Math]::Min($view, $rows.Count - $first)

            if ($show -gt $drawn) {
                # Make room; the console may scroll, so work out the top row again.
                [Console]::SetCursorPosition(0, $originTop + $drawn - 1)
                [Console]::Write("`n" * ($show - $drawn))
                $originTop = [Console]::CursorTop - $show + 1
            }
            for ($i = 0; $i -lt [Math]::Max($show, $drawn); $i++) {
                [Console]::SetCursorPosition(0, $originTop + $i)
                $rowText = if ($i -lt $show) { $rows[$first + $i] } else { "" }
                [Console]::Write($rowText.PadRight($width + 5))
            }
            $drawn = $show
            [Console]::SetCursorPosition($col, $originTop + $want - $first)

            # Read one key, plus anything already waiting (a paste), before redrawing.
            do {
                $key   = [Console]::ReadKey($true)
                $ctrl  = ($key.Modifiers -band [ConsoleModifiers]::Control) -ne 0
                $split = $false; $back = $false; $line = $Lines[$cy]

                if ($ctrl -and $key.Key -eq "C") { return $false }
                elseif ($key.Key -eq "Enter") {
                    # Enter with more input waiting is a pasted newline, not a save.
                    if ($key.Modifiers -eq 0 -and -not [Console]::KeyAvailable) { return $true }
                    $split = $true
                }
                elseif ($ctrl -and $key.Key -eq "N") { $split = $true }
                elseif ($ctrl -and ($key.Key -eq "K" -or $key.Key -eq "U")) {
                    $Lines.RemoveAt($cy)
                    if ($Lines.Count -eq 0) { $Lines.Add("") }
                    $cy = [Math]::Min($cy, $Lines.Count - 1); $cx = $Lines[$cy].Length
                }
                elseif ($key.Key -eq "Home" -or ($ctrl -and $key.Key -eq "A")) { $cx = 0 }
                elseif ($key.Key -eq "End"  -or ($ctrl -and $key.Key -eq "E")) { $cx = $line.Length }
                elseif ($key.Key -eq "UpArrow") { if ($cy -gt 0) { $cy-- } }
                elseif ($key.Key -eq "DownArrow") {
                    if ($cy -lt $Lines.Count - 1) { $cy++ }
                    elseif ($line -ne "") { $cx = $line.Length; $split = $true }
                }
                elseif ($key.Key -eq "LeftArrow") {
                    if ($cx -gt 0) { $cx-- } elseif ($cy -gt 0) { $cy--; $cx = $Lines[$cy].Length }
                }
                elseif ($key.Key -eq "RightArrow") {
                    if ($cx -lt $line.Length) { $cx++ } elseif ($cy -lt $Lines.Count - 1) { $cy++; $cx = 0 }
                }
                elseif ($key.Key -eq "Backspace") { $back = $true }
                elseif ($key.Key -eq "Delete") {
                    if ($cx -lt $line.Length) { $cx++; $back = $true }
                    elseif ($cy -lt $Lines.Count - 1) { $cy++; $cx = 0; $back = $true }
                }
                else {
                    $c = $key.KeyChar
                    if ($c -eq "`t") { $c = " " }
                    if (-not [char]::IsControl($c)) { $Lines[$cy] = $line.Insert($cx, [string]$c); $cx++ }
                }

                if ($split) {
                    $Lines[$cy] = $line.Substring(0, $cx)
                    $Lines.Insert($cy + 1, $line.Substring($cx))
                    $cy++; $cx = 0
                }
                if ($back) {
                    if ($cx -gt 0) { $Lines[$cy] = $Lines[$cy].Remove($cx - 1, 1); $cx-- }
                    elseif ($cy -gt 0) {
                        $cx = $Lines[$cy - 1].Length
                        $Lines[$cy - 1] += $Lines[$cy]
                        $Lines.RemoveAt($cy); $cy--
                    }
                }
                $cx = [Math]::Min($cx, $Lines[$cy].Length)
            } while ([Console]::KeyAvailable)
        }
    } finally {
        [Console]::TreatControlCAsInput = $oldCtrlC
        [Console]::SetCursorPosition(0, $originTop + $drawn - 1)
        [Console]::Write("`n`n")
    }
}

function Set-GlobalInstructions {
    $configDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE ".claude" }
    $file      = Join-Path $configDir "CLAUDE.md"
    $mStart    = "<!-- global-instructions:start -->"
    $mEnd      = "<!-- global-instructions:end -->"
    $findStart = $mStart
    $findEnd   = $mEnd
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)

    Write-Step "Setting global Claude instructions..."
    if (-not [Environment]::UserInteractive -or [Console]::IsInputRedirected) {
        Write-Info "No terminal to ask on; skipped. Run the installer in a terminal to set them."
        return
    }

    try {
        $raw    = if (Test-Path $file) { [System.IO.File]::ReadAllText($file) } else { "" }
        # Markers written by csw 3.1.0; saving replaces them.
        if ($raw -notmatch "(?m)^<!-- global-instructions:(start|end) -->\r?$") {
            $findStart = "<!-- csw:instructions:start -->"
            $findEnd   = "<!-- csw:instructions:end -->"
        }
        $starts = [regex]::Matches($raw, "(?m)^" + [regex]::Escape($findStart) + "\r?$")
        $ends   = [regex]::Matches($raw, "(?m)^" + [regex]::Escape($findEnd) + "\r?$")
        $hadBlock = $false
        if ($starts.Count -gt 0 -or $ends.Count -gt 0) {
            if ($starts.Count -ne 1 -or $ends.Count -ne 1 -or $starts[0].Index -ge $ends[0].Index) {
                Write-Warn "The instruction markers in $file are damaged; left unchanged."
                return
            }
            $hadBlock = $true
        }

        # On a re-run, start from what was saved last time.
        $items = New-Object System.Collections.Generic.List[string]
        if ($hadBlock) {
            $block = $raw.Substring($starts[0].Index, $ends[0].Index - $starts[0].Index)
            foreach ($l in ($block -split "\r?\n")) {
                if ($l.StartsWith("- ")) { $items.Add($l.Substring(2)) }
                elseif ($l.StartsWith("##")) { $items.Add($l) }
            }
        } else {
            foreach ($p in $INSTRUCTION_PRESETS) { $items.Add($p) }
        }
        $items.Add("")   # empty last line, ready to type on

        Write-Host ""
        Write-Host "Claude will follow these in every project. Edit, add, or delete lines:"
        Write-Host "Start a line with ### to make it a heading."
        Write-Host "Enter save   Ctrl+N new line   Ctrl+K delete line   Ctrl+C skip" -ForegroundColor DarkGray
        Write-Host ""
        if (-not (Edit-Lines -Lines $items)) {
            Write-Info "Skipped; global instructions unchanged."
            return
        }

        $selected = @($items | ForEach-Object { $_.Trim() -replace '^- ', '' } | Where-Object { $_ })
        $count = @($selected | Where-Object { -not $_.StartsWith("##") }).Count
        if ($count -eq 0) { $selected = @() }   # only headings left
        if ($selected.Count -eq 0 -and -not $hadBlock) {
            Write-Info "The list is empty; global instructions unchanged."
            return
        }

        $nl = if ($raw.Contains("`r`n") -or $raw -eq "") { "`r`n" } else { "`n" }
        $newBlock = ""
        if ($selected.Count -gt 0) {
            $lines = @($mStart, "# Global instructions")
            if (-not $selected[0].StartsWith("##")) { $lines += "" }
            foreach ($l in $selected) {
                if ($l.StartsWith("##")) { $lines += @("", $l) } else { $lines += "- " + $l }
            }
            $lines += $mEnd
            $newBlock = ($lines -join $nl) + $nl
        }
        if ($hadBlock) {
            $after = $raw.Substring($ends[0].Index + $findEnd.Length) -replace '^\r?\n', ''
            $out   = $raw.Substring(0, $starts[0].Index) + $newBlock + $after
        } elseif ($raw -ne "") {
            $gap = if ($raw.EndsWith("`n")) { $nl } else { $nl + $nl }
            $out = $raw + $gap + $newBlock
        } else {
            $out = $newBlock
        }

        if (Test-Path $file) { Copy-Item $file "$file.bak" -Force }
        elseif (-not (Test-Path $configDir)) { New-Item -ItemType Directory -Path $configDir -Force | Out-Null }
        [System.IO.File]::WriteAllText($file, $out, $utf8NoBom)
        if ($selected.Count -gt 0) { Write-Success "Saved $count global instruction(s) to $file" }
        else { Write-Success "Removed the global instructions from $file" }
    } catch {
        Write-Warn "Could not set global instructions in ${file}: $_"
    }
}
Set-GlobalInstructions

Write-Host ""
Write-HR
Write-Success "Installed:"
Write-KV "Binary"   "$INSTALL_DIR\csw.cmd"
Write-KV "Library"  "$INSTALL_DIR\ccswitch-windows.ps1"
Write-KV "Version"  $installedVersion
Write-HR
Write-Host ""
Write-Warn "Restart your terminal for PATH changes to take effect."
Write-Info "Then run 'csw -help' to get started."
Write-Host ""
