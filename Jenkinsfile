pipeline {
    agent any

    options {
        skipDefaultCheckout(true)
        disableConcurrentBuilds()
        timestamps()
    }

    parameters {
        booleanParam(
            name: 'PUBLISH_PR',
            defaultValue: false,
            description: 'Create the bot branch, commit, push, and pull request after validation.'
        )
    }

    environment {
        TARGET_TEST = 'Home loads properly'
        TARGET_FILE = 'tests/smoke-test.spec.ts'
        BASE_BRANCH = 'main'
        CODEX_CREDENTIALS_ID = 'openai-codex-api-key'
        GITHUB_CREDENTIALS_ID = 'github-playwright-healer-token'
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
                script {
                    env.BASE_SHA = sh(
                        script: 'git rev-parse HEAD',
                        returnStdout: true
                    ).trim()
                    env.HEAL_BRANCH = "bot/playwright-heal-${env.BUILD_NUMBER}"
                    env.HEAL_DIR = "${env.WORKSPACE}@heal-${env.BUILD_NUMBER}"
                    env.HEAL_ARTIFACT_DIR = "${env.WORKSPACE}/.heal-artifacts/${env.BUILD_NUMBER}"
                }
                sh '''#!/usr/bin/env bash
                    set -euo pipefail
                    mkdir -p "$HEAL_ARTIFACT_DIR"
                '''
            }
        }

        stage('Install') {
            steps {
                sh '''#!/usr/bin/env bash
                    set -euo pipefail
                    npm ci
                    npx playwright install --with-deps chromium
                    command -v codex
                '''
            }
        }

        stage('Classify candidate failure') {
            steps {
                script {
                    env.SHOULD_HEAL = 'false'
                    List<Integer> statuses = []

                    for (int attempt = 1; attempt <= 2; attempt++) {
                        int testStatus = sh(
                            script: """#!/usr/bin/env bash
                                set -uo pipefail
                                CI=1 FORCE_COLOR=0 NO_COLOR=1 npx playwright test \"\$TARGET_FILE\" \\
                                    --grep \"\$TARGET_TEST\" \\
                                    --project=chromium \\
                                    --workers=1 \\
                                    --retries=0 \\
                                    --reporter=line \\
                                    > \"\$HEAL_ARTIFACT_DIR/baseline-${attempt}.log\" 2>&1
                            """,
                            returnStatus: true
                        )
                        statuses.add(testStatus)
                        sh "cat \"\$HEAL_ARTIFACT_DIR/baseline-${attempt}.log\""
                    }

                    if (statuses[0] == 0) {
                        currentBuild.description = 'Target passed; no healing needed'
                        return
                    }

                    if (statuses[1] == 0) {
                        unstable("${env.TARGET_TEST} passed on rerun; treating it as transient and not invoking Codex.")
                        return
                    }

                    String firstFailure = readFile("${env.HEAL_ARTIFACT_DIR}/baseline-1.log")
                    String secondFailure = readFile("${env.HEAL_ARTIFACT_DIR}/baseline-2.log")
                    boolean supportedStaleExpectation = [firstFailure, secondFailure].every { log ->
                        log.contains('Expected: "Beanywood Caf"') &&
                        log.contains('Received: "Beanywood Café"')
                    }

                    if (!supportedStaleExpectation) {
                        error('Failure is not a deterministic stale-title expectation; Codex will not be invoked.')
                    }

                    env.SHOULD_HEAL = 'true'
                    currentBuild.description = 'Deterministic stale expectation selected for healing'
                }
            }
        }

        stage('Create isolated worktree') {
            when {
                expression { return env.SHOULD_HEAL == 'true' }
            }
            steps {
                sh '''#!/usr/bin/env bash
                    set -euo pipefail

                    if git show-ref --verify --quiet "refs/heads/$HEAL_BRANCH"; then
                        echo "Local branch already exists: $HEAL_BRANCH" >&2
                        exit 1
                    fi

                    git worktree add -b "$HEAL_BRANCH" "$HEAL_DIR" "$BASE_SHA"

                    if [[ ! -d "$WORKSPACE/node_modules" ]]; then
                        echo 'node_modules is missing after npm ci' >&2
                        exit 1
                    fi

                    ln -s "$WORKSPACE/node_modules" "$HEAL_DIR/node_modules"
                '''
            }
        }

        stage('Run Codex Playwright healer') {
            when {
                expression { return env.SHOULD_HEAL == 'true' }
            }
            steps {
                withCredentials([
                    string(
                        credentialsId: env.CODEX_CREDENTIALS_ID,
                        variable: 'CODEX_API_KEY'
                    )
                ]) {
                    sh '''#!/usr/bin/env bash
                        set -euo pipefail

                        {
                            cat "$WORKSPACE/.ci/heal-prompt.txt"
                            printf '\n\nBaseline failure captured by Jenkins:\n\n'
                            cat "$HEAL_ARTIFACT_DIR/baseline-1.log"
                            printf '\n\nConfirmation rerun captured by Jenkins:\n\n'
                            cat "$HEAL_ARTIFACT_DIR/baseline-2.log"
                        } | CODEX_API_KEY="$CODEX_API_KEY" codex --ask-for-approval never exec \
                            --cd "$HEAL_DIR" \
                            --ephemeral \
                            --sandbox workspace-write \
                            -c 'sandbox_workspace_write.network_access=true' \
                            -c 'shell_environment_policy.ignore_default_excludes=false' \
                            --color never \
                            --json \
                            --output-schema "$WORKSPACE/.ci/heal-result.schema.json" \
                            --output-last-message "$HEAL_ARTIFACT_DIR/heal-result.json" \
                            - > "$HEAL_ARTIFACT_DIR/codex-events.jsonl"
                    '''
                }
            }
        }

        stage('Guardrails') {
            when {
                expression { return env.SHOULD_HEAL == 'true' }
            }
            steps {
                dir(env.HEAL_DIR) {
                    sh '"$WORKSPACE/.ci/validate-heal.sh" "$BASE_SHA"'
                }
            }
        }

        stage('Independent verification') {
            when {
                expression { return env.SHOULD_HEAL == 'true' }
            }
            steps {
                dir(env.HEAL_DIR) {
                    sh '''#!/usr/bin/env bash
                        set -euo pipefail

                        for attempt in 1 2 3; do
                            CI=1 npx playwright test "$TARGET_FILE" \
                                --grep "$TARGET_TEST" \
                                --project=chromium \
                                --workers=1 \
                                --retries=0 \
                                --reporter=line \
                                | tee "$HEAL_ARTIFACT_DIR/verification-${attempt}.log"
                        done
                    '''
                }
            }
        }

        stage('Publish pull request') {
            when {
                expression {
                    return env.SHOULD_HEAL == 'true' && params.PUBLISH_PR
                }
            }
            steps {
                withCredentials([
                    string(
                        credentialsId: env.GITHUB_CREDENTIALS_ID,
                        variable: 'GH_TOKEN'
                    )
                ]) {
                    dir(env.HEAL_DIR) {
                        sh '''#!/usr/bin/env bash
                            set -euo pipefail

                            git config user.name 'playwright-healer'
                            git config user.email 'playwright-healer@users.noreply.github.com'

                            git diff --name-only -z "$BASE_SHA" \
                                | xargs -0 git add --
                            git diff --cached --quiet && {
                                echo 'No staged repair to publish' >&2
                                exit 1
                            }

                            git commit -m "test: heal $TARGET_TEST"
                            gh auth setup-git
                            git push --set-upstream origin "$HEAL_BRANCH"

                            gh pr create \
                                --base "$BASE_BRANCH" \
                                --head "$HEAL_BRANCH" \
                                --title "test: heal $TARGET_TEST" \
                                --body "Automated Playwright healer proposal for build $BUILD_URL. No auto-merge was performed."
                        '''
                    }
                }
            }
        }
    }

    post {
        always {
            script {
                if (env.HEAL_DIR?.trim()) {
                    sh(
                        script: '''#!/usr/bin/env bash
                            set +e
                            cd "$WORKSPACE"
                            git worktree remove --force "$HEAL_DIR"
                            git worktree prune
                        ''',
                        returnStatus: true
                    )
                }
            }
            archiveArtifacts(
                artifacts: '.heal-artifacts/**/*',
                allowEmptyArchive: true,
                fingerprint: true
            )
        }
    }
}
