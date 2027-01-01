# iMusic: QA automation and release review

Reviewed: `/home/claude/imusic/docs/PLAN.md`, all 467 lines. Checked on 2027-01-01.

How to read the marks:

- **Verified**: I read the linked page or ran the command today.
- **Tested here**: I ran it on this Linux machine.
- **Unverified**: my judgment, or something only a Mac or an Apple account can prove.

Nothing in the plan or the repository was changed.

## Decide these first

| # | Finding | Severity | What to do |
| --- | --- | --- | --- |
| 2 | On a private repository with GitHub Free, "no merge without green tests" cannot be enforced | High | Owner picks: public repository, GitHub Pro, or GitHub Team |
| 3 | The plan says the owner builds each slice in Xcode on a Mac (lines 19, 24, 371). The build now runs on GitHub | High | Rewrite "What you need" and every "Check in Xcode" list. CarPlay is the one part that still needs a Mac or a real car |
| 4 | The `xcode-27` runner has no iOS 26 simulator, but iOS 26 is the minimum version | High | Weekly job that downloads iOS 26.5. It is in the workflow below |
| 5 | The App Group can disappear from a TestFlight build signed in CI. Widgets and Share Sheet then fail silently | High | Use the signing order in part 5 and check entitlements before upload |
| 6 | The privacy manifest waits until slice e and names two of the four API groups the app will probably use | Medium | Move it to slice a, one file per target |
| 7 | iPhone Duo is on sale, and [Apple asks developers to support it](https://developer.apple.com/app-store/submitting/). The plan never mentions it | Medium | Owner decides scope. The runner already has the simulator |
| 8 | The plan has no UI test target, snapshot, performance or accessibility test | Medium | Part 1 |

---

## 1. Test strategy

### What a Mac minute costs

Verified on [runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing) and [Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions):

| Item | Price or allowance |
| --- | --- |
| Standard macOS runner, which includes `xcode-27` | $0.062 per minute |
| Linux 2-core | $0.006 per minute |
| Linux 1-core (`ubuntu-slim`) | $0.002 per minute |
| Included on private repositories: Free | $12 a month, or about 193 Mac minutes |
| Included: Pro or Team | $18 a month, or about 290 Mac minutes |
| Standard runners on a **public** repository | Free |
| Rounding | Each job rounds up to a full minute |
| No payment method on the account | Runs stop when the allowance is used up |
| Mac jobs at the same time | [5 on Free, Pro and Team](https://docs.github.com/en/actions/reference/limits) |

The allowance is now an amount of money, not 2,000 minutes with a multiplier. Older guides are wrong on this. GitHub's own [pricing page](https://github.com/pricing) still shows the minutes.

`xcode-27` is a [standard runner](https://docs.github.com/en/actions/reference/runners/github-hosted-runners). Do not use `xcode-27-xlarge`: it costs $0.102 per minute and is not free on public repositories.

**Estimate.** The durations are guesses until the first real run. Measure, then correct this table.

| Run | Guess | Cost | How many fit in $12 |
| --- | --- | --- | --- |
| Draft pull request or core only | 3 Linux minutes | $0.02 | about 540 |
| Ready pull request | plus 12 Mac minutes | $0.77 | about 15 |
| Nightly full suite | 25 Mac minutes | $1.57 | about 7 |
| Weekly iOS 26 | 30 Mac minutes | $1.88 | about 6 |

Several AI tools opening 10 ready pull requests a day would cost about $230 a month on a private repository. The draft rule below is therefore the most important cost control.

### What runs when

| Level | What it covers | Where | When |
| --- | --- | --- | --- |
| Unit, pure logic | Queue, shuffle, repeat, scan compare, duplicates, search ranking, smart rules, lyrics, format badge | Linux, `iMusicCore` | Every push to a pull request |
| Unit, app | `PlaybackController` with a fake renderer, `LibraryStore` in memory, file reading with fixtures | iPhone simulator | Ready pull request |
| Integration | Real scan of a temporary folder, schema migration, import, a stale bookmark, a damaged file mid-scan | iPhone simulator | Ready pull request if fast, otherwise nightly |
| UI smoke (e2e) | 5 flows, listed below | One iPhone, one iPad | Ready pull request |
| UI full (e2e) | Every screen in loading, empty, ready and failed | iPhone and iPad | Nightly, only when `main` changed |
| Accessibility audit | Every main screen | iPhone and iPad | 3 screens in smoke, all screens nightly |
| Snapshot | Shared components only, light, dark and largest text | One fixed simulator | Nightly |
| Performance | 10,000 songs: search, scan compare, insert, scroll | Linux for logic, simulator for the rest | Linux always, simulator nightly |
| Oldest system | Unit tests and smoke on iOS 26.5 | iPhone and iPad | Weekly |
| Real device | Audio, AirPlay, calls, CarPlay, battery, VoiceOver | Owner's iPhone through TestFlight | Before each release |

**Five smoke flows:** first launch to library; play a song, then Next and Previous; search and play; remove a song, then Undo; on iPad, sidebar to album to player.

### Rules that make the tests trustworthy

1. **The simulator has no music library.** Apple says so in [its Media Player guide](https://developer.apple.com/documentation/mediaplayer/playing-audio-using-the-built-in-music-player). Put `MPMediaQuery` behind a protocol and give UI tests a fake one. Music app songs can only be proven on a real iPhone.
2. **Start UI tests from a known state.** A launch argument selects an in-memory library with fixture songs, a fixed clock and a silent renderer.
3. **Test the real renderer with numbers.** Decode two joined files and compare the sample count and the samples at the join. This needs no speaker. Whether it *sounds* right needs a device.
4. **Generate fixture songs.** Short tones in FLAC, ALAC, WAV, AIFF, M4A and MP3. Never commit commercial music.
5. **Use the built-in accessibility audit.** [`performAccessibilityAudit`](https://developer.apple.com/documentation/xcuiautomation/xcuiapplication/performaccessibilityaudit%28for:_:%29) exists from iOS 17. Apple's [audit guide](https://developer.apple.com/documentation/accessibility/performing-accessibility-audits-for-your-app) lists labels, hit size, contrast, clipped text, traits and Dynamic Type. Any ignored issue needs a written reason in the test. It does not replace a VoiceOver pass by a person.
6. **Keep snapshots few.** [swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing) says references must be compared on the same simulator that made them, so record them in CI. It is also a third-party package, so the owner must approve it. Glass effects may render differently from run to run (unverified), so snapshot components, not full screens.
7. **Do not block merges on simulator speed.** Shared runners vary. Show the trend nightly. Block only on generous limits in the Linux tests, where a slow algorithm is obvious.
8. **No automatic retries that hide flaky tests.** A flaky test gets an issue and an owner.
9. **New UI tests may use Swift Testing.** [Xcode 27.3 added this](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes). XCTest is the safer choice while the runner's default is still Xcode 27.1.

### What CI can never prove

- **CarPlay.** From iOS 27, [CarPlay Simulator needs a Mac with a connected iPhone](https://developer.apple.com/documentation/carplay/testing-your-app-in-carplay-simulator), and [the iOS Simulator is not supported](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes). Unit-test the list contents and depth limits. Test the rest in a car.
- AirPlay, Bluetooth, USB audio, phone calls, battery, and a linked USB drive.
- Widgets on iPhone Duo: Xcode 27.1 notes say [most app extensions cannot run in its simulator](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_1-release-notes).

---

## 2. GitHub Actions workflow

### Facts behind the choices

| Topic | Verified fact |
| --- | --- |
| Runner | [`xcode-27` is generally available since 2026-10-15](https://blog.github.com/changelog/2026-10-15-xcode-27-runner-image-generally-available/), Apple silicon only, on macOS 27 |
| Xcode | [The image](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md) has 27.0 to 27.3, and **27.1 is the default**. The workflow selects 27.3 by path |
| Xcode 27.3 | Its folder on the image is named `Xcode_27.3_Release_Candidate.app`, build 27C47. Before an App Store upload, check that this is the final build |
| Simulators | iOS 27.0, 27.1 and 27.2 only. iPhone 17 and iPad (A16) exist in 27.2. No iPhone SE is listed |
| Tools on the image | `xcbeautify`, `jq`, `fastlane`, `swiftformat`. **XcodeGen is not there** |
| Swift on Linux | [Ubuntu 24.04](https://github.com/actions/runner-images/blob/main/images/ubuntu/Ubuntu2404-Readme.md) already includes Swift 6.4.3, and Ubuntu 26.04 has 6.4.4. The official [`swift` container](https://hub.docker.com/_/swift) offers 6.3.2, 6.3.3 and 6.4.4 |
| Swift on the Mac | Xcode 27.1 to 27.3 use [Swift 6.4](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes). The cloud machine has 6.3.2 |

**Why a container for Linux.** The preinstalled Swift changes whenever GitHub updates the image. The container is pinned by digest and matches the cloud machine's 6.3 line. Swift 6.4 is still covered, because the Mac job compiles the same package. To use 6.4 on both sides, change the image to `swift:6.4.4-noble@sha256:bebbd782deedca01bba833c13bc9c59fdedfe021d6ef297d257e2ea316998a64`.

**Why no `paths:` filter at the top.** A required check in a workflow skipped by `paths:` [stays pending and blocks the merge forever](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/collaborating-on-repositories-with-code-quality-features/troubleshooting-required-status-checks). The first job decides instead, and one job named `ci-gate` always reports. Make `ci-gate` the only required check.

**Pins.** I read both action SHAs from the actions' own repositories with `git ls-remote` today. Every `uses:` line is pinned to a full SHA, so none fall back to a version tag. GitHub also recommends [a lockfile for actions](https://docs.github.com/en/actions/reference/security/secure-use), which also covers nested actions. I did not set that up.

### `.github/workflows/ci.yml`

```yaml
# .github/workflows/ci.yml
name: CI

on:
  pull_request:
    types: [opened, synchronize, reopened, ready_for_review]
  push:
    branches: [main]
  schedule:
    # 02:17 Dhaka time, every night: full suite. Skipped when main did not change.
    - cron: "17 2 * * *"
      timezone: "Asia/Dhaka"
    # 03:43 Dhaka time, Sunday: oldest supported iOS (26.x).
    - cron: "43 3 * * 0"
      timezone: "Asia/Dhaka"
  workflow_dispatch:
    inputs:
      suite:
        description: Which app tests to run
        type: choice
        options: [smoke, full, ios26]
        default: smoke

# Nothing here needs to write to the repository.
permissions:
  contents: read

# A newer push to the same pull request cancels the older run.
# Runs on main and on a schedule are never cancelled.
concurrency:
  group: ci-${{ github.workflow }}-${{ github.event_name }}-${{ github.event.pull_request.number || github.ref }}-${{ github.event.schedule || 'none' }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}

jobs:
  changes:
    name: Find what changed
    runs-on: ubuntu-slim
    timeout-minutes: 5
    outputs:
      core: ${{ steps.plan.outputs.core }}
      app: ${{ steps.plan.outputs.app }}
      suite: ${{ steps.plan.outputs.suite }}
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 2 # the PR merge commit and its two parents
          persist-credentials: false

      - name: Choose jobs
        id: plan
        shell: bash
        env:
          EVENT: ${{ github.event_name }}
          SCHEDULE: ${{ github.event.schedule }}
          DRAFT: ${{ github.event.pull_request.draft }}
          INPUT_SUITE: ${{ inputs.suite }}
        run: |
          set -euo pipefail
          core=false; app=false; suite=smoke

          case "$EVENT" in
            pull_request | push)
              # A pull request checks out the merge commit, so HEAD^1 is the base branch.
              # On main, one squash merge is one commit, so HEAD^1 is the previous main.
              if files=$(git diff --name-only HEAD^1 HEAD 2>/dev/null); then
                echo "$files"
              else
                files=$'project.yml\nPackages/iMusicCore/all' # no parent commit: run everything
              fi
              if grep -qE '^(Packages/iMusicCore/|\.github/workflows/ci\.yml$)' <<<"$files"; then core=true; fi
              # Everything except documents and AI tool settings can change the app. New folders count by default.
              if grep -vE '^(docs/|design/|\.claude/|\.codex/|\.agents/|\.gitignore$)|\.md$' <<<"$files" | grep -q .; then app=true; fi
              # Mac minutes are for pull requests that are ready. main was tested in its pull request.
              if [[ "$EVENT" == push || "$DRAFT" == true ]]; then app=false; fi
              ;;
            schedule)
              if [[ "$SCHEDULE" == "43 3 * * 0" ]]; then window=604800; suite=ios26; else window=86400; suite=full; fi
              age=$(( $(date +%s) - $(git log -1 --format=%ct) ))
              # Skip when main has not moved since the last scheduled run.
              if (( age < window + 7200 )); then core=true; app=true; fi
              ;;
            workflow_dispatch)
              core=true; app=true; suite="$INPUT_SUITE"
              ;;
          esac

          { echo "core=$core"; echo "app=$app"; echo "suite=$suite"; } | tee -a "$GITHUB_OUTPUT"

  core:
    name: iMusicCore on Linux
    needs: changes
    if: needs.changes.outputs.core == 'true'
    runs-on: ubuntu-24.04
    timeout-minutes: 15
    # Official image. Tag 6.3.3-noble on 2027-01-01, pinned by digest.
    container: swift:6.3.3-noble@sha256:d537278870c89bf370127584b7953f11885b9255b64970e681f7473a7cebfbc6
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false

      - name: Toolchain
        run: swift --version

      - name: Test
        working-directory: Packages/iMusicCore
        run: swift test --parallel

  app:
    name: App on iPhone and iPad simulators
    needs: [changes, core]
    # Runs when core passed or had nothing to do. Never after a failure.
    if: >-
      !cancelled()
      && needs.changes.result == 'success'
      && needs.changes.outputs.app == 'true'
      && (needs.core.result == 'success' || needs.core.result == 'skipped')
    runs-on: xcode-27
    timeout-minutes: 45
    env:
      DEVELOPER_DIR: /Applications/Xcode_27.3.app/Contents/Developer
      SUITE: ${{ needs.changes.outputs.suite }}
      XCODEGEN_VERSION: 2.49.1
      XCODEGEN_SHA256: 85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
      NSUnbufferedIO: "YES"
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false

      - name: Check Xcode
        run: |
          set -euo pipefail
          test -d "$DEVELOPER_DIR" || { echo "::error::Xcode 27.3 is not on this image"; ls /Applications | grep Xcode; exit 1; }
          xcodebuild -version

      - name: Install XcodeGen
        run: |
          set -euo pipefail
          curl -fsSL --retry 3 -o "$RUNNER_TEMP/xcodegen.zip" \
            "https://github.com/yonaskolb/XcodeGen/releases/download/${XCODEGEN_VERSION}/xcodegen.zip"
          echo "${XCODEGEN_SHA256}  $RUNNER_TEMP/xcodegen.zip" | shasum -a 256 -c -
          unzip -q "$RUNNER_TEMP/xcodegen.zip" -d "$RUNNER_TEMP"
          echo "$RUNNER_TEMP/xcodegen/bin" >> "$GITHUB_PATH"

      - name: Generate the Xcode project
        run: xcodegen generate --spec project.yml

      - name: Get the iOS 26.5 simulator
        if: env.SUITE == 'ios26'
        run: xcodebuild -downloadPlatform iOS -buildVersion 26.5

      - name: Pick simulators
        id: sims
        run: |
          set -euo pipefail
          if [[ "$SUITE" == ios26 ]]; then major=26; else major=27; fi
          xcrun simctl list devices available --json > "$RUNNER_TEMP/sims.json"
          pick() { # newest runtime of this major version; first device whose name matches
            jq -r --arg major "$major" --arg re "$1" '
              [ .devices | to_entries[]
                | (.key | capture("iOS-(?<a>[0-9]+)-(?<b>[0-9]+)")?) as $v
                | select($v != null and $v.a == $major)
                | .value[] | select(.name | test($re))
                | {minor: ($v.b | tonumber), udid, name} ]
              | sort_by(-.minor) | .[0].udid // empty' "$RUNNER_TEMP/sims.json"
          }
          iphone=$(pick '^iPhone 17$'); ipad=$(pick '^iPad \(A16\)$')
          [[ -n "$iphone" && -n "$ipad" ]] || { echo "::error::No matching simulator"; xcrun simctl list devices available; exit 1; }
          { echo "iphone=$iphone"; echo "ipad=$ipad"; } | tee -a "$GITHUB_OUTPUT"

      - name: Build once
        run: |
          set -euo pipefail
          mkdir -p build
          # Ad-hoc identity "-" needs no Apple account. It keeps entitlements such as the App Group.
          xcodebuild build-for-testing \
            -project iMusic.xcodeproj -scheme iMusic \
            -destination 'generic/platform=iOS Simulator' \
            -derivedDataPath build/DerivedData \
            -resultBundlePath build/Build.xcresult \
            ONLY_ACTIVE_ARCH=YES ARCHS=arm64 \
            CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= \
            COMPILER_INDEX_STORE_ENABLE=NO \
            | xcbeautify --renderer github-actions

      - name: Test on iPhone
        id: iphone
        env:
          UDID: ${{ steps.sims.outputs.iphone }}
        run: |
          set -euo pipefail
          only=(-only-testing:iMusicTests -only-testing:iMusicUITests/SmokeTests)
          if [[ "$SUITE" == full ]]; then only=(); fi
          xcodebuild test-without-building \
            -project iMusic.xcodeproj -scheme iMusic \
            -destination "platform=iOS Simulator,id=$UDID" \
            -derivedDataPath build/DerivedData \
            -resultBundlePath build/iPhone.xcresult \
            -parallel-testing-enabled NO \
            -test-timeouts-enabled YES -maximum-test-execution-time-allowance 180 \
            ${only[@]+"${only[@]}"} \
            | xcbeautify --renderer github-actions

      - name: Test on iPad
        # Runs even when the iPhone tests failed, so one run shows both results.
        if: ${{ !cancelled() && steps.iphone.outcome != 'skipped' }}
        env:
          UDID: ${{ steps.sims.outputs.ipad }}
        run: |
          set -euo pipefail
          only=(-only-testing:iMusicUITests/SmokeTests)
          if [[ "$SUITE" == full ]]; then only=(-only-testing:iMusicUITests); fi
          xcodebuild test-without-building \
            -project iMusic.xcodeproj -scheme iMusic \
            -destination "platform=iOS Simulator,id=$UDID" \
            -derivedDataPath build/DerivedData \
            -resultBundlePath build/iPad.xcresult \
            -parallel-testing-enabled NO \
            -test-timeouts-enabled YES -maximum-test-execution-time-allowance 180 \
            "${only[@]}" \
            | xcbeautify --renderer github-actions

      - name: Refuse an empty test run
        run: |
          set -euo pipefail
          for device in iPhone iPad; do
            n=$(xcrun xcresulttool get test-results summary --path "build/$device.xcresult" | jq '.passedTests')
            echo "$device: $n passed"
            (( n > 0 )) || { echo "::error::No test passed on $device. Check the -only-testing names."; exit 1; }
          done

      - name: Export screenshots
        if: failure()
        run: |
          for device in iPhone iPad; do
            [[ -d "build/$device.xcresult" ]] || continue
            xcrun xcresulttool export attachments --path "build/$device.xcresult" --output-path "build/screenshots/$device" || true
          done
          # An .xcresult is a folder with many files. One archive uploads faster.
          cd build && find . -maxdepth 1 -name '*.xcresult' -print0 | xargs -0 tar -czf xcresults.tar.gz || true

      - name: Upload results
        if: failure()
        uses: actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7.0.2
        with:
          name: test-results-${{ needs.changes.outputs.suite }}-${{ github.run_id }}-${{ github.run_attempt }}
          path: |
            build/xcresults.tar.gz
            build/screenshots/
          if-no-files-found: warn
          retention-days: 5

  gate:
    # The only check to mark as required. A skipped job counts as fine, a failed or cancelled one does not.
    name: ci-gate
    if: always()
    needs: [changes, core, app]
    runs-on: ubuntu-slim
    timeout-minutes: 5
    permissions: {}
    steps:
      - name: Check every job
        env:
          RESULTS: ${{ join(needs.*.result, ' ') }}
          CHANGES: ${{ needs.changes.result }}
        run: |
          echo "changes, core, app: $RESULTS"
          [[ "$CHANGES" == success ]] || exit 1
          for r in $RESULTS; do
            [[ "$r" == success || "$r" == skipped ]] || exit 1
          done
```

### What was tested and what was not

| Check | Result |
| --- | --- |
| YAML against the GitHub workflow schema from schemastore.org | Passed, 0 errors |
| Every shell step with `bash -n` | Passed |
| The path filter on real merge commits, 15 cases: documents, core, app, new folder, draft, push, nightly, Sunday, manual, first commit | All gave the right answer |
| The gate with success, skipped, failed and cancelled | Correct |
| The simulator picker with sample data | Correct |
| `swift test --parallel` on the current `Packages/iMusicCore`, Swift 6.3.2 | 59 tests passed |
| XcodeGen checksum | I downloaded release 2.49.1 once to compute it, then deleted it |
| The full workflow on GitHub | **Not run.** There is no remote repository yet |

Watch these on the first run:

- **Ad-hoc signing in the simulator.** `CODE_SIGN_IDENTITY=-` needs no Apple account. I expect it to keep the App Group, which `CODE_SIGNING_ALLOWED=NO` would drop. Unverified for this app.
- **Parallel testing is off on purpose.** Xcode 27.2 notes say [cloning a simulator on iOS 27.2 can fail](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_2-release-notes).
- **Downloading iOS 26.5.** The command is [documented by Apple](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components). Its time on a runner is unknown. The older `macos-26` runner has iOS 26.5 built in, but its Xcode 26.6 cannot compile code that uses iOS 27 APIs.
- **Names the workflow expects:** scheme `iMusic`, targets `iMusicTests` and `iMusicUITests`, and a class `SmokeTests`. The "Refuse an empty test run" step catches a wrong name when a device then runs no tests at all.
- **Merge by squash only.** The filter on `main` compares with one parent commit.
- The repository's `AGENTS.md` mentions `Scripts/test-app.sh`. Keep that script and this workflow on the same commands.

---

## 3. How each tool finds instructions and agents

### Summary

| | Claude Code | OpenAI Codex | Google Antigravity |
| --- | --- | --- | --- |
| Shared rules | `CLAUDE.md`. Reads `AGENTS.md` only when no `CLAUDE.md` exists, or when it is imported | `AGENTS.md` | `AGENTS.md` and `GEMINI.md` |
| Rules in subfolders | Loads them when it reads files there | Loads from the Git root down to the folder it starts in | **Never loads them below the folder you open** |
| Size limit | Not checked | 32 KiB in total by default | 24,000 bytes per file, 20,000 tokens in total |
| Extra rules | `.claude/rules/*.md` | Not needed | `.agents/rules/*.md` |
| Custom agents | `.claude/agents/*.md` | `.codex/agents/*.toml` | `.agents/agents/*.md` |
| Required fields | `name`, `description` | `name`, `description`, `developer_instructions` | `name`, `description` |
| Separate Git worktree | `isolation: worktree` in the agent file, or `claude --worktree` | "Worktree" in the desktop app | `branch` workspace mode, chosen when the agent is started |
| Sources | [agents](https://code.claude.com/docs/en/sub-agents), [memory](https://code.claude.com/docs/en/memory), [worktrees](https://code.claude.com/docs/en/worktrees) | [agents](https://learn.chatgpt.com/docs/agent-configuration/subagents), [AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md), [worktrees](https://learn.chatgpt.com/docs/environments/git-worktrees) | [agents](https://antigravity.google/docs/subagents), [rules](https://antigravity.google/docs/rules), [discovery](https://antigravity.google/docs/customization-discovery) |

**What follows from this:**

- Put every important rule in the **root** `AGENTS.md`. Antigravity ignores nested ones.
- Keep it under 24,000 bytes, the smallest of the limits above.
- Keep `CLAUDE.md` with the line `@AGENTS.md`. The one in the repository now is correct.
- Do not use `AGENTS.override.md`. Codex reads it *instead of* `AGENTS.md`, and Claude Code ignores it, so the tools would follow different rules.
- Codex skips the repository's `.codex/` settings until the [project is trusted](https://learn.chatgpt.com/docs/config-file/config-basic).

### `CLAUDE.md`

```markdown
# Claude Code

Follow the shared rules:

@AGENTS.md
```

### Claude Code: `.claude/agents/core-builder.md`

```markdown
---
name: core-builder
description: Implements one task from docs/TASKS.md in Packages/iMusicCore, with tests. Use for pure Swift logic.
tools: Read, Glob, Grep, Edit, Write, Bash
model: inherit
isolation: worktree
---

Do one task from docs/TASKS.md.

1. Write a failing test first.
2. Change only the files listed for the task.
3. Run `swift test --package-path Packages/iMusicCore` and report the exact result.
4. Say what you did not test. Never say the app builds unless you name a passing CI run.
```

The opening `---` must be the first line, or the file is ignored. Other optional fields in the official table: `disallowedTools`, `permissionMode`, `maxTurns`, `skills`, `mcpServers`, `hooks`, `memory`, `background`, `effort`, `color`, `initialPrompt`, `omitClaudeMd`, `experimental`. By default a worktree starts from the default branch, not from your current one.

### Claude Code: `.claude/agents/reviewer.md`

```markdown
---
name: reviewer
description: Reviews a pull request written by Codex or Antigravity. Use before every merge. Never reviews Claude's own work.
tools: Read, Glob, Grep, Bash
model: inherit
---

Review the diff against main. Do not edit files.
Look for data races, lost user data, broken queue rules, missing tests, and files outside the task.
Report each finding with file, line, what goes wrong, and how to reproduce it.
```

`Bash` can still change files. The instruction is not a lock.

### Codex: `.codex/agents/reviewer.toml`

```toml
name = "reviewer"
description = "Reviews a pull request written by Claude Code or Antigravity. Use before every merge. Never reviews Codex's own work."
developer_instructions = """
Review the diff against main. Do not edit files.
Look for data races, lost user data, broken queue rules, missing tests, and files outside the task.
Report each finding with file, line, what goes wrong, and how to reproduce it.
"""
```

### Codex: `.codex/agents/core-builder.toml`

```toml
name = "core_builder"
description = "Implements one task from docs/TASKS.md in Packages/iMusicCore, with tests."
model_reasoning_effort = "high"
developer_instructions = """
Do one task from docs/TASKS.md.
Write a failing test first. Change only the files listed for the task.
Run `swift test --package-path Packages/iMusicCore` and report the exact result.
Say what you did not test. Never say the app builds unless you name a passing CI run.
"""
```

Optional: `model`, `model_reasoning_effort`, `model_reasoning_summary`, `model_verbosity`, some `features.*` switches and `skills.config`. **`sandbox_mode` and `approval_policy` have no effect in an agent file.** A Codex reviewer is read-only only when the main session is read-only.

### Codex: `.codex/config.toml`

```toml
[agents]
max_concurrent_threads_per_session = 4
```

### Codex review on GitHub

Codex can review pull requests automatically, or when someone comments `@codex review`. It reads a `## Code Review Rules` section in `AGENTS.md` and posts only the two highest levels, P0 and P1 ([source](https://learn.chatgpt.com/docs/third-party/github)). Add this to the root `AGENTS.md`:

```markdown
## Code Review Rules

- Flag any code that can change, move or delete a user's original music file.
- Flag SwiftData objects that cross an actor. Pass a `UUID` or a plain value instead.
- Flag a deleted, skipped or weakened test.
```

### Antigravity: `.agents/agents/reviewer.md`

```markdown
---
name: reviewer
description: Reviews a pull request written by Claude Code or Codex. Use before every merge. Never reviews Antigravity's own work.
tools:
  - read_file
  - run_command
  - send_message
subagent: true
mainAgent: false
model: pro
commandExecutionPolicy: sandbox
---

# System Prompt

Review the diff against main. Do not edit files.
Look for data races, lost user data, broken queue rules, missing tests, and files outside the task.
Report each finding with file, line, what goes wrong, and how to reproduce it.
```

A wrong name under `tools` can make the agent hang, which Google lists as a known issue. Google's own pages disagree on names: the documentation uses `read_file` and `edit_file`, while the [August 2026 announcement](https://antigravity.google/blog/introducing-custom-agents/) uses `view_file` and `replace_file_content`. I used only names from the documentation's own example. For a builder, leave `tools` out to get the default set.

### Antigravity: `.agents/agents/core-builder.md`

```markdown
---
name: core-builder
description: Implements one task from docs/TASKS.md in Packages/iMusicCore, with tests.
subagent: true
mainAgent: true
model: inherit
commandExecutionPolicy: sandbox
---

# System Prompt

Do one task from docs/TASKS.md.

1. Write a failing test first.
2. Change only the files listed for the task.
3. Run `swift test --package-path Packages/iMusicCore` and report the exact result.
4. Say what you did not test. Never say the app builds unless you name a passing CI run.
```

Other optional fields: `excludeDefaultComponents`, `mcpServers`, `skills`, `plugins`, `rules`, `agents`, `hooks`.

### Antigravity: `.agents/rules/swift.md`

```markdown
---
trigger: glob
globs: "*.swift"
description: "Swift rules for iMusic."
---

# Swift rules

- Swift 6 language mode. Fix data races, do not silence them.
- SwiftData objects stay inside the actor that fetched them.
- Logic that can be pure goes in Packages/iMusicCore, with tests.
```

| Field | Needed |
| --- | --- |
| `trigger` | Always: `always_on`, `model_decision`, `glob` or `manual` |
| `description` | Required for `model_decision` |
| `globs` | Required for `glob` |

A rule file without this header, or with a misspelled trigger, is **dropped without a warning**. Only files directly inside `rules/` are read. Antigravity's older "workflows" are [deprecated in favor of skills](https://antigravity.google/docs/llms.txt), so do not build on them.

### Is there a tool called "QAI"?

**One exists, but it does not fit this job.** [`qai-cli`](https://pypi.org/project/qai-cli/) is a small offline coding agent with the command `qai`. It runs a 1.5-billion-parameter model on a laptop, is marked alpha, and has one release, 0.1.0 from 2026-09-29. I would not give it iMusic work. I found no major AI coding product with that name.

"qai" could also mean QA with AI, or be a slip for a similar name such as Qodo, Qoder or Qwen Code. If it meant Amazon Q, its [IDE plugins are reported to end on 2027-04-30](https://javisreview.com/review/amazon-q-developer-review-2026/) in favor of Kiro (secondary source). **Ask the owner.** Until then, treat "qai" as the QA role that Codex and Antigravity fill.

---

## 4. Rules for parallel AI workers

### What GitHub can enforce

| Plan | Protected `main` on a private repository | Required code owners | Approval button before a release job |
| --- | --- | --- | --- |
| Free, private | **No** | **No** | No |
| Pro or Team, private | Yes | Yes | No, but secrets can be limited to one branch |
| Any plan, **public** | Yes | Yes | Yes, and Mac minutes are free |

Sources: [protected branches](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches), [code owners](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-code-owners), [environments](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments). Team costs [$4 per user a month](https://github.com/pricing). I did not confirm the price of Pro.

**My recommendation:** use a public repository if the owner accepts that anyone can read the code. Otherwise choose Pro or Team. Do not run several AI tools on a private Free repository, where any of them could push to `main`.

**One account is a trap.** GitHub says [authors cannot approve their own pull requests](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/reviewing-changes-in-pull-requests/approving-a-pull-request-with-required-reviews). If every AI tool opens pull requests as the owner, the owner's approval cannot count. Let the tools open them through their GitHub apps or a separate bot account, which the owner creates.

### Branches and files

1. One task, one branch, one worktree, one tool. Names such as `slice-b/queue-restore`. Git allows a branch in only one worktree at a time.
2. Claim the task in `docs/TASKS.md` before starting: owner tool, branch, exact files, status.
3. **Never commit the `.xcodeproj`.** XcodeGen creates it. This removes the most common conflict in parallel iOS work.
4. List folders in `project.yml`, not files, so a new Swift file needs no change there.
5. Keep pull requests small, about 400 changed lines. Merge often and update from `main` before asking for review.
6. Shared contracts change alone, in a pull request with nothing else, and merge before the work that needs them.

| Area | Who may change it | Parallel? |
| --- | --- | --- |
| `Packages/iMusicCore`, one subfolder per task | Any tool that claimed it | Yes |
| `Features/<one folder>` | One tool per folder | Yes |
| `Core/Audio` | One tool at a time | No |
| `Core/Persistence`, schema and migrations | One tool at a time | No |
| `DesignSystem` | One tool at a time | No, others depend on it |
| `project.yml`, `Info.plist`, entitlements, `.github`, `AGENTS.md`, `docs/PLAN.md` | Lead session, with the owner's approval | No |

### Review by another tool

| Written by | Reviewed by | How |
| --- | --- | --- |
| Claude Code | Codex | Automatic review on GitHub |
| Codex | Claude Code | `reviewer` agent or [`/code-review`](https://code.claude.com/docs/en/code-review), which works on every plan |
| Antigravity | Claude Code or Codex | Either of the above |

The automatic Claude review on GitHub needs a Team or Enterprise plan. The author fixes the findings. The reviewer never pushes to the author's branch.

### Merge gates

- [ ] `ci-gate` is green on the latest commit
- [ ] The branch is up to date with `main`
- [ ] A different tool reviewed the latest commit, and every serious finding is fixed or answered
- [ ] No test was removed, skipped or weakened
- [ ] Only the files named in the task changed
- [ ] A screen change shows its CI screenshot next to the Figma frame
- [ ] The description says what was **not** tested

Use squash merge only, and block force pushes. Merge queues are not available for private repositories below Enterprise, so merge one at a time.

### Always the owner's decision

| Topic | Examples |
| --- | --- |
| Signing | Certificates, profiles, App IDs, App Groups, CarPlay permission |
| App Store | App record, name, price, metadata, TestFlight testers, submission |
| Spending | GitHub plan or budget, larger runners, paid tools, developer membership |
| Secrets | Creating, reading or moving a key. Never in chat, code, logs or an AI tool's environment |
| Product | Plan contracts, design changes, third-party packages, privacy text |
| Irreversible | Force push, deleting branches or releases, making the repository public |

Set an Actions budget with "stop usage" on. Do not give AI tools a GitHub token that can change workflows or settings. Antigravity's [remote agents run without asking by default](https://antigravity.google/docs/permissions), so change that before use.

### Suggested `.github/CODEOWNERS`

Replace `OWNER` with the owner's GitHub name.

```text
/.github/               @OWNER
/project.yml            @OWNER
/AGENTS.md              @OWNER
/CLAUDE.md              @OWNER
/docs/PLAN.md           @OWNER
**/*.entitlements       @OWNER
**/Info.plist           @OWNER
**/PrivacyInfo.xcprivacy @OWNER
```

---

## 5. Release checklist gaps

### Privacy manifest

Apple requires a manifest in **each bundle** whose code uses [these APIs](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api). The app, the widgets and the Share Sheet each need their own check. The plan lists file dates and settings only.

| API group | When iMusic needs it | [Reason code](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype) |
| --- | --- | --- |
| File timestamps | The scanner reads dates in linked folders | `3B52.1` |
| File timestamps | Dates of files stored inside iMusic or the App Group | `C617.1` |
| File timestamps | Only if a file date is shown to the user | `DDA9.1` |
| User defaults | The app's own settings | `CA92.1` |
| User defaults | Settings shared with the widgets | `1C8F.1` |
| Disk space | Checking free space before an import (screen 60) | `E174.1` |
| Disk space | Only if free space is shown in Settings | `85F4.1` |
| System boot time | Only if code calls `mach_absolute_time` or `systemUptime`, which audio code often does | `35F9.1`, or `8FFB.1` for absolute event times |

Starting file for the app. Remove any group the final code does not use:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>NSPrivacyTracking</key><false/>
  <key>NSPrivacyTrackingDomains</key><array/>
  <key>NSPrivacyCollectedDataTypes</key><array/>
  <key>NSPrivacyAccessedAPITypes</key>
  <array>
    <dict>
      <key>NSPrivacyAccessedAPIType</key><string>NSPrivacyAccessedAPICategoryFileTimestamp</string>
      <key>NSPrivacyAccessedAPITypeReasons</key>
      <array><string>3B52.1</string><string>C617.1</string></array>
    </dict>
    <dict>
      <key>NSPrivacyAccessedAPIType</key><string>NSPrivacyAccessedAPICategoryUserDefaults</string>
      <key>NSPrivacyAccessedAPITypeReasons</key>
      <array><string>CA92.1</string><string>1C8F.1</string></array>
    </dict>
    <dict>
      <key>NSPrivacyAccessedAPIType</key><string>NSPrivacyAccessedAPICategoryDiskSpace</string>
      <key>NSPrivacyAccessedAPITypeReasons</key>
      <array><string>E174.1</string></array>
    </dict>
  </array>
</dict>
</plist>
```

Add a Linux CI check later that searches the code for these API names and compares them with the manifest.

### App Review risks

Rules are from the [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) unless another link is given.

| Risk | Rule | What to do |
| --- | --- | --- |
| Design too close to Apple Music | 5.2.5 | Keep the violet accent and the waveform player. Avoid Apple Music's icon style and exact layouts |
| The reviewer has no songs | Before You Submit | Attach sample files you own and step-by-step notes. An empty library can look like a broken app |
| Saving songs from other services | 5.2.3 | Say clearly that iMusic plays files the user already has. Add no download feature |
| Music access text | 4.5.2(iii) | If the app reads playlists or favorites from Apple's Music app, the permission text must say so. The planned text mentions only songs |
| Cover art in store screenshots | 4.5.2(ii), 2.3.9 | Use your own fictional albums |
| Privacy policy | 5.1.1(i) | Needs a link in App Store Connect **and** in the app |
| Background modes | 2.5.4 | Use `audio` only while playing. Remove `processing` if the scan task does not ship |

### Missing from the plan

- [ ] `ITSAppUsesNonExemptEncryption` in `Info.plist`. Without it, [every upload asks the encryption questions](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption). The plan uses SHA-256 only to compare files. The owner confirms the answer
- [ ] App privacy answers in App Store Connect
- [ ] The [age rating questions](https://developer.apple.com/app-store/submitting/)
- [ ] The [EU trader declaration](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements), required even without EU sales. A trader's address, phone number and email are shown publicly in the EU
- [ ] A support page and contact
- [ ] Version and build numbers that CI raises by itself
- [ ] Crash follow-up after release
- [ ] Apple's [iOS 27 SDK rule from April 2027](https://developer.apple.com/app-store/submitting/). The plan already meets it

### TestFlight without a Mac

**It works in principle, and others do it.** I could not test it, because it needs a paid membership and the owner's key. The owner does steps 1 to 4 in a browser:

1. Join the Apple Developer Program.
2. Create three App IDs (app, widgets, Share Sheet) and the App Group, and turn the group on for all three. In one project, [cloud signing failed until this was done by hand](https://github.com/JasonGitHub/Clasify-alpha/pull/816).
3. [Create the app record](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app). Apple requires it before the first upload.
4. Create a [team API key](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api). The private file can be downloaded **only once**. The owner saves it as a GitHub secret. It never goes into chat.

**Which role for the key?** `xcodebuild` [accepts an App Store Connect API key](https://developer.apple.com/documentation/xcode-release-notes/xcode-13-release-notes). Those notes limit cloud signing to the Admin role. Apple's [newer page](https://developer.apple.com/help/account/certificates/cloud-managed-certificates) says Developers can be allowed too. Projects that use this route report needing **Admin**. An Admin key is powerful, so limit it to one release environment and the `main` branch. The alternative is a distribution certificate stored as a secret with a lower-role key, which is more work to renew.

**The order matters, because iMusic uses an App Group:**

| Approach | Result |
| --- | --- |
| Automatic signing at archive | Fails when the team has [no registered device](https://github.com/changelog-app/changelog/pull/209) |
| Archive with no signing, then export | Builds, but the [App Group is lost](https://github.com/super-productivity/super-productivity/pull/10893) |
| Ad-hoc signing through build settings | Rejected on [iOS 26.2](https://github.com/super-productivity/super-productivity/pull/10893) and [iOS 27](https://github.com/iRedlof/hearth-ios/pull/21) SDKs in some projects |
| **Archive unsigned, sign ad hoc with `codesign`, export, check** | The same [Super Productivity change](https://github.com/super-productivity/super-productivity/pull/10893) reports a real export that kept the group, using a stored certificate |

These are other projects' reports, not Apple documentation. A sketch of the release step, **not run**:

```bash
set -euo pipefail
APP=build/iMusic.xcarchive/Products/Applications/iMusic.app

# 1. Archive. No Apple account is used here.
xcodebuild archive -project iMusic.xcodeproj -scheme iMusic \
  -destination 'generic/platform=iOS' -archivePath build/iMusic.xcarchive \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER" \
  CODE_SIGNING_ALLOWED=NO

# 2. Write the entitlements into the archive: extensions first, then the app.
codesign --force --sign - --entitlements iMusicWidgets/iMusicWidgets.entitlements "$APP/PlugIns/iMusicWidgets.appex"
codesign --force --sign - --entitlements iMusicShare/iMusicShare.entitlements "$APP/PlugIns/iMusicShare.appex"
codesign --force --sign - --entitlements App/iMusic.entitlements "$APP"

# 3. Apple signs for distribution. ExportOptions.plist: method app-store-connect,
#    signingStyle automatic, teamID, destination export.
xcodebuild -exportArchive -archivePath build/iMusic.xcarchive \
  -exportOptionsPlist ExportOptions.plist -exportPath build/ipa \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$KEY_PATH" -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER_ID"

# 4. Stop if the App Group is missing from any part.
unzip -q build/ipa/iMusic.ipa -d build/check
for b in build/check/Payload/iMusic.app build/check/Payload/iMusic.app/PlugIns/*.appex; do
  codesign -d --entitlements - --xml "$b" | grep -q "$APP_GROUP" || { echo "App Group missing: $b"; exit 1; }
done
```

Upload last, with `altool` or Transporter, which [Apple supports](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds). Run this only by hand, from `main`, in its own workflow. Delete the key file at the end, even after a failure.

**TestFlight limits:** [builds last 90 days](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview), up to 100 internal testers from the team and 10,000 external ones. The first external build goes to App Review. Start with the owner as the only internal tester.

CarPlay permission must be added to the App ID before its entitlement is used. Keep it out of the project until Apple grants it, or signing will fail (unverified).

---

## 6. Changes to make in the plan

| Plan line | Change |
| --- | --- |
| 17 to 24 | The app is built on GitHub and tested through TestFlight. A Mac is optional, needed only for CarPlay Simulator and live debugging |
| 69 to 117 | Add `Packages/iMusicCore`, `project.yml`, `.github` and `iMusicUITests`. Move `PlayQueue`, `ScanDiff`, `DuplicateMatcher` and `StationBuilder` to the package, where they already are |
| 371 to 413 | Split "Check in Xcode" into "CI proves" and "Owner checks on an iPhone" |
| 375 to 378 | Slice a starts with CI, the final bundle ID and the privacy manifest |
| 382 | The engine test needs a TestFlight build, because Music app songs do not exist in the simulator. **Apple membership and signing are therefore needed at the start of slice b, not in slice e** |
| 397 | No iPhone SE is preinstalled on the runner. Create that simulator in the nightly job if the type is available, or test the smallest listed model |
| 413 | CarPlay Simulator needs a Mac and a connected iPhone |
| 429 | Four API groups, one manifest per target |
| New | iPhone Duo: support it, or accept the system's default behavior |

## Not verified

- The workflow on a real GitHub runner, and every duration in the cost estimate
- Ad-hoc simulator signing and the TestFlight steps for this app
- The current price of GitHub Pro
- Antigravity's exact edit tool names, because Google's pages disagree

## For the record

- Version and price facts can change. Recheck the runner image and prices before slice b.
