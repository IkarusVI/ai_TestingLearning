#!/usr/bin/env bash

set -euo pipefail

repo_root="$(git rev-parse --show-toplevel)"
base_sha="$(git -C "$repo_root" rev-parse HEAD)"
target_file='tests/smoke-test.spec.ts'
target_test='Home loads properly'
run_id="$(date -u +%Y%m%dT%H%M%SZ)-$$"
heal_branch="bot/playwright-heal-local-${run_id}"
artifact_dir="$(mktemp -d "/tmp/playwright-heal-${run_id}.XXXXXX")"
heal_dir="${artifact_dir}/worktree"
worktree_created=false

cleanup() {
    if [[ "$worktree_created" == true ]]; then
        git -C "$repo_root" worktree remove --force "$heal_dir" >/dev/null 2>&1 || true
        git -C "$repo_root" worktree prune >/dev/null 2>&1 || true
    fi

    if git -C "$repo_root" show-ref --verify --quiet "refs/heads/$heal_branch"; then
        git -C "$repo_root" branch -D "$heal_branch" >/dev/null 2>&1 || true
    fi

    printf '\nLocal artifacts: %s\n' "$artifact_dir"
}
trap cleanup EXIT

for command_name in git node npm npx codex; do
    command -v "$command_name" >/dev/null 2>&1 \
        || { printf 'Missing required command: %s\n' "$command_name" >&2; exit 1; }
done

[[ -d "$repo_root/node_modules" ]] \
    || { printf 'Run npm ci before this script.\n' >&2; exit 1; }

printf '1/6 Confirming the same deterministic failure twice...\n'
baseline_statuses=()
for attempt in 1 2; do
    set +e
    CI=1 FORCE_COLOR=0 NO_COLOR=1 npx playwright test "$target_file" \
        --grep "$target_test" \
        --project=chromium \
        --workers=1 \
        --retries=0 \
        --reporter=line \
        > "$artifact_dir/baseline-${attempt}.log" 2>&1
    baseline_statuses+=("$?")
    set -e
    cat "$artifact_dir/baseline-${attempt}.log"
done

[[ "${baseline_statuses[0]}" -ne 0 ]] \
    || { printf 'Target passed; nothing to heal.\n' >&2; exit 1; }
[[ "${baseline_statuses[1]}" -ne 0 ]] \
    || { printf 'Target passed on rerun; treating it as transient.\n' >&2; exit 1; }

for attempt in 1 2; do
    grep -Fq 'Expected: "Beanywood Caf"' "$artifact_dir/baseline-${attempt}.log" \
        || { printf 'Failure is not eligible for this MVP.\n' >&2; exit 1; }
    grep -Fq 'Received: "Beanywood Café"' "$artifact_dir/baseline-${attempt}.log" \
        || { printf 'Failure is not eligible for this MVP.\n' >&2; exit 1; }
done

printf '2/6 Creating isolated worktree...\n'
git -C "$repo_root" worktree add -b "$heal_branch" "$heal_dir" "$base_sha"
worktree_created=true
ln -s "$repo_root/node_modules" "$heal_dir/node_modules"

printf '3/6 Running Codex and the Playwright healer...\n'
{
    cat "$repo_root/.ci/heal-prompt.txt"
    printf '\n\nBaseline failure captured by the local runner:\n\n'
    cat "$artifact_dir/baseline-1.log"
    printf '\n\nConfirmation rerun captured by the local runner:\n\n'
    cat "$artifact_dir/baseline-2.log"
} | codex --ask-for-approval never exec \
    --cd "$heal_dir" \
    --ephemeral \
    --sandbox workspace-write \
    -c 'sandbox_workspace_write.network_access=true' \
    -c 'shell_environment_policy.ignore_default_excludes=false' \
    --color never \
    --json \
    --output-schema "$repo_root/.ci/heal-result.schema.json" \
    --output-last-message "$artifact_dir/heal-result.json" \
    - > "$artifact_dir/codex-events.jsonl"

printf '4/6 Applying guardrails...\n'
(
    cd "$heal_dir"
    "$repo_root/.ci/validate-heal.sh" "$base_sha"
    git diff --binary "$base_sha" -- > "$artifact_dir/heal.patch"
)

printf '5/6 Verifying independently three times...\n'
for attempt in 1 2 3; do
    (
        cd "$heal_dir"
        CI=1 npx playwright test "$target_file" \
            --grep "$target_test" \
            --project=chromium \
            --workers=1 \
            --retries=0 \
            --reporter=line
    ) | tee "$artifact_dir/verification-${attempt}.log"
done

printf '6/6 POC succeeded. Patch saved to %s/heal.patch\n' "$artifact_dir"
