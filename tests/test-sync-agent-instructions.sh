#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$repo_root/scripts/sync-agent-instructions.sh"

tmpdir="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-agent-sync.XXXXXX")"
trap 'rm -rf "$tmpdir"' EXIT

home="$tmpdir/home"
mkdir -p "$home/.codex" "$home/.claude"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

assert_contains() {
  local file="$1"
  local needle="$2"
  if ! grep -Fq "$needle" "$file"; then
    printf -- '--- %s ---\n' "$file" >&2
    sed -n '1,220p' "$file" >&2
    fail "expected $file to contain: $needle"
  fi
}

assert_not_contains() {
  local file="$1"
  local needle="$2"
  if grep -Fq "$needle" "$file"; then
    printf -- '--- %s ---\n' "$file" >&2
    sed -n '1,220p' "$file" >&2
    fail "expected $file not to contain: $needle"
  fi
}

cat > "$home/.codex/AGENTS.md" <<'EOF_Codex'
<!-- PERSONAL OPERATING CONTRACT — PREPEND AND PRESERVE -->
old codex personal block
<!-- END PERSONAL OPERATING CONTRACT -->

<!-- AUTONOMY DIRECTIVE — DO NOT REMOVE -->
old autonomy block
<!-- END AUTONOMY DIRECTIVE -->
<!-- CODEX GLOBAL DELEGATION POLICY -->
old delegation block
<!-- END CODEX GLOBAL DELEGATION POLICY -->
<!-- omx:generated:agents-md -->

# Generated Codex Body

KEEP OMX GENERATED CONTENT
EOF_Codex

cat > "$home/.claude/CLAUDE.md" <<'EOF_Claude'
<!-- PERSONAL OPERATING CONTRACT — PREPEND AND PRESERVE -->
old claude personal block
<!-- END PERSONAL OPERATING CONTRACT -->

<!-- OMC:START -->
# Generated Claude Body

KEEP OMC GENERATED CONTENT
<!-- OMC:END -->

<!-- User customizations -->
old claude user customizations
EOF_Claude

cat > "$home/.claude/settings.json" <<'EOF_Settings'
{
  "env": {
    "SECRET_TOKEN": "SETTINGS SECRET SENTINEL"
  },
  "outputStyle": "Default",
  "hooks": {
    "SessionStart": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "echo keep-me"
          }
        ]
      }
    ]
  }
}
EOF_Settings
chmod 600 "$home/.claude/settings.json"

if HOME="$home" "$script" --check >/tmp/dotfiles-agent-check.out 2>&1; then
  fail '--check should fail before syncing stale files'
fi

before_codex="$(cksum "$home/.codex/AGENTS.md")"
HOME="$home" "$script" --dry-run >/tmp/dotfiles-agent-dry-run.out
after_codex="$(cksum "$home/.codex/AGENTS.md")"
[[ "$before_codex" == "$after_codex" ]] || fail '--dry-run mutated the Codex file'
assert_contains /tmp/dotfiles-agent-dry-run.out '.codex/AGENTS.md'
assert_contains /tmp/dotfiles-agent-dry-run.out 'would update'
assert_not_contains /tmp/dotfiles-agent-dry-run.out 'SETTINGS SECRET SENTINEL'

HOME="$home" "$script" --to-home
HOME="$home" "$script" --check
HOME="$home" "$script" --to-home | grep -q 'already in sync' || fail 'second --to-home is not idempotent'

settings="$home/.claude/settings.json"
python3 - "$settings" <<'PY' || fail 'settings.json merge is wrong'
import json, sys
s = json.load(open(sys.argv[1]))
assert s["outputStyle"] == "Straight Talk", s["outputStyle"]
assert s["env"]["SECRET_TOKEN"] == "SETTINGS SECRET SENTINEL"
assert s["hooks"]["SessionStart"][0]["hooks"][0]["command"] == "echo keep-me"
assert len(s["hooks"]["UserPromptSubmit"]) == 1
PY
[[ "$(python3 -c 'import os,stat,sys; print(oct(stat.S_IMODE(os.stat(sys.argv[1]).st_mode)))' "$settings")" == 0o600 ]] || fail 'settings.json lost its 0600 mode'

