# iMusic

A native iPhone and iPad player for music files you already own. Working title: the public name is not chosen yet.

- Plan: `docs/PLAN.md`
- Tasks: `docs/TASKS.md`
- Rules for every AI worker: `AGENTS.md`
- Full specialist reviews: `docs/reviews`

## State

| Part | State |
| --- | --- |
| `Packages/iMusicCore` | Done, 75 tests pass |
| Slice a app code | Written and type-checked. Never compiled by Xcode |
| `.github/workflows/ci.yml` | Written. Never run |

## Check it

```bash
swift test --package-path Packages/iMusicCore   # any machine with Swift 6.2 or later
Scripts/typecheck.sh                            # Linux, no Mac needed
Scripts/test-app.sh                             # Mac with Xcode 27.3 and XcodeGen
```

## Put other AI tools to work

Each tool reads `AGENTS.md` and its own role files. Sign in to each with your own account first.

```bash
codex exec "Read AGENTS.md. Take task A5 from docs/TASKS.md with the core_builder agent."
agy -p "Read AGENTS.md. Take task B3 from docs/TASKS.md with the app-builder agent."
```

Give each tool a different task, and let another tool review the result. Task B3 can start only after gate 0 is green.
