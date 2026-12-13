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