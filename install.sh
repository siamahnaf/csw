#!/usr/bin/env bash
set -euo pipefail

PREFIX="${PREFIX:-$HOME/.local}"
BIN_DIR="$PREFIX/bin"
LIB_DIR="$PREFIX/share/csw"

REPO="siamahnaf/csw"
BRANCH="${BRANCH:-main}"
REPO_TARBALL="https://codeload.github.com/${REPO}/tar.gz/refs/heads/${BRANCH}"

# ---------- Colors (ANSI) ----------
RED="$(printf '\033[31m')"
GREEN="$(printf '\033[32m')"
YELLOW="$(printf '\033[33m')"
BLUE="$(printf '\033[34m')"
MAGENTA="$(printf '\033[35m')"
CYAN="$(printf '\033[36m')"
BOLD="$(printf '\033[1m')"
DIM="$(printf '\033[2m')"
RESET="$(printf '\033[0m')"

# ---------- Styled helpers ----------
info()    { printf "%s%s[INFO]%s %s\n"   "$BLUE"   "$BOLD" "$RESET" "$*"; }
warn()    { printf "%s%s[WARN]%s %s\n"   "$YELLOW" "$BOLD" "$RESET" "$*"; }
success() { printf "%s%s[OK]%s   %s\n"   "$GREEN"  "$BOLD" "$RESET" "$*"; }
error()   { printf "%s%s[ERR]%s  %s\n"   "$RED"    "$BOLD" "$RESET" "$*"; }
step()    { printf "%s%s==>%s %s\n"      "$CYAN"   "$BOLD" "$RESET" "$*"; }
kv()      { printf "  %s%s%-10s%s %s\n"  "$DIM"    "$BOLD" "$1:" "$RESET" "$2"; }
hr()      { printf "%s%s────────────────────────────────────────%s\n" "$DIM" "$BOLD" "$RESET"; }

mkdir -p "$BIN_DIR" "$LIB_DIR"

tmp="$(mktemp -d)"
cleanup() { rm -rf "$tmp"; }
trap cleanup EXIT

hr
printf "%s%sCSW Installer%s %s%s(%s@%s)%s\n" \
  "$MAGENTA" "$BOLD" "$RESET" \
  "$DIM" "$BOLD" "$REPO" "$BRANCH" "$RESET"
hr
kv "Prefix" "$PREFIX"
kv "Bin"    "$BIN_DIR"
kv "Lib"    "$LIB_DIR"
hr

step "Downloading csw..."
info "Source: ${REPO}@${BRANCH}"
if ! curl -fsSL "$REPO_TARBALL" -o "$tmp/repo.tar.gz"; then
  error "Download failed. Check your internet or repo/branch name."
  exit 1
fi
success "Downloaded tarball"

step "Extracting..."
tar -xzf "$tmp/repo.tar.gz" -C "$tmp"
success "Extracted"

REPO_DIR="$(find "$tmp" -maxdepth 1 -type d -name 'csw-*' | head -n 1)"
if [[ -z "${REPO_DIR:-}" || ! -d "$REPO_DIR" ]]; then
  error "Could not locate extracted repo folder."
  exit 1
fi
info "Repo dir: $REPO_DIR"

step "Installing files..."
cp -f "$REPO_DIR/ccswitch.sh" "$LIB_DIR/ccswitch.sh"
cp -f "$REPO_DIR/bin/csw" "$BIN_DIR/csw"
chmod +x "$LIB_DIR/ccswitch.sh" "$BIN_DIR/csw"
success "Installed binaries"

# ---- Read installed version from the installed script ----
installed_version="$(
  awk -F'"' '/^[[:space:]]*readonly[[:space:]]+CSW_VERSION=/{print $2; exit}' "$LIB_DIR/ccswitch.sh" 2>/dev/null || true
)"
if [[ -z "${installed_version:-}" ]]; then
  installed_version="unknown"
fi

# ---- Let sessions continue after an account switch ----
# Claude Code asks before continuing a session that began on another account.
# CLAUDE_CODE_DISABLE_ACCOUNT_DIALOG=1 (official) turns that prompt off.
ensure_account_dialog_env() {
  local key="CLAUDE_CODE_DISABLE_ACCOUNT_DIALOG"
  local settings="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"

  step "Configuring Claude Code settings..."
  if ! command -v jq >/dev/null 2>&1; then
    warn "jq not found; skipped. Add this to $settings yourself:"
    printf '  %s"env": { "%s": "1" }%s\n' "$BOLD" "$key" "$RESET"
    return 0
  fi

  if [[ ! -s "$settings" ]]; then
    mkdir -p "$(dirname "$settings")"
    jq -n --arg k "$key" '{env: {($k): "1"}}' > "$settings"
    success "Created $settings with env.$key=1"
    return 0
  fi

  if ! jq -e 'type == "object"' "$settings" >/dev/null 2>&1; then
    warn "$settings is not valid JSON; left unchanged. Add env.$key=\"1\" yourself."
    return 0
  fi

  if [[ "$(jq -r --arg k "$key" '.env[$k] // empty' "$settings")" == "1" ]]; then
    success "env.$key already set in $settings"
    return 0
  fi

  local tmp_settings="$settings.csw-tmp.$$"
  cp -f "$settings" "$settings.bak"
  if jq --arg k "$key" '.env = ((.env // {}) + {($k): "1"})' "$settings" > "$tmp_settings" \
     && jq -e . "$tmp_settings" >/dev/null 2>&1; then
    mv -f "$tmp_settings" "$settings"
    success "Added env.$key=1 to $settings (backup: settings.json.bak)"
  else
    rm -f "$tmp_settings"
    warn "Could not update $settings; left unchanged."
  fi
}
ensure_account_dialog_env

