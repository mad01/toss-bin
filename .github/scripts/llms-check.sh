#!/usr/bin/env bash
# llms.txt is the docs index agents and LLM crawlers read. A doc with no
# line there is invisible to them, and a link to a moved file is dead:
# fail on either. AGENTS.md links are skipped: they point at the
# CLAUDE.md beside them.
# Run from the repo root: `make llms` does, locally and in CI.
set -euo pipefail

fail=0
for f in *.md docs/*.md recipes/*/CLAUDE.md; do
  [ -L "$f" ] && continue
  grep -qF "/main/${f})" llms.txt || { echo "::error file=llms.txt::${f} has no line in llms.txt"; fail=1; }
done
while IFS= read -r p; do
  [ -e "$p" ] || { echo "::error file=llms.txt::llms.txt links to ${p}, which does not exist"; fail=1; }
done < <(grep -o '/main/[^)]*' llms.txt | sed 's|^/main/||')
exit "$fail"
