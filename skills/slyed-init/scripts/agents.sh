#!/bin/bash
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
main="$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"
if [ -z "$main" ]; then
    echo "agents: not inside a git repository" >&2
    exit 2
fi

ECC_COMMIT="841ad29277cb5f35cf7051cb72e1cbb9c9246659"
WSHOBSON_COMMIT="ec7a90c03fcb6a453bf79e14de611b23d04c1c53"
CLEAN="~/.slycbar/plugin/slyed/skills/clean-code"
LANGS="go rust typescript svelte swift sql bash"
UPSTREAM_JSON="upstream.json"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/slyed-agents.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

die() { echo "agents: $1" >&2; exit 2; }

usage() {
    echo "agents: usage: agents.sh <task|docs|specialist> <agent name> [language] | align <agent name> [language] | skills [skill ...] | spokes" >&2
    echo "agents: templates: $(ls "$here/templates" | sed 's/\.md$//' | grep -vx rules | tr '\n' ' '); languages: $LANGS" >&2
    exit 2
}

is_lang() { case " $LANGS " in *" $1 "*) return 0 ;; esac; return 1; }

lang_title() {
    case "$1" in
        go) echo Go ;; rust) echo Rust ;; typescript) echo "TypeScript and Vue" ;; svelte) echo Svelte ;;
        swift) echo Swift ;; sql) echo SQL ;; bash) echo bash ;;
    esac
}

lang_files() {
    case "$1" in
        go) git -C "$main" ls-files '*.go' ;;
        rust) git -C "$main" ls-files '*.rs' ;;
        typescript) git -C "$main" ls-files '*.ts' '*.mts' '*.vue' ;;
        svelte) git -C "$main" ls-files '*.svelte' '*.svelte.ts' ;;
        swift) git -C "$main" ls-files '*.swift' ;;
        sql) git -C "$main" ls-files '*.sql' ;;
        bash) git -C "$main" ls-files '*.sh' | grep -v '^\.claude/' || true ;;
    esac
}

# A svelte repo without vue owns its typescript through the svelte agent, as the stack rules have it.
spoke_files() {
    local lang="$1"
    if [ "$lang" = svelte ] && [ -z "$(git -C "$main" ls-files '*.vue' | head -1)" ]; then
        { lang_files svelte; git -C "$main" ls-files '*.ts'; } | sort -u
    elif [ "$lang" = typescript ] && [ -n "$(lang_files svelte | head -1)" ] && [ -z "$(git -C "$main" ls-files '*.vue' | head -1)" ]; then
        :
    else
        lang_files "$lang"
    fi
}

stack_files() {
    case "$1" in
        vue) git -C "$main" ls-files '*.vue' ;;
        vite) git -C "$main" ls-files '*vite.config.*' ;;
        swiftui) git -C "$main" grep -l 'import SwiftUI' -- '*.swift' || true ;;
        docker) git -C "$main" ls-files '*Dockerfile' '*Dockerfile.*' '*compose.yml' '*compose.yaml' ;;
        terraform) git -C "$main" ls-files '*.tf' ;;
    esac
}

stack_skill() {
    case "$1" in
        vue) echo vue-patterns ;; vite) echo vite-patterns ;; swiftui) echo swiftui-patterns ;;
        docker) echo docker-patterns ;; terraform) echo terraform-patterns ;;
    esac
}

lang_skills() {
    local stacks="" st
    case "$1" in
        go) printf '%s\n' golang-patterns golang-testing ;;
        rust) printf '%s\n' rust-patterns rust-testing ;;
        typescript) echo typescript-patterns; stacks="vue vite" ;;
        svelte) echo typescript-patterns; stacks="vite" ;;
        swift) echo swift-concurrency-6-2; stacks="swiftui" ;;
        sql) echo postgres-patterns ;;
        bash) echo bash-defensive-patterns ;;
    esac
    for st in $stacks; do
        [ -z "$(stack_files "$st" | head -1)" ] || stack_skill "$st"
    done
    return 0
}

upstream_source() {
    local repo commit path
    case "$1" in
        coding-standards|golang-patterns|golang-testing|rust-patterns|rust-testing|typescript-patterns|swiftui-patterns|swift-concurrency-6-2|postgres-patterns|vue-patterns|vite-patterns|frontend-patterns|backend-patterns|docker-patterns|terraform-patterns)
            repo=affaan-m/ECC; commit="$ECC_COMMIT"; path="skills/$1" ;;
        bash-defensive-patterns)
            repo=wshobson/agents; commit="$WSHOBSON_COMMIT"; path="plugins/shell-scripting/skills/$1" ;;
        *) return 1 ;;
    esac
    printf '%s\t%s\t%s\n' "$repo" "${SLYED_SKILLS_COMMIT:-$commit}" "$path"
}

