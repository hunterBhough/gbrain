# Makefile for gbrain (anvil patch management)
#
# This fork sits on top of garrytan/gbrain via the standard anvil pattern:
#   upstream  → https://github.com/garrytan/gbrain (master)
#   origin    → git@github.com:hunterBhough/gbrain.git (anvil)
#
# Local edits live as numbered patches under patches/, generated from the
# divergence anvil..upstream/master. On upgrade, scripts/upgrade-anvil.sh
# rebases anvil onto a fresh upstream/master and refreshes patches/.

.PHONY: patches upgrade sync-viki-gbrain-skills help

# Export current local commits (anvil vs upstream/master) to patches/.
# Run this after adding or amending a local patch commit.
#   make patches
patches:
	@echo "Exporting patches from anvil -> upstream/master divergence..."
	@mkdir -p patches
	@rm -f patches/*.patch
	@git format-patch upstream/master..HEAD --output-directory patches/ -- . ':!patches/'
	@echo "Patches written to patches/:"
	@ls patches/*.patch 2>/dev/null | sed 's|patches/||'

# Upgrade to latest upstream and replay local patches via rebase.
# Fetches upstream/master, rebases anvil onto it, regenerates patches/.
# Handles conflicts with clear instructions; bail-out is safe.
#   make upgrade
upgrade:
	@bash scripts/upgrade-anvil.sh

# Diagnostic: compare the upstream openclaw.plugin.json .skills array (read
# from origin/master before stripping) against Viki's vendor:gbrain refs in
# ~/.mill/personas/viki/.mill.yaml. Surfaces upstream skill adds/removes.
# Not part of the upgrade flow; safe to run anytime.
#   make sync-viki-gbrain-skills
sync-viki-gbrain-skills:
	@bash scripts/sync-viki-gbrain-skills.sh

# Show help
help:
	@echo "gbrain anvil patch management:"
	@echo "  make patches                  - Export local commits to patches/"
	@echo "  make upgrade                  - Fetch upstream/master, rebase anvil, refresh patches/"
	@echo "  make sync-viki-gbrain-skills  - Diff upstream skills vs Viki's .mill.yaml"
	@echo "  make help                     - Show this help message"
