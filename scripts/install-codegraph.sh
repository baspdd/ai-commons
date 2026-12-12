#!/usr/bin/env sh
# Install the codegraph CLI and register its MCP server for Claude Code (user level).
#
# Machine setup, not project setup: run once per machine and every project and every
# Claude Code session on it gets the codegraph MCP server declared in manifests/mcp.json.
# Safe to run again.
#
#   1. Installs @colbymchenry/codegraph (pinned) with npm -g. Node.js must be installed.
#   2. Registers `codegraph serve --mcp` as a user-scope MCP server in Claude Code.
#   3. Adds .codegraph/ to the user's global git ignore file.
#
# Each project still needs its own index: run `codegraph init` in the project root.
# The tool names in manifests/mcp.json match the pinned version; check them before raising
# --version. Remove with: claude mcp remove codegraph -s user;
# npm uninstall -g @colbymchenry/codegraph
#
# Usage: sh scripts/install-codegraph.sh [--version X.Y.Z]
set -eu

VERSION=0.9.8
PACKAGE=@colbymchenry/codegraph
while [ $# -gt 0 ]; do
    case "$1" in
        --version) VERSION=$2; shift 2 ;;
        -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done

step() { printf '==> %s\n' "$*"; }
cg_version() { codegraph --version 2>/dev/null | grep -E '^[0-9]+\.[0-9]+' | head -n 1; }

# 1. codegraph CLI
command -v npm >/dev/null 2>&1 || { echo "npm is not on PATH; install Node.js (LTS) first: https://nodejs.org/" >&2; exit 1; }
CURRENT=""
command -v codegraph >/dev/null 2>&1 && CURRENT=$(cg_version || true)
if [ "$CURRENT" = "$VERSION" ]; then
    step "codegraph $VERSION is already installed"
else
    step "Installing $PACKAGE@$VERSION (found: ${CURRENT:-none})"
    npm install -g "$PACKAGE@$VERSION"
    export PATH="$(npm prefix -g)/bin:$PATH"
fi

# 2. Register the MCP server with Claude Code (user scope), as declared in manifests/mcp.json
if command -v claude >/dev/null 2>&1; then
    if claude mcp get codegraph >/dev/null 2>&1; then
        step "Claude Code already has the codegraph MCP server"
    else
        step "Registering codegraph MCP server with Claude Code (user scope)"
        claude mcp add --scope user codegraph -- codegraph serve --mcp
    fi
else
    echo "warning: the claude CLI is not on PATH; register the server by hand once it is:" >&2
    echo "    claude mcp add --scope user codegraph -- codegraph serve --mcp" >&2
fi

# 3. Keep .codegraph/ out of every repository
IGNORE_FILE=$(git config --global core.excludesFile 2>/dev/null || true)
case "$IGNORE_FILE" in
    "") IGNORE_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/git/ignore" ;;
    "~"*) IGNORE_FILE="$HOME${IGNORE_FILE#\~}" ;;
esac
mkdir -p "$(dirname "$IGNORE_FILE")"
touch "$IGNORE_FILE"
if grep -qx '.codegraph/' "$IGNORE_FILE"; then
    step ".codegraph/ is already in $IGNORE_FILE"
else
    [ -s "$IGNORE_FILE" ] && [ "$(tail -c 1 "$IGNORE_FILE")" != "" ] && echo >> "$IGNORE_FILE"
    printf '# codegraph index (ai-commons install-codegraph)\n.codegraph/\n' >> "$IGNORE_FILE"
    step "Added .codegraph/ to $IGNORE_FILE"
fi

step "Done: codegraph $(cg_version)"
echo "Restart Claude Code, then run 'codegraph init' in each project root to build its index."