specialist_path() {
    case "$1" in
        go) echo "plugins/systems-programming/agents/golang-pro.md" ;;
        rust) echo "plugins/systems-programming/agents/rust-pro.md" ;;
        typescript) echo "plugins/javascript-typescript/agents/typescript-pro.md" ;;
        sql) echo "plugins/database-design/agents/sql-pro.md" ;;
        bash) echo "plugins/shell-scripting/agents/bash-pro.md" ;;
        swift) echo "plugins/multi-platform-apps/agents/ios-developer.md" ;;
        *) echo "" ;;
    esac
}

specialist_body() {
    local lang="$1" path body
    path="$(specialist_path "$lang")"
    if [ -z "$path" ]; then
        printf 'No upstream specialist exists for %s; `%s/references/%s.md` is whole.\n' "$(lang_title "$lang")" "$CLEAN" "$lang"
        return 0
    fi
    body="$(gh api "repos/wshobson/agents/contents/$path?ref=$WSHOBSON_COMMIT" --jq '.content' 2>&1)" || die "cannot fetch wshobson/agents@$WSHOBSON_COMMIT:$path: $(tail -1 <<< "$body")"
    printf 'From `wshobson/agents@%s`, `%s`, unedited below this line. Every point above ranks over it.\n\n' "${WSHOBSON_COMMIT:0:12}" "$path"
    printf '%s' "$body" | base64 -d | awk 'NR==1 && /^---$/ {fm=1; next} fm && /^---$/ {fm=0; next} fm {next} /^#/ {print "#" $0; next} {print}' | sed '/./,$!d'
}

fetch_skill() {
    local name="$1" out="$2" repo commit path files f err
    IFS=$'\t' read -r repo commit path < <(upstream_source "$name")
    files="$(gh api "repos/$repo/git/trees/$commit:$path?recursive=1" --jq '.tree[] | select(.type == "blob") | .path' 2>&1)" || die "cannot list $repo@$commit:$path: $(tail -1 <<< "$files")"
    [ -n "$files" ] || die "$repo@$commit:$path holds no file"
    while IFS= read -r f; do
        mkdir -p "$out/$(dirname "$f")"
        err="$(curl -fsS --max-time 30 -o "$out/$f" "https://raw.githubusercontent.com/$repo/$commit/$path/$f" 2>&1)" || die "cannot fetch $repo@$commit:$path/$f: ${err#curl: }"
    done <<< "$files"
    [ -f "$out/SKILL.md" ] && [ "$(sed -n 's/^name:[[:space:]]*//p' "$out/SKILL.md" | head -1)" = "$name" ] || die "$repo@$commit:$path is not the $name skill"
    printf '%s\n' "$files" > "$out.files"
}

from_upstream() {
    [ -f "$1" ] && jq -e --arg n "$2" --arg r "$3" 'any(.skills[]; .name == $n and .repo == $r)' "$1" > /dev/null
}

