# csw v3.1.0

## Set global Claude instructions during install

The installer now opens a text box filled with ready-made instructions for Claude. Edit the list, press **Enter**, and Claude Code follows it in every project.

```
Claude will follow these in every project. Edit, add, or delete lines:
Enter save   Ctrl+N new line   Ctrl+K delete line   Ctrl+C skip

  1. Do not install any package, app, extension, etc. without asking the user.
  2. Write code that follows the existing code style.
  3. Do not generate or migrate database schema changes.
  4. Do not run any query on database data unless I ask.
  5. Do not write code when you are confused; ask for details first.
  6. Do not commit or push unless I ask.
  7. Ask before deleting files, dropping data, or running anything else that is hard to undo.
  8. If a request is unclear in a way that would change the result, ask me before starting.
  9. Ask before adding a new dependency.
 10. Ask before creating a private package.
 11. Keep code comments to one short line or less. Do not add big multi-line comments.
 12.
```

| Key | What it does |
|---|---|
| Type, arrow keys, Backspace | Edit the text |
| `Ctrl+N` | Add a new line |
| `Ctrl+K` | Delete the current line |
| `Enter` | Save |
| `Ctrl+C` | Skip, change nothing |

### Where they are saved

The instructions go in `~/.claude/CLAUDE.md` (Windows: `%USERPROFILE%\.claude\CLAUDE.md`, or `CLAUDE_CONFIG_DIR` if set), between two `csw:instructions` markers.

| Situation | What happens |
|---|---|
| No `CLAUDE.md` | Creates one with your instructions |
| You already have a `CLAUDE.md` | Keeps your content, adds the instructions at the end, and backs up the original to `CLAUDE.md.bak` |
| You run the installer again | Opens the box with your saved list, so you can change it |
| You save an empty list | Removes the csw instructions and keeps the rest of the file |
| No terminal, such as in CI | Skips this step and finishes the install |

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

## Notes

- New instructions apply to Claude Code sessions started after you save them.
- Uninstalling csw leaves the instructions in place. To remove them, delete the marked block from `CLAUDE.md`.
