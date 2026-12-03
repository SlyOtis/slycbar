#!/bin/bash
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
main="$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"
if [ -z "$main" ]; then
    echo "agents: not inside a git repository" >&2
    exit 2
fi
template=${1:-}
name=${2:-}
if [ -z "$template" ] || [ ! -f "$here/templates/$template.md" ] || [ "$template" = rules ]; then
    echo "agents: usage: agents.sh <task|docs|specialist> <agent name>; templates: $(ls "$here/templates" | sed 's/\.md$//' | grep -vx rules | tr '\n' ' ')" >&2
    exit 2
fi
[ -n "$name" ] || name=$template
target="$main/.claude/agents/$name.md"
if [ -e "$target" ]; then
    echo "agents: $target exists, edit it in place" >&2
    exit 1
fi
mkdir -p "$main/.claude/agents"
awk -v rules="$here/templates/rules.md" -v name="$name" '
    /^\{\{rules\}\}$/ { while ((getline line < rules) > 0) print line; next }
    { gsub(/\{\{name\}\}/, name); print }
' "$here/templates/$template.md" > "$target"
echo "agents: wrote $target"
echo "agents: fill each placeholder:"
grep -no '{{[a-z_]*}}' "$target" | sed 's/^/  /'
