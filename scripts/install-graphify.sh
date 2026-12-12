#!/usr/bin/env sh
# Install the graphify CLI and register its /graphify skill for Claude Code (user level).
#
# Machine setup, not project setup: run once per machine and every project and every
# Claude Code session on it can use /graphify. Safe to run again.
#
#   1. Installs uv with the official installer when it is missing.
#   2. Installs graphifyy (pinned) as a uv tool on its own Python.
#   3. Backs up ~/.claude/settings.json and ~/.claude/CLAUDE.md, then runs
#      `graphify install` (skill in ~/.claude/skills/graphify, registration in CLAUDE.md).
#   4. Adds graphify-out/ to the user's global git ignore file.
#
# Graphify parses code locally (tree-sitter); no account is needed and code does not leave
# the machine. Remove with: graphify uninstall; uv tool uninstall graphifyy
#
# Usage: sh scripts/install-graphify.sh [--version X.Y.Z] [--python 3.13]
set -eu

VERSION=0.9.129
PYTHON=3.13
while [ $# -gt 0 ]; do
    case "$1" in
        --version) VERSION=$2; shift 2 ;;
        --python) PYTHON=$2; shift 2 ;;
        -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done

step() { printf '==> %s\n' "$*"; }

# Trust the OS certificate store: behind a TLS-inspecting corporate proxy uv's bundled
# Mozilla roots fail with "invalid peer certificate: UnknownIssuer".
export UV_SYSTEM_CERTS="${UV_SYSTEM_CERTS:-true}"

# 1. uv
export PATH="$HOME/.local/bin:$PATH"
if ! command -v uv >/dev/null 2>&1; then
    step "Installing uv (astral.sh installer)"
    curl -LsSf https://astral.sh/uv/install.sh | sh
    export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
    command -v uv >/dev/null 2>&1 || { echo "uv is not on PATH yet; open a new shell and run again" >&2; exit 1; }
fi
step "uv: $(uv --version)"

# 2. graphify CLI
if uv tool list 2>/dev/null | grep -qx "graphifyy v$VERSION"; then
    step "graphifyy v$VERSION is already installed"
else
    step "Installing graphifyy==$VERSION on Python $PYTHON"
    uv tool install --force --python "$PYTHON" "graphifyy==$VERSION"
fi
uv tool update-shell
export PATH="$(uv tool dir --bin):$PATH"
command -v graphify >/dev/null 2>&1 || { echo "graphify is not on PATH; open a new shell and run again" >&2; exit 1; }

# 3. Register the skill with Claude Code (user level)
# `graphify install` writes the skill under ~/.claude/skills/graphify and appends a short
# "# graphify" registration block to ~/.claude/CLAUDE.md; back up the files it may touch.
STAMP=$(date +%Y%m%d-%H%M%S)
for f in "$HOME/.claude/settings.json" "$HOME/.claude/CLAUDE.md"; do
    if [ -f "$f" ]; then
        cp "$f" "$f.bak-$STAMP"
        step "Backed up $f to $f.bak-$STAMP"
    fi
done
step "Registering graphify with Claude Code (graphify install)"
graphify install

# 4. Keep graphify-out/ out of every repository
IGNORE_FILE=$(git config --global core.excludesFile 2>/dev/null || true)
case "$IGNORE_FILE" in
    "") IGNORE_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/git/ignore" ;;
    "~"*) IGNORE_FILE="$HOME${IGNORE_FILE#\~}" ;;
esac
mkdir -p "$(dirname "$IGNORE_FILE")"
touch "$IGNORE_FILE"
if grep -qx 'graphify-out/' "$IGNORE_FILE"; then
    step "graphify-out/ is already in $IGNORE_FILE"
else
    [ -s "$IGNORE_FILE" ] && [ "$(tail -c 1 "$IGNORE_FILE")" != "" ] && echo >> "$IGNORE_FILE"
    printf '# graphify output (ai-commons install-graphify)\ngraphify-out/\n' >> "$IGNORE_FILE"
    step "Added graphify-out/ to $IGNORE_FILE"
fi

step "Done: $(graphify --version)"
echo "Reload Claude Code, then run /graphify . in a project to build its graph."
