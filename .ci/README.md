# Playwright self-healing MVP

This POC is intentionally conservative: a red test does not automatically
invoke Codex.

## Decision flow

1. Jenkins runs `Home loads properly` once on Chromium with one worker and no
   Playwright retries.
2. If it passes, the pipeline stops without healing.
3. If it fails, Jenkins runs it once more.
4. If the rerun passes, Jenkins marks the build unstable as a transient/flaky
   failure and does not invoke Codex.
5. If both runs fail, this MVP only accepts the known deterministic stale-title
   fingerprint: expected `Beanywood Caf`, received `Beanywood Café`. Any other
   error, including navigation, network, server, auth, or browser failures,
   fails closed without invoking Codex.
6. Jenkins creates a temporary Git worktree from the original SHA and invokes
   Codex there. The original checkout is not edited.
7. Codex delegates to the project `playwright_test_healer`. The healer may leave
   a minimal uncommitted change only in allowlisted test-code directories and
   must obtain three consecutive green runs.
8. Jenkins checks the diff and then runs the repaired target three more times.
9. Only the optional publish stage can commit, push, and open a pull request.
   It never merges.

This is not the general failure classifier planned for phase 2. It proves the
workflow for one known stale expectation while avoiding an LLM call for every
failure.

## Files

- `Jenkinsfile`: orchestration, isolated worktree, credentials, validation, and
  optional pull-request publication.
- `.ci/heal-prompt.txt`: strict orchestration and healer instructions.
- `.ci/heal-result.schema.json`: machine-readable Codex final response.
- `.ci/validate-heal.sh`: diff allowlist and anti-bypass guardrails.
- `.ci/run-heal-local.sh`: same POC flow locally, without commit, push, or PR.
- `.codex/agents/playwright_test_healer.toml`: generated Playwright custom
  subagent used by the prompt.

## Jenkins prerequisites

The agent needs Bash, Git, Node.js/npm, Codex CLI, and GitHub CLI. For this
local-only POC, authenticate the Codex CLI as the operating-system user that
runs Jenkins:

- Run `codex login --device-auth` as the `jenkins` user and keep
  `/var/jenkins_home` on a persistent, access-controlled volume. This reuses
  ChatGPT-managed Codex access and is appropriate only for this trusted local
  runner. Never expose the resulting `auth.json`, archive it, or run untrusted
  pull-request code with this session.
- `github-playwright-healer-token`: only exposed after all guardrails and six
  total post-repair green runs. Codex never receives it.

`PUBLISH_PR` defaults to `false`. Enable it only after the non-publishing POC
has passed and the GitHub token can push branches and create pull requests.

## Local run

Install dependencies and the Chromium browser once, authenticate Codex, then
run:

```bash
npm ci
npx playwright install chromium
./.ci/run-heal-local.sh
```

The script stores the Codex JSONL stream, structured result, verification logs,
and final patch in a printed directory under `/tmp`. It removes the temporary
worktree and its local bot branch on exit. It never commits or publishes.
