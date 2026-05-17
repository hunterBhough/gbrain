#!/usr/bin/env bash
# sync-viki-gbrain-skills.sh — detect upstream gbrain skill drift vs Viki.
#
# We strip the `.skills` array from openclaw.plugin.json on the anvil branch
# (see patches/0001-*) so the gbrain OpenClaw plugin stops auto-injecting all
# ~34 gbrain skills into every agent's prompt. That means the working-tree
# manifest has no .skills array to read from — instead, this script reads the
# array directly from `upstream/master` via `git show` and diffs it against
# Viki's vendor:gbrain refs in `~/.mill/personas/viki/.mill.yaml`.
#
# Purpose: catch new gbrain skills the upstream author ships that Viki
# doesn't have yet (and stale skills upstream dropped that Viki still
# references). Reports only — never modifies the working tree or Viki's
# .mill.yaml. Apply edits to Viki's .mill.yaml manually.
#
# Usage:
#   make sync-viki-gbrain-skills          # default — fetches upstream first
#   GBRAIN_NO_FETCH=1 make sync-viki-...  # skip fetch (use cached upstream)

set -euo pipefail

# Skills we never want surfaced to Viki even if upstream advertises them.
# Edit this list when a new gbrain skill ships that Viki shouldn't have.
IGNORE=(setup migrate publish skill-creator)

UPSTREAM_REF="upstream/master"
MANIFEST_PATH="openclaw.plugin.json"
VIKI_MILL="${HOME}/.mill/personas/viki/.mill.yaml"

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

if [[ ! -f "$VIKI_MILL" ]]; then
  echo "fatal: $VIKI_MILL not found" >&2
  exit 1
fi

if ! git rev-parse --verify "$UPSTREAM_REF" >/dev/null 2>&1; then
  echo "fatal: $UPSTREAM_REF not found — wire the upstream remote first:" >&2
  echo "  git remote add upstream https://github.com/garrytan/gbrain" >&2
  exit 1
fi

# 1. Refresh upstream so we're comparing against the latest available
#    (unless GBRAIN_NO_FETCH=1).
if [[ "${GBRAIN_NO_FETCH:-0}" != "1" ]]; then
  echo "▸ Fetching $UPSTREAM_REF..."
  git fetch upstream --quiet
fi

# 2. Read .skills array from upstream/master:openclaw.plugin.json
UPSTREAM_MANIFEST_JSON="$(git show "${UPSTREAM_REF}:${MANIFEST_PATH}" 2>/dev/null || true)"
if [[ -z "$UPSTREAM_MANIFEST_JSON" ]]; then
  echo "fatal: could not read ${UPSTREAM_REF}:${MANIFEST_PATH}" >&2
  exit 1
fi

if ! jq -e 'has("skills")' <<<"$UPSTREAM_MANIFEST_JSON" >/dev/null; then
  echo "✓ Upstream openclaw.plugin.json has no .skills array — nothing to sync."
  echo "  (Either upstream adopted the same strip, or the schema changed.)"
  exit 0
fi

mapfile -t UPSTREAM_SKILLS < <(
  jq -r '.skills[]' <<<"$UPSTREAM_MANIFEST_JSON" | sed 's|^skills/||' | sort -u
)

# 3. Apply ignore list
declare -A IGNORE_MAP=()
for s in "${IGNORE[@]}"; do IGNORE_MAP["$s"]=1; done

FILTERED_UPSTREAM=()
for s in "${UPSTREAM_SKILLS[@]}"; do
  if [[ -z "${IGNORE_MAP[$s]:-}" ]]; then
    FILTERED_UPSTREAM+=("$s")
  fi
done

# 4. Read Viki's current gbrain refs
mapfile -t VIKI_GBRAIN < <(
  yq -r '.skills[]? | select(test("^vendor:gbrain/skills/"))' "$VIKI_MILL" 2>/dev/null \
    | sed 's|^vendor:gbrain/skills/||' \
    | grep -v '^$' \
    | sort -u
)

# 5. Compute diffs
MISSING=()
for s in "${FILTERED_UPSTREAM[@]}"; do
  hit=0
  for v in "${VIKI_GBRAIN[@]:-}"; do
    [[ "$s" == "$v" ]] && { hit=1; break; }
  done
  [[ "$hit" -eq 0 ]] && MISSING+=("$s")
done

STALE=()
for v in "${VIKI_GBRAIN[@]:-}"; do
  hit=0
  for s in "${FILTERED_UPSTREAM[@]}"; do
    [[ "$v" == "$s" ]] && { hit=1; break; }
  done
  [[ "$hit" -eq 0 ]] && STALE+=("$v")
done

# 6. Report
UPSTREAM_SHA="$(git rev-parse --short "$UPSTREAM_REF")"

echo
echo "=== gbrain ↔ viki .mill.yaml sync ==="
echo "  upstream:                                  ${UPSTREAM_REF} @ ${UPSTREAM_SHA}"
echo "  upstream skills (after ignore=${IGNORE[*]}): ${#FILTERED_UPSTREAM[@]}"
echo "  viki vendor:gbrain refs:                   ${#VIKI_GBRAIN[@]}"
echo

if [[ "${#MISSING[@]}" -gt 0 ]]; then
  echo "++ Upstream has these skills that Viki doesn't (consider adding):"
  for s in "${MISSING[@]}"; do
    echo "  - vendor:gbrain/skills/$s"
  done
  echo
fi

if [[ "${#STALE[@]}" -gt 0 ]]; then
  echo "-- Viki references these skills but upstream no longer ships them:"
  for v in "${STALE[@]}"; do
    echo "  - vendor:gbrain/skills/$v"
  done
  echo
fi

if [[ "${#MISSING[@]}" -eq 0 && "${#STALE[@]}" -eq 0 ]]; then
  echo "✓ Viki is in sync with upstream gbrain skills."
fi

# Exit non-zero if there's drift so CI / scheduled runs can alert.
if [[ "${#MISSING[@]}" -gt 0 || "${#STALE[@]}" -gt 0 ]]; then
  exit 2
fi