# ---- Global Claude instructions (CLAUDE.md) ----
# csw only manages the lines between its markers. Keep in sync with install-windows.ps1.
INSTRUCTION_PRESETS=(
  '### Permissions & Safety'
  'Ask before installing any packages, dependencies (global or project-level), apps, or extensions.'
  'Ask before creating a new private package inside the Turborepo `packages` folder.'
  'Ask before deleting files, dropping data, or performing any irreversible action.'
  'Do not generate or migrate database schema changes, and do not run database queries unless explicitly asked.'
  'Do not commit or push changes unless explicitly asked.'
  '### Workflow & Communication'
  'If a request is ambiguous or could lead to unintended results, ask for clarification before writing code.'
  'A Claude browser extension is installed for testing—ask before running browser tests, and never install a headless browser.'
  '### Code Style & Architecture'
  'Follow the existing coding style of the project.'
  'Use existing components, utilities and codes from the `packages` folder when available; ask before creating new ones.'
  'Use Tailwind CSS v4 syntax and class styles.'
  'Keep code comments concise (one line max). When editing files, shorten lengthy comments and remove unnecessary ones.'
)

# Text box on the terminal. Edits the ed_lines array in place.
# Returns 0 when saved with Enter, 1 when skipped with Ctrl+C.
edit_lines() {
  local size rows cols width view old_tty ch seq rest pasting=0 result=0
  local cy cx=0 top=0 cur_row=0 i
  exec 3</dev/tty
  old_tty="$(stty -g <&3)" || return 1
  size="$(stty size <&3)"; rows="${size% *}"; cols="${size#* }"
  (( rows > 0 )) || rows=24
  (( cols > 0 )) || cols=80
  width=$((cols - 7)); (( width < 10 )) && width=10
  view=$((rows - 8));  (( view < 3 )) && view=3
  cy=$((${#ed_lines[@]} - 1)); cx=${#ed_lines[cy]}

  # Restore the terminal even if the installer dies mid-edit.
  trap 'stty "$old_tty" <&3 2>/dev/null; printf "\033[?2004l" >/dev/tty; cleanup' EXIT
  # `read -n` turns isig back on, so unbind Ctrl+C to receive it as a key.
  stty -icanon -echo -isig min 1 time 0 intr undef <&3
  printf '\033[?2004h' >/dev/tty   # bracketed paste: pasted newlines don't save

  draw_lines
  while IFS= read -rsn1 -d '' ch <&3; do
    case "$ch" in
      $'\n'|$'\r')
        (( pasting )) || break
        split_line ;;
      $'\003') result=1; break ;;
      $'\016') split_line ;;                                  # Ctrl+N
      $'\001') cx=0 ;;                                        # Ctrl+A
      $'\005') cx=${#ed_lines[cy]} ;;                         # Ctrl+E
      $'\013'|$'\025') delete_line ;;                         # Ctrl+K, Ctrl+U
      $'\177'|$'\010') backspace ;;
      $'\033')
        seq=""
        IFS= read -rsn1 -d '' -t 1 ch <&3 || continue
        if [[ "$ch" == $'\n' || "$ch" == $'\r' ]]; then        # Alt+Enter
          split_line
        elif [[ "$ch" == "[" || "$ch" == "O" ]]; then
          while IFS= read -rsn1 -d '' -t 1 ch <&3; do
            seq="$seq$ch"
            [[ "$ch" == [A-Za-z~] ]] && break
          done
          case "$seq" in
            A) (( cy > 0 )) && cy=$((cy - 1)) ;;
            B) if (( cy < ${#ed_lines[@]} - 1 )); then cy=$((cy + 1))
               elif [[ -n "${ed_lines[cy]}" ]]; then cx=${#ed_lines[cy]}; split_line; fi ;;
            C) if (( cx < ${#ed_lines[cy]} )); then cx=$((cx + 1))
               elif (( cy < ${#ed_lines[@]} - 1 )); then cy=$((cy + 1)); cx=0; fi ;;
            D) if (( cx > 0 )); then cx=$((cx - 1))
               elif (( cy > 0 )); then cy=$((cy - 1)); cx=${#ed_lines[cy]}; fi ;;
            H|1~|7~) cx=0 ;;
            F|4~|8~) cx=${#ed_lines[cy]} ;;
            3~) if (( cx < ${#ed_lines[cy]} )); then cx=$((cx + 1)); backspace
                elif (( cy < ${#ed_lines[@]} - 1 )); then cy=$((cy + 1)); cx=0; backspace; fi ;;
            200~) pasting=1 ;;
            201~) pasting=0 ;;
          esac
        fi ;;
      *)
        [[ "$ch" == $'\t' ]] && ch=" "
        if [[ "$ch" != [[:cntrl:]] ]]; then
          rest="${ed_lines[cy]}"
          ed_lines[cy]="${rest:0:cx}$ch${rest:cx}"
          cx=$((cx + 1))
        fi ;;
    esac
    (( cx > ${#ed_lines[cy]} )) && cx=${#ed_lines[cy]}
    (( pasting )) || draw_lines
  done

  printf '\033[?2004l' >/dev/tty
  (( drawn - 1 > cur_row )) && printf '\033[%dB' "$((drawn - 1 - cur_row))" >/dev/tty
  printf '\n\n' >/dev/tty
  stty "$old_tty" <&3
  exec 3<&-
  trap cleanup EXIT
  return "$result"
}

# The helpers below use the variables of edit_lines.
split_line() {
  local text="${ed_lines[cy]}"
  for (( i = ${#ed_lines[@]}; i > cy + 1; i-- )); do ed_lines[i]="${ed_lines[i-1]}"; done
  ed_lines[cy]="${text:0:cx}"
  cy=$((cy + 1)); ed_lines[cy]="${text:cx}"; cx=0
}

delete_line() {
  local last=$((${#ed_lines[@]} - 1))
  for (( i = cy; i < last; i++ )); do ed_lines[i]="${ed_lines[i+1]}"; done
  if (( last > 0 )); then unset "ed_lines[$last]"; else ed_lines[0]=""; fi
  (( cy >= ${#ed_lines[@]} )) && cy=$((${#ed_lines[@]} - 1))
  cx=${#ed_lines[cy]}
}

backspace() {
  local text="${ed_lines[cy]}" row=$cy
  if (( cx > 0 )); then
    ed_lines[cy]="${text:0:cx-1}${text:cx}"; cx=$((cx - 1))
  elif (( cy > 0 )); then
    delete_line
    cy=$((row - 1)); cx=${#ed_lines[cy]}
    ed_lines[cy]="${ed_lines[cy]}$text"
  fi
}

# Word-wrap every line, then draw the part that fits around the cursor.
draw_lines() {
  local out="" text part label start len want=0 col=0 total=0
  local rows_out=()
  for (( i = 0; i < ${#ed_lines[@]}; i++ )); do
    text="${ed_lines[i]}"; start=0
    printf -v label '%3d. ' "$((i + 1))"
    while true; do
      part="${text:start:width}"; len=${#part}
      if (( start + len < ${#text} )) && [[ "$part" == *" "* ]]; then
        part="${part% *} "; len=${#part}
      fi
      if (( i == cy && cx >= start )); then want=$total; col=$((cx - start + 5)); fi
      rows_out[total]="$DIM$label$RESET$part"; total=$((total + 1))
      label="     "; start=$((start + len))
      (( start < ${#text} )) || break
    done
  done
  (( want < top )) && top=$want
  (( want >= top + view )) && top=$((want - view + 1))
  (( top > 0 && total - top < view )) && top=$((total > view ? total - view : 0))
  drawn=$((total - top)); (( drawn > view )) && drawn=$view

  out=$'\r'
  (( cur_row > 0 )) && out="$out"$'\033['"${cur_row}A"
  out="$out"$'\033[J'
  for (( i = 0; i < drawn; i++ )); do
    (( i > 0 )) && out="$out"$'\n'
    out="$out${rows_out[top+i]}"
  done
  cur_row=$((want - top))
  (( drawn - 1 > cur_row )) && out="$out"$'\033['"$((drawn - 1 - cur_row))A"
  out="$out"$'\r\033['"${col}C"
  printf '%s' "$out" >/dev/tty
}

setup_global_instructions() {
  local file="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/CLAUDE.md"
  local m_start="<!-- global-instructions:start -->"
  local m_end="<!-- global-instructions:end -->"
  local find_start="$m_start" find_end="$m_end"
  local ed_lines=() drawn=0
  local line i start_line="" end_line="" had_block=0 selected=0 count=0

  step "Setting global Claude instructions..."

  # stdin is the script itself under `curl | bash`, so talk to the terminal.
  if ! ( : </dev/tty >/dev/tty ) 2>/dev/null; then
    info "No terminal to ask on; skipped. Run the installer in a terminal to set them."
    return 0
  fi

  if [[ -f "$file" ]]; then
    # Markers written by csw 3.1.0; saving replaces them.
    if ! grep -qxF -e "$m_start" -e "$m_end" "$file"; then
      find_start="<!-- csw:instructions:start -->"
      find_end="<!-- csw:instructions:end -->"
    fi
    start_line="$(grep -nxF -- "$find_start" "$file" | cut -d: -f1 || true)"
    end_line="$(grep -nxF -- "$find_end" "$file" | cut -d: -f1 || true)"
    if [[ -n "$start_line$end_line" ]]; then
      if [[ ! "$start_line" =~ ^[0-9]+$ || ! "$end_line" =~ ^[0-9]+$ ]] || (( start_line >= end_line )); then
        warn "The instruction markers in $file are damaged; left unchanged."
        return 0
      fi
      had_block=1
    fi
  fi

  # On a re-run, start from what was saved last time.
  if (( had_block )); then
    while IFS= read -r line; do
      if [[ "$line" == "- "* || "$line" == "##"* ]]; then ed_lines[${#ed_lines[@]}]="${line#- }"; fi
    done < <(sed -n "${start_line},${end_line}p" "$file")
  else
    ed_lines=("${INSTRUCTION_PRESETS[@]}")
  fi
  ed_lines[${#ed_lines[@]}]=""   # empty last line, ready to type on

  {
    printf '\n%sClaude will follow these in every project. Edit, add, or delete lines:%s\n' "$BOLD" "$RESET"
    printf 'Start a line with ### to make it a heading.\n'
    printf '%sEnter%s save   %sCtrl+N%s new line   %sCtrl+K%s delete line   %sCtrl+C%s skip\n\n' \
      "$BOLD" "$RESET" "$BOLD" "$RESET" "$BOLD" "$RESET" "$BOLD" "$RESET"
  } >/dev/tty
  if ! edit_lines; then
    info "Skipped; global instructions unchanged."
    return 0
  fi

  # Tidy up: trim spaces, drop empty lines.
  local kept=()
  for (( i = 0; i < ${#ed_lines[@]}; i++ )); do
    line="${ed_lines[i]}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    line="${line#- }"
    if [[ -n "$line" ]]; then
      kept[selected]="$line"; selected=$((selected + 1))
      [[ "$line" == "##"* ]] || count=$((count + 1))
    fi
  done
  (( count > 0 )) || selected=0   # only headings left
  if (( selected == 0 && ! had_block )); then
    info "The list is empty; global instructions unchanged."
    return 0
  fi

  local new="$tmp/CLAUDE.md"
  {
    if (( had_block )); then
      sed -n "1,${start_line}p" "$file" | sed '$d'
    elif [[ -s "$file" ]]; then
      cat "$file"
      [[ -n "$(tail -c 1 "$file")" ]] && echo
      echo
    fi
    if (( selected > 0 )); then
      printf '%s\n# Global instructions\n' "$m_start"
      [[ "${kept[0]}" == "##"* ]] || echo
      for line in "${kept[@]}"; do
        if [[ "$line" == "##"* ]]; then printf '\n%s\n' "$line"; else printf -- '- %s\n' "$line"; fi
      done
      printf '%s\n' "$m_end"
    fi
    if (( had_block )); then sed "1,${end_line}d" "$file"; fi
  } > "$new" || { warn "Could not prepare the new CLAUDE.md; left unchanged."; return 0; }

  if [[ -f "$file" ]]; then
    cp -f "$file" "$file.bak" || { warn "Could not back up $file; left unchanged."; return 0; }
  else
    mkdir -p "$(dirname "$file")" || { warn "Could not create the folder for $file."; return 0; }
  fi
  # Write through the existing file so a symlinked CLAUDE.md stays a symlink.
  if cat "$new" > "$file"; then
    if (( selected > 0 )); then
      success "Saved $count global instruction(s) to $file"
    else
      success "Removed the global instructions from $file"
    fi
  else
    warn "Could not write $file. Backup, if there was a file: $file.bak"
  fi
}
setup_global_instructions || warn "Could not set global instructions; csw itself is installed."

hr
success "Installed:"
kv "Binary"   "$BIN_DIR/csw"
kv "Library"  "$LIB_DIR/ccswitch.sh"
kv "Version"  "${installed_version}"
hr

echo
warn "If 'csw' is not found, add to PATH:"
printf "  %sexport PATH=\"\$HOME/.local/bin:\$PATH\"%s\n" "$BOLD" "$RESET"

echo
info "zsh:"
printf "  %secho 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.zshrc && source ~/.zshrc%s\n" "$BOLD" "$RESET"