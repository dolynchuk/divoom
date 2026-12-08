#!/bin/sh
# Builds and installs Divoom Control, then connects it to Claude Code and Codex:
# MCP server, the divoom skill, and the Claude Code status hooks. Safe to run again.
set -e
cd "$(dirname "$0")"
command -v jq >/dev/null 2>&1 || { echo "install.sh needs jq to edit ~/.claude/settings.json. Install it with: brew install jq"; exit 1; }

./build.sh
BIN="$HOME/Applications/Divoom Control.app/Contents/MacOS/DivoomControl"

echo "== Claude Code"
if command -v claude >/dev/null 2>&1; then
  claude mcp remove -s user divoom >/dev/null 2>&1 || true
  claude mcp add -s user divoom -- "$BIN" --mcp >/dev/null
  echo "MCP server 'divoom' registered for your user."
else
  echo "claude CLI not found; skipped MCP registration."
fi
mkdir -p "$HOME/.claude/skills/divoom"
cp skills/divoom/SKILL.md "$HOME/.claude/skills/divoom/SKILL.md"
echo "Skill installed in ~/.claude/skills/divoom."

SETTINGS="$HOME/.claude/settings.json"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
cp "$SETTINGS" "$SETTINGS.bak-divoom"
added=0
# Adds one status hook unless that event already has it.
add_hook() {
  event=$1 matcher=$2 state=$3
  if jq -e --arg e "$event" --arg s "7357/claude?state=$state'" '[.hooks[$e][]?.hooks[]?.command // ""] | any(contains($s))' "$SETTINGS" >/dev/null; then
    return
  fi
  cmd="curl -s -m 1 'http://127.0.0.1:7357/claude?state=$state' >/dev/null 2>&1 || true"
  entry=$(jq -n --arg m "$matcher" --arg c "$cmd" '{hooks: [{type: "command", async: true, timeout: 3, command: $c}]} + (if $m == "" then {} else {matcher: $m} end)')
  tmp=$(mktemp)
  jq --arg e "$event" --argjson entry "$entry" '.hooks //= {} | .hooks[$e] += [$entry]' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
  added=$((added + 1))
}
add_hook UserPromptSubmit "" working
add_hook PreToolUse "" working
add_hook PermissionRequest "" waiting
add_hook Notification permission_prompt waiting
add_hook Stop "" done
add_hook SessionEnd "" idle
add_hook SubagentStart "" agent_start
add_hook SubagentStop "" agent_stop
if [ "$added" -gt 0 ]; then
  echo "Added $added status hooks to ~/.claude/settings.json (backup: settings.json.bak-divoom)."
else
  rm -f "$SETTINGS.bak-divoom"
  echo "Status hooks already in ~/.claude/settings.json."
fi

echo "== Codex"
CODEX="$HOME/.codex"
mkdir -p "$CODEX/skills/divoom"
cp skills/divoom/SKILL.md "$CODEX/skills/divoom/SKILL.md"
echo "Skill installed in ~/.codex/skills/divoom."
touch "$CODEX/config.toml"
if grep -q '^\[mcp_servers.divoom\]' "$CODEX/config.toml"; then
  echo "MCP server 'divoom' already in ~/.codex/config.toml."
else
  printf '\n[mcp_servers.divoom]\ncommand = "%s"\nargs = ["--mcp"]\n' "$BIN" >> "$CODEX/config.toml"
  echo "MCP server 'divoom' added to ~/.codex/config.toml."
fi

open -g "$HOME/Applications/Divoom Control.app"
echo "Done. Start a new Claude Code or Codex session to pick up the MCP server and skill."
