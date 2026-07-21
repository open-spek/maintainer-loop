#!/usr/bin/env bash
# ==============================================================================
# Install the maintainer-loop scaffold into an EXISTING repository.
#
# Unlike open-spek/loop's scaffold (which creates a new project from scratch),
# this one drops the maintenance machinery into a codebase that already has
# code, tests, and an issue tracker:
#
#   <target>/loop/                 prompts, state-file templates, runner scripts, docs
#   <target>/.claude/agents/       loop-reviewer + loop-judge subagents
#
# Live working state is seeded into the gitignored <target>/.loop/ by
# new-milestone.sh (from loop/*.template) - never committed, so a feature PR
# cannot carry loop bookkeeping.
#
# Substitutes machine-known placeholders ({{PROJECT_NAME}}, {{SENTINEL_PREFIX}}).
# Human-fill placeholders ({{TEST_CONVENTIONS_HINT: ...}}, {{PROJECT_PHILOSOPHY:
# ...}}, {{FORMAT_CMD}}, ...) are left in place on purpose — they are unknown at
# scaffold time and belong to the setup checklist printed at the end.
#
# Usage:
#   ./loop/scripts/scaffold.sh /path/to/existing-repo "Project Name"
# ==============================================================================

set -euo pipefail

TEMPLATE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TARGET="${1:-}"
PROJECT_NAME="${2:-}"

if [ -z "$TARGET" ] || [ -z "$PROJECT_NAME" ]; then
  echo "Usage: $0 /path/to/existing-repo \"Project Name\"" >&2
  exit 1
fi

if [ ! -d "$TARGET/.git" ]; then
  echo "ERROR: $TARGET is not a git repository - the loop scaffolds into an EXISTING repo" >&2
  exit 1
fi

if [ -e "$TARGET/loop" ]; then
  echo "ERROR: $TARGET/loop already exists - refusing to overwrite" >&2
  exit 1
fi

SLUG="$(printf '%s' "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs '[:alnum:]' '-' | sed 's/^-//; s/-$//')"
SENTINEL_PREFIX="$(printf '%s' "$SLUG" | tr '[:lower:]' '[:upper:]')"

# copy_template <src> <dest> — copies and substitutes machine-known placeholders.
copy_template() {
  local src="$1" dest="$2"
  mkdir -p "$(dirname "$dest")"
  sed -e "s/{{PROJECT_NAME}}/$PROJECT_NAME/g" \
    -e "s/{{SENTINEL_PREFIX}}/$SENTINEL_PREFIX/g" \
    "$src" > "$dest"
}

# Prompts: live instruction files the agent reads directly (project-filled, tracked).
for f in PROMPT.md PROMPT-TRIAGE.md PROMPT-PLANNING.md; do
  copy_template "$TEMPLATE_ROOT/loop/$f.template" "$TARGET/loop/$f"
done

# State-file templates: the single source of truth for a milestone's live working
# files. Kept as *.template (project placeholders filled) and NOT copied to live
# loop/*.md - new-milestone.sh seeds them into the gitignored .loop/ instead, so
# loop bookkeeping never lands in a tracked feature PR.
for f in TRIAGE PROGRESS HANDOFF ACCEPTANCE IMPLEMENTATION_PLAN; do
  copy_template "$TEMPLATE_ROOT/loop/$f.md.template" "$TARGET/loop/$f.md.template"
done

# Docs travel as-is (descriptive; reference-deployment precedents noted inside).
cp "$TEMPLATE_ROOT/loop/LOOP-ENGINEERING.md" "$TARGET/loop/LOOP-ENGINEERING.md"
cp "$TEMPLATE_ROOT/loop/SCENARIOS.md" "$TARGET/loop/SCENARIOS.md"

# Runner scripts as-is; gate + smoke as .example (human implements them).
mkdir -p "$TARGET/loop/scripts"
for s in loop.sh pipeline.sh new-milestone.sh setup-labels.sh; do
  cp "$TEMPLATE_ROOT/loop/scripts/$s" "$TARGET/loop/scripts/$s"
done
cp "$TEMPLATE_ROOT/loop/scripts/gate.sh.example" "$TARGET/loop/scripts/gate.sh.example"
cp "$TEMPLATE_ROOT/loop/scripts/functional-smoke.sh.example" \
  "$TARGET/loop/scripts/functional-smoke.sh.example"
chmod +x "$TARGET"/loop/scripts/*.sh

copy_template "$TEMPLATE_ROOT/loop/config/loop.env.example" "$TARGET/loop/config/loop.env.example"

# Reviewer/judge subagents (Claude Code layout; adapt for other agents).
copy_template "$TEMPLATE_ROOT/.claude/agents/loop-reviewer.md.template" \
  "$TARGET/.claude/agents/loop-reviewer.md"
copy_template "$TEMPLATE_ROOT/.claude/agents/loop-judge.md.template" \
  "$TARGET/.claude/agents/loop-judge.md"

# Runtime artifacts are never committed.
if [ -f "$TARGET/.gitignore" ] && ! grep -q "^\.loop/$" "$TARGET/.gitignore"; then
  printf '\n# Maintainer loop runtime artifacts (not source)\n.loop/\n' >> "$TARGET/.gitignore"
elif [ ! -f "$TARGET/.gitignore" ]; then
  printf '# Maintainer loop runtime artifacts (not source)\n.loop/\n' > "$TARGET/.gitignore"
fi

cat << EOF
Maintainer-loop scaffold installed into $TARGET (project: "$PROJECT_NAME").

Setup checklist (human, before the first run):
  1. loop/scripts/gate.sh.example -> gate.sh: mirror YOUR repo's mandatory
     pre-commit verification exactly (fill {{FORMAT_CMD}} etc.).
  2. loop/scripts/functional-smoke.sh.example -> functional-smoke.sh: script
     YOUR product's golden path (see the contract in the file header).
  3. Fill the human placeholders in loop/PROMPT.md ({{TEST_CONVENTIONS_HINT}},
     {{PROJECT_PHILOSOPHY}}) and .claude/agents/loop-reviewer.md
     ({{PROJECT_CONVENTION_CHECKS}}).
  4. Run ./loop/scripts/setup-labels.sh (creates the loop:* label taxonomy).
  5. Review loop/config/loop.env.example (agent command, tool blocks, limits);
     new-milestone.sh seeds the live .loop/config/loop.env from it.
  6. Read loop/LOOP-ENGINEERING.md end to end - especially the containment
     section: unattended agents need a sandbox, a dedicated branch, and a
     clean tree.

Commit the scaffold, then run the first milestone:
  git add -A loop .claude .gitignore && git commit -m "chore(loop): install maintainer loop"
  git checkout -b loop/<milestone>
  ./loop/scripts/new-milestone.sh <milestone>   # seeds .loop/ (gitignored) from loop/*.template
  ./loop/scripts/pipeline.sh
EOF
