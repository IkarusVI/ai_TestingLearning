#!/usr/bin/env bash

set -euo pipefail

base_ref="${1:-HEAD}"

fail() {
    printf 'Guardrail rejected repair: %s\n' "$*" >&2
    exit 1
}

git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || fail 'current directory is not a Git worktree'
git rev-parse --verify "${base_ref}^{commit}" >/dev/null 2>&1 \
    || fail "invalid base revision: ${base_ref}"

status_lines=()
while IFS= read -r status_line; do
    status_lines+=("$status_line")
done < <(git status --porcelain=v1 --untracked-files=all)
(( ${#status_lines[@]} > 0 )) || fail 'no changed file exists'

changed_files=()
while IFS= read -r changed_file; do
    changed_files+=("$changed_file")
done < <(git diff --name-only --no-renames "$base_ref" --)
(( ${#changed_files[@]} > 0 )) || fail 'no tracked diff exists'

while IFS=$'\t' read -r status path extra; do
    [[ -n "${status:-}" ]] || continue

    [[ "$status" == 'M' ]] \
        || fail "only existing files may be modified; found status ${status} for ${path}${extra:+ -> ${extra}}"

    case "$path" in
        tests/*|pages/*|fixtures/*|locators/*)
            ;;
        *)
            fail "path is outside the allowlist: $path"
            ;;
    esac
done < <(git diff --name-status --no-renames "$base_ref" --)

for status_line in "${status_lines[@]}"; do
    worktree_status="${status_line:0:2}"
    path="${status_line:3}"

    case "$path" in
        node_modules|.playwright-mcp/*|test-results/*|playwright-report/*|blob-report/*)
            # Playwright and its MCP server create runtime evidence. These
            # paths are never staged and do not belong to the proposed patch.
            continue
            ;;
    esac

    [[ "$worktree_status" != '??' ]] \
        || fail "new files are forbidden: $path"

    [[ "$worktree_status" != *D* ]] \
        || fail "deleted files are forbidden: $path"

    [[ "$worktree_status" != *R* ]] \
        || fail "renamed files are forbidden: $path"
done

added_lines="$({ git diff --unified=0 "$base_ref" -- "${changed_files[@]}" || true; } \
    | sed -n '/^+++ /d; /^+/p')"

if grep -Eq 'test\.(skip|fixme|only)[[:space:]]*\(|test\.describe\.(skip|only)[[:space:]]*\(' \
    <<<"$added_lines"; then
    fail 'the repair introduces a skipped, fixme, or focused test'
fi

for path in "${changed_files[@]}"; do
    before_count="$(git show "${base_ref}:${path}" \
        | awk '{ count += gsub(/expect[[:space:]]*\(/, "&") } END { print count + 0 }')"
    after_count="$(awk '{ count += gsub(/expect[[:space:]]*\(/, "&") } END { print count + 0 }' "$path")"

    [[ "$after_count" -ge "$before_count" ]] \
        || fail "assertion count decreased in $path (${before_count} -> ${after_count})"
done

printf 'Guardrails accepted repair in:\n'
printf '  - %s\n' "${changed_files[@]}"
