#!/bin/sh
# Removes what install.sh added: the app, the MCP server, the divoom skill and the Claude Code status hooks.
set -e
osascript -e 'quit app "Divoom Control"' >/dev/null 2>&1 || true
rm -rf "$HOME/Applications/Divoom Control.app"
echo "Removed ~/Applications/Divoom Control.app."

if command -v claude >/dev/null 2>&1; then
  claude mcp remove -s user divoom >/dev/null 2>&1 || true
  echo "Removed the 'divoom' MCP server from Claude Code."
fi
rm -rf "$HOME/.claude/skills/divoom" "$HOME/.codex/skills/divoom"
echo "Removed the divoom skill from ~/.claude/skills and ~/.codex/skills."

SETTINGS="$HOME/.claude/settings.json"
if [ -f "$SETTINGS" ] && command -v jq >/dev/null 2>&1; then
  cp "$SETTINGS" "$SETTINGS.bak-divoom"
  tmp=$(mktemp)
  jq 'if .hooks then .hooks |= (with_entries(.value |= map(select(([.hooks[]?.command // ""] | any(contains("127.0.0.1:7357/claude"))) | not))) | with_entries(select(.value | length > 0))) else . end' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
  echo "Removed the status hooks from ~/.claude/settings.json (backup: settings.json.bak-divoom)."
fi

CODEX="$HOME/.codex/config.toml"
if [ -f "$CODEX" ] && grep -q '^\[mcp_servers.divoom\]' "$CODEX"; then
  cp "$CODEX" "$CODEX.bak-divoom"
  awk '/^\[mcp_servers.divoom\]/ {skip=1; next} /^\[/ {skip=0} !skip' "$CODEX.bak-divoom" > "$CODEX"
  echo "Removed the 'divoom' MCP server from ~/.codex/config.toml (backup: config.toml.bak-divoom)."
fi
echo "Saved shows stay in ~/Library/Application Support/Divoom Control. Delete that folder to remove them too."
