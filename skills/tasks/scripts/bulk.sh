#!/bin/bash
set -euo pipefail

write=0
if [ "${1:-}" = "-w" ]; then write=1; shift; fi
expr=${1:-}
shift || true
if [ -z "$expr" ] || [ $# -eq 0 ]; then
    echo "bulk: usage: bulk.sh [-w] '<sed -E expression>' <file>...   (dry run unless -w)" >&2
    exit 2
fi
total=0
files=0
for f in "$@"; do
    case "$f" in
        *.md|*.mdx|*.markdown) echo "bulk: $f is documentation, the docs agent writes it" >&2; exit 1 ;;
    esac
    [ -f "$f" ] || { echo "bulk: $f is not a file" >&2; exit 1; }
    lines="$(sed -E "$expr" "$f" | diff - "$f" | grep -c '^<' || true)"
    [ "$lines" -gt 0 ] || continue
    files=$((files + 1))
    total=$((total + lines))
    echo "$lines	$f"
    if [ "$write" = 1 ]; then
        cp -p "$f" "$f.bulk"
        sed -E "$expr" "$f" > "$f.bulk"
        mv "$f.bulk" "$f"
    fi
done
if [ "$write" = 1 ]; then echo "bulk: wrote $total lines in $files files"; else echo "bulk: dry run, $total lines in $files files; -w writes"; fi
