# csw v3.0.0

## Continue the same conversation after switching accounts

Recent versions of Claude Code (VS Code extension and CLI) stop a conversation after an account switch. You see one of these:

- VS Code: *"Nothing was sent: This session can't continue on your current sign-in… Continue in a copy"*
- CLI: *"This session belongs to another account"*

To keep going you had to copy the conversation, which left you with duplicate chats.

Claude Code has an official setting that turns this prompt off: `CLAUDE_CODE_DISABLE_ACCOUNT_DIALOG=1` ([anthropics/claude-code#113656](https://github.com/anthropics/claude-code/issues/113656)). **The csw installers now add it for you**, so after `csw switch` you can keep typing in the same conversation.

### What the installer does

It checks `~/.claude/settings.json` (Windows: `%USERPROFILE%\.claude\settings.json`, or `CLAUDE_CONFIG_DIR` if set):

| Situation | What happens |
|---|---|
| No settings file | Creates one containing only this setting |
| Setting missing | Adds it under `env`, keeps all your other settings, and backs up the original to `settings.json.bak` |
| Already set | Changes nothing |
| File is not valid JSON | Leaves the file unchanged and prints a warning |

Each case is reported in the install log, for example:

```
==> Configuring Claude Code settings...
[OK]   Added env.CLAUDE_CODE_DISABLE_ACCOUNT_DIALOG=1 to ~/.claude/settings.json (backup: settings.json.bak)
```

## Upgrading

`csw --update` does **not** add the setting. Run the installer again instead:

**macOS / Linux / WSL**

```bash
curl -fsSL https://raw.githubusercontent.com/siamahnaf/csw/main/install.sh | bash
```

**Windows (PowerShell)**

```powershell
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/siamahnaf/csw/main/install-windows.ps1" -OutFile "$env:TEMP\install-windows.ps1"; powershell -ExecutionPolicy Bypass -File "$env:TEMP\install-windows.ps1"
```

Or add the setting to your `settings.json` yourself:

```json
{
  "env": {
    "CLAUDE_CODE_DISABLE_ACCOUNT_DIALOG": "1"
  }
}
```

Then restart Claude Code. In VS Code, run **Developer: Reload Window**.

## Notes

- The setting takes effect only in sessions started after the restart. A session that was already open when you added it may still show the prompt once.
- If you rotate between several accounts, this one setting covers every pair. You don't need to answer "Don't ask again" for each pair.
