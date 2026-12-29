# csw v3.1.1

## Global Claude instructions, now grouped under headings

The installer's ready-made instructions are rewritten and sorted into three sections:

```markdown
<!-- global-instructions:start -->
# Global instructions

### Permissions & Safety
- Ask before installing any packages, dependencies (global or project-level), apps, or extensions.
- Ask before creating a new private package inside the Turborepo `packages` folder.
- Ask before deleting files, dropping data, or performing any irreversible action.
- Do not generate or migrate database schema changes, and do not run database queries unless explicitly asked.
- Do not commit or push changes unless explicitly asked.

### Workflow & Communication
- If a request is ambiguous or could lead to unintended results, ask for clarification before writing code.
- A Claude browser extension is installed for testing—ask before running browser tests, and never install a headless browser.

### Code Style & Architecture
- Follow the existing coding style of the project.
- Use existing components, utilities and codes from the `packages` folder when available; ask before creating new ones.
- Use Tailwind CSS v4 syntax and class styles.
- Keep code comments concise (one line max). When editing files, shorten lengthy comments and remove unnecessary ones.
<!-- global-instructions:end -->
```

You can still edit, add, or delete any line before saving.

## What changed

- **Headings:** start a line with `###` in the text box to make it a heading. Headings are kept when you run the installer again.
- **New markers:** the block in `CLAUDE.md` now sits between `global-instructions` markers instead of `csw:instructions`.

## Upgrading

`csw --update` does **not** open the instructions box. Run the installer again instead:

**macOS / Linux / WSL**

```bash
curl -fsSL https://raw.githubusercontent.com/siamahnaf/csw/main/install.sh | bash
```

**Windows (PowerShell)**

```powershell
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/siamahnaf/csw/main/install-windows.ps1" -OutFile "$env:TEMP\install-windows.ps1"; powershell -ExecutionPolicy Bypass -File "$env:TEMP\install-windows.ps1"
```

### If you saved instructions with v3.1.0

The box opens with **your saved list**, not the new one. Press **Enter** to keep it; the old markers are replaced for you.

To start from the new list instead, delete the block between the `csw:instructions` markers in `~/.claude/CLAUDE.md` (Windows: `%USERPROFILE%\.claude\CLAUDE.md`), including both marker lines, then run the installer.

## Notes

- The previous `CLAUDE.md` is backed up to `CLAUDE.md.bak` when you save.
- New instructions apply to Claude Code sessions started after you save them.