cmd_skills() {
    local root="$main/.claude/skills" manifest name lang dir state repo commit path f
    manifest="$root/$UPSTREAM_JSON"
    if [ -f "$manifest" ]; then jq -e '.skills | type == "array"' "$manifest" > /dev/null 2>&1 || die "unreadable manifest: .claude/skills/$UPSTREAM_JSON"; fi
    : > "$WORK/want"
    if [ $# -gt 0 ]; then
        printf '%s\n' "$@" >> "$WORK/want"
    else
        for lang in $LANGS; do
            [ -n "$(lang_files "$lang" | head -1)" ] || continue
            [ "$lang" != svelte ] || printf 'none\tsvelte\tno upstream skill, %s/references/svelte.md holds it\n' "$CLEAN"
            lang_skills "$lang" >> "$WORK/want"
        done
    fi
    if [ -f "$manifest" ]; then jq -r '.skills[].name' "$manifest" >> "$WORK/want"; fi
    sort -u -o "$WORK/want" "$WORK/want"
    [ -s "$WORK/want" ] || { printf 'none\t-\tno language or stack with an upstream skill\n'; return 0; }
    mkdir -p "$WORK/skills"
    while IFS= read -r name; do
        upstream_source "$name" > /dev/null || die "no upstream skill named $name"
        fetch_skill "$name" "$WORK/skills/$name"
    done < "$WORK/want"
    if [ -f "$manifest" ]; then cp "$manifest" "$WORK/manifest.json"; else echo '{"skills": []}' > "$WORK/manifest.json"; fi
    while IFS= read -r name; do
        dir="$root/$name"
        IFS=$'\t' read -r repo commit path < <(upstream_source "$name")
        if [ -e "$dir" ] && ! from_upstream "$manifest" "$name" "$repo"; then
            printf 'refused\t%s\t.claude/skills/%s exists and did not come from %s\n' "$name" "$name" "$repo"
            continue
        fi
        state=kept
        [ -d "$dir" ] || state=installed
        while IFS= read -r f; do
            if [ "$state" = kept ] && ! cmp -s "$WORK/skills/$name/$f" "$dir/$f"; then state=updated; fi
        done < "$WORK/skills/$name.files"
        if [ "$state" != kept ]; then mkdir -p "$dir" && cp -R "$WORK/skills/$name/." "$dir/"; fi
        jq -r --arg n "$name" '.skills[] | select(.name == $n) | .files[]?' "$WORK/manifest.json" | while IFS= read -r f; do
            grep -qxF "$f" "$WORK/skills/$name.files" || { [ ! -e "$dir/$f" ] || printf 'stale\t%s\t.claude/skills/%s/%s\tno longer upstream, left in place\n' "$name" "$name" "$f"; }
        done
        jq --arg n "$name" --arg r "$repo" --arg c "$commit" --arg p "$path" --rawfile fs "$WORK/skills/$name.files" \
            '.skills = ([.skills[] | select(.name != $n)] + [{name: $n, repo: $r, commit: $c, path: $p, files: ($fs | split("\n") | map(select(length > 0)))}] | sort_by(.name))' \
            "$WORK/manifest.json" > "$WORK/manifest.next"
        mv "$WORK/manifest.next" "$WORK/manifest.json"
        printf '%s\t%s\t.claude/skills/%s\t%s@%s:%s\n' "$state" "$name" "$name" "$repo" "${commit:0:12}" "$path"
    done < "$WORK/want"
    if [ "$(jq '.skills | length' "$WORK/manifest.json")" -gt 0 ]; then
        mkdir -p "$root"
        cp "$WORK/manifest.json" "$manifest"
        printf 'manifest\t.claude/skills/%s\n' "$UPSTREAM_JSON"
    fi
}

lang_paths() {
    spoke_files "$1" | awk -F/ 'NF > 0 { print (NF > 1 ? $1 "/" : $0) }' | sort | uniq -c | sort -rn | head -4 | awk '{ print "`" $2 "`" }' | paste -sd ',' - | sed 's/,/, /g'
}

cmd_spokes() {
    local lang n names state
    for lang in $LANGS; do
        n="$(spoke_files "$lang" | grep -c . || true)"
        [ "$n" -gt 0 ] || continue
        names="$(lang_skills "$lang" | paste -sd ',' -)"
        state=missing
        [ ! -f "$main/.claude/agents/$lang.md" ] || state=exists
        printf 'spoke\t%s\t%s files\t%s\t%s/references/%s.md\t%s\t%s\n' "$lang" "$n" "$(lang_paths "$lang")" "$CLEAN" "$lang" "${names:-none}" "$state"
    done
}

# The clean-code section of an agent: the index, the language file, the upstream skills installed for the language.
clean_section() {
    local lang="$1" skills="" s
    for s in $(lang_skills "$lang"); do
        skills="${skills:+$skills, }\`.claude/skills/$s/SKILL.md\`"
        [ -f "$main/.claude/skills/$s/SKILL.md" ] || printf 'missing\t.claude/skills/%s/SKILL.md\tagents.sh skills installs it\n' "$s" >&2
    done
    if [ -n "$skills" ]; then skills="The upstream skills installed for $(lang_title "$lang"), generic and never edited: $skills."; else skills="No upstream skill covers $(lang_title "$lang"), so its clean-code file is whole."; fi
    printf '## Clean code\n\nBefore the first edit read the `clean-code` index, `%s/SKILL.md`, the files it names for the change, and `%s/references/%s.md`. %s Rank, highest first: the repo rules above, the clean-code files, the upstream skills. Nothing of them is restated here.\n' "$CLEAN" "$CLEAN" "$lang" "$skills"
}

cmd_agent() {
    local template="$1" name="$2" lang="${3:-}" section="" body="" target
    target="$main/.claude/agents/$name.md"
    [ -n "$lang" ] || ! is_lang "$name" || lang="$name"
    if [ -n "$lang" ]; then
        is_lang "$lang" || die "unknown language $lang; languages: $LANGS"
        [ -f "$here/../clean-code/references/$lang.md" ] || die "no clean-code file for $lang"
        [ "$template" = specialist ] || die "a language is for the specialist template only"
    fi
    if [ -e "$target" ]; then
        echo "agents: $target exists, edit it in place; align $name merges the clean-code pointer into it" >&2
        exit 1
    fi
    if [ "$template" = specialist ] && [ -n "$lang" ]; then
        section="$(clean_section "$lang")"
        body="$(specialist_body "$lang")"
    fi
    mkdir -p "$main/.claude/agents"
    printf '%s\n' "$section" > "$WORK/clean.md"
    printf '%s\n' "$body" > "$WORK/specialist.md"
    awk -v rules="$here/templates/rules.md" -v clean="$WORK/clean.md" -v spec="$WORK/specialist.md" -v have="$lang" -v name="$name" '
        function put(file) { while ((getline line < file) > 0) print line; close(file) }
        /^\{\{rules\}\}$/ { put(rules); next }
        /^\{\{clean_code\}\}$/ { if (have != "") put(clean); else print "## Clean code\n\nBefore the first edit read the `clean-code` index, `~/.slycbar/plugin/slyed/skills/clean-code/SKILL.md`, the files it names for the change, and its file for {{language}}; {{upstream_skills}}. Rank, highest first: the repo rules above, the clean-code files, the upstream skills."; next }
        /^\{\{specialist\}\}$/ { if (have != "") { print "## Specialist\n\nGeneric expertise, followed only where nothing above says otherwise.\n"; put(spec) } next }
        { gsub(/\{\{name\}\}/, name); print }
    ' "$here/templates/$template.md" > "$target"
    echo "agents: wrote $target"
    echo "agents: fill each placeholder:"
    grep -no '{{[a-z_]*}}' "$target" | sed 's/^/  /' || true
}

# Brings a hand written agent in line without rewording it: the clean-code section and the specialist are added, the old pointers are repointed.
cmd_align() {
    local name="$1" lang="${2:-}" f tmp body
    f="$main/.claude/agents/$name.md"
    [ -f "$f" ] || die "$f does not exist"
    [ -n "$lang" ] || ! is_lang "$name" || lang="$name"
    [ -n "$lang" ] || die "which language is $name? agents.sh align $name <$(echo $LANGS | tr ' ' '|')>"
    is_lang "$lang" || die "unknown language $lang; languages: $LANGS"
    [ -f "$here/../clean-code/references/$lang.md" ] || die "no clean-code file for $lang"
    tmp="$WORK/aligned.md"
    sed -e 's#~/\.claude/skills/clean-code/#~/.slycbar/plugin/slyed/skills/clean-code/#g' \
        -e 's#`~/\.claude/agents/clean-code\.md`#`~/.slycbar/plugin/slyed/skills/clean-code/SKILL.md`#g' "$f" > "$tmp"
    if grep -q "^## Clean code" "$tmp" || grep -q "clean-code/SKILL\.md" "$tmp"; then
        printf 'kept\t%s\tpoints to the clean-code index\n' "$name"
    else
        { printf '\n'; clean_section "$lang"; } >> "$tmp"
        printf 'merged\t%s\tClean code section\n' "$name"
    fi
    if [ -n "$(specialist_path "$lang")" ] && ! grep -q "^## Specialist" "$tmp"; then
        body="$(specialist_body "$lang")"
        { printf '\n## Specialist\n\nGeneric expertise, followed only where nothing above says otherwise.\n\n%s\n' "$body"; } >> "$tmp"
        printf 'merged\t%s\tSpecialist section\n' "$name"
    fi
    cat "$tmp" > "$f"
    grep -q '^tools:' "$f" || printf 'align\t%s\tno tools line, so it inherits Agent and SendMessage\n' "$name"
    grep -q '^tools:.*\(Agent\|SendMessage\)' "$f" && printf 'align\t%s\ttools carry Agent or SendMessage\n' "$name"
    grep -q '^## What you return\|^## Return' "$f" || printf 'align\t%s\tno closing report section\n' "$name"
    echo "agents: aligned $f"
}

cmd=${1:-}
case "$cmd" in
    skills) shift; cmd_skills "$@" ;;
    spokes) cmd_spokes ;;
    align) [ -n "${2:-}" ] || usage; cmd_align "$2" "${3:-}" ;;
    task|docs|specialist) cmd_agent "$cmd" "${2:-$cmd}" "${3:-}" ;;
    *) usage ;;
esac
