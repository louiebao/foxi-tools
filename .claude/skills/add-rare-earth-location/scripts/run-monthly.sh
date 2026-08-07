#!/bin/bash
# Monthly rare-earth place-finder — invoked by the launchd agent
# com.foxi.rare-earth-monthly. Runs Claude Code headless to find, verify (local
# browser), and push new curious coordinates. Research, imagery verification,
# and the push all run locally on this Mac.
#
# The launchd plist (~/Library/LaunchAgents/com.foxi.rare-earth-monthly.plist) is
# machine-specific and not tracked; this script is portable (paths are derived).
set -u

# launchd hands us a minimal PATH; add the user + Homebrew bins we need
# (claude, git, node) without hardcoding a home directory. ~/.bun/bin is
# required: the browse binary cold-starts its daemon by spawning `bun`, which
# lives there and is otherwise off-PATH — without it the imagery check (the
# quality gate) fails on a fresh run. Verified by cold-start reproduction.
export PATH="$HOME/.local/bin:$HOME/.bun/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"          # .../add-rare-earth-location
REPO="$(cd "$SKILL_DIR" && git rev-parse --show-toplevel)"
LOG="$HOME/Library/Logs/rare-earth-monthly.log"
exec >>"$LOG" 2>&1

echo "===== $(date '+%Y-%m-%d %H:%M:%S') run start ====="

command -v claude >/dev/null || { echo "FATAL: claude CLI not on PATH"; exit 1; }

cd "$REPO" || { echo "FATAL: repo not found at $REPO"; exit 1; }
# Delivery is a direct push to main over the existing (passphraseless) SSH key —
# no gh, no new credentials. Bail early if non-interactive push auth is broken,
# since there'd be no terminal to enter a passphrase.
GIT_SSH_COMMAND='ssh -o BatchMode=yes' git ls-remote origin >/dev/null 2>&1 \
  || { echo "FATAL: non-interactive SSH to origin failed; cannot push"; exit 1; }
git checkout main >/dev/null 2>&1
git pull --ff-only origin main || echo "WARN: git pull failed; continuing on local main"

# The workflow prompt is the shared, version-controlled one (single source of
# truth): the text after the '---' in routine-prompt.md. It tells the agent to
# follow SKILL.md's autonomous mode and restates the non-negotiables.
PROMPT="$(sed -n '/^---$/,$p' "$SKILL_DIR/references/routine-prompt.md" | tail -n +2)"
[ -n "$PROMPT" ] || { echo "FATAL: empty prompt"; exit 1; }

# Model must be pinned. An unattended run otherwise inherits the CLI's default
# model, which can be one that requires usage credits (e.g. Fable 5) and fails
# headless before doing any work — the Aug 2026 run died this way. Overridable
# via ANTHROPIC_MODEL (e.g. from the plist) if the default ever changes.
MODEL="${ANTHROPIC_MODEL:-claude-opus-4-8}"

# Headless, unattended: no human to approve tool calls, so permissions are
# bypassed for this fixed, version-controlled workflow only. Auth comes from
# CLAUDE_CODE_OAUTH_TOKEN (a long-lived `claude setup-token`, set in the plist)
# so runs don't depend on an interactive keychain session that can expire — the
# Aug 6 2026 run failed with "OAuth session expired and could not be refreshed".
claude --dangerously-skip-permissions --model "$MODEL" -p "$PROMPT"
rc=$?

echo "===== $(date '+%Y-%m-%d %H:%M:%S') run end (claude exit $rc) ====="
exit "$rc"