hook_command="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["hooks"]["UserPromptSubmit"][0]["hooks"][0]["command"])' "$settings")"
HOME="$home" sh -c "$hook_command" | grep -q "The user's reply rules" || fail 'reminder hook command does not print the reminder'
cmp -s "$home/.claude/output-styles/straight-talk.md" "$repo_root/claude/output-styles/straight-talk.md" || fail 'output style was not synced'

cp "$settings" "$tmpdir/settings.good"
printf '{ broken' > "$settings"
if HOME="$home" "$script" --to-home >/dev/null 2>&1; then
  fail '--to-home should refuse invalid settings.json'
fi
[[ "$(cat "$settings")" == '{ broken' ]] || fail 'invalid settings.json was overwritten'
cp "$tmpdir/settings.good" "$settings"

assert_contains "$home/.codex/AGENTS.md" '# Codex working agreement'
assert_contains "$home/.codex/AGENTS.md" 'Act autonomously on requested, reversible work.'
assert_contains "$home/.codex/AGENTS.md" 'The primary agent owns'
assert_contains "$home/.codex/AGENTS.md" 'final synthesis'
assert_contains "$home/.codex/AGENTS.md" 'Prefer Context7 for'
assert_not_contains "$home/.codex/AGENTS.md" 'KEEP OMX GENERATED CONTENT'
assert_not_contains "$home/.codex/AGENTS.md" '## Communication Altitude'
assert_not_contains "$home/.codex/AGENTS.md" '## ADHD-Friendly Communication Default'
assert_not_contains "$home/.codex/AGENTS.md" 'old codex personal block'
assert_not_contains "$home/.codex/AGENTS.md" 'old autonomy block'
assert_not_contains "$home/.codex/AGENTS.md" 'old delegation block'
if find "$home/.codex" -name '*.bak.*' -print -quit | grep -q .; then
  fail 'sync created a backup file'
fi

cmp -s "$home/.claude/CLAUDE.md" "$repo_root/custom/claude-global-instructions.md" || fail 'Claude file differs from its standalone source'
assert_not_contains "$home/.claude/CLAUDE.md" 'KEEP OMC GENERATED CONTENT'
assert_not_contains "$home/.claude/CLAUDE.md" 'old claude personal block'
assert_not_contains "$home/.claude/CLAUDE.md" 'old claude user customizations'

for workflow in "$repo_root"/claude/workflows/*.js; do
  cmp -s "$home/.claude/workflows/$(basename "$workflow")" "$workflow" || fail "workflow $(basename "$workflow") was not synced"
done
printf '\nstale\n' >> "$home/.claude/workflows/lean-review.js"
if HOME="$home" "$script" --check >/dev/null 2>&1; then
  fail '--check should fail when a synced workflow drifts'
fi
HOME="$home" "$script" --to-home >/dev/null
HOME="$home" "$script" --check >/dev/null

printf 'sync-agent-instructions tests passed\n'

codex_only_home="$tmpdir/codex-only-home"
mkdir -p "$codex_only_home/.codex" "$codex_only_home/.claude"
cp "$home/.codex/AGENTS.md" "$codex_only_home/.codex/AGENTS.md"
cp "$home/.claude/CLAUDE.md" "$codex_only_home/.claude/CLAUDE.md"
printf '\nCLAUDE ONLY SENTINEL\n' >> "$codex_only_home/.claude/CLAUDE.md"
HOME="$codex_only_home" "$script"
assert_contains "$codex_only_home/.claude/CLAUDE.md" 'CLAUDE ONLY SENTINEL'
HOME="$codex_only_home" "$script" --to-codex
assert_contains "$codex_only_home/.codex/AGENTS.md" '# Codex working agreement'
assert_contains "$codex_only_home/.claude/CLAUDE.md" 'CLAUDE ONLY SENTINEL'

first_codex_checksum="$(cksum "$codex_only_home/.codex/AGENTS.md")"
HOME="$codex_only_home" "$script" --to-codex
second_codex_checksum="$(cksum "$codex_only_home/.codex/AGENTS.md")"
[[ "$first_codex_checksum" == "$second_codex_checksum" ]] || fail '--to-codex is not idempotent'

printf 'codex-only sync test passed\n'
