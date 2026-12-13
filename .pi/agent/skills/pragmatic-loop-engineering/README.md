# pragmatic-loop-engineering

A skill that runs one deliverable through a loop that only ends when a human signs off. The
interesting part is not the automation — it is that a different model, in a different process,
has to be convinced, and that the tests have to prove they can fail.

## Why it exists

An implementation agent grades its own homework, so "done" means nothing. Two corrections make
it mean something:

1. **The reviewer is not the implementer.** Separate `pi` process, different model, fresh
   context, and only the spec and the diffs as input — never the implementer's reasoning.
2. **Evidence is not reviewed by agents.** Agents judge code and tests; the artifacts are for the
   human, at the end. That makes the test suite the loop's only source of truth about behavior,
   which is why the reviewer's first duty is asking whether the tests can be trusted.

## The loop

```
spec (Plannotator)  →  harness self-test  →  failing tests  →  implement  →  commit
     ↑                                                                      ↓
  human gate                                              review ⇄ fix  (round budget, default 1)
                                                            ↓
                                        evidence from the final commit → sign-off (Plannotator)
```

Nothing is pushed before sign-off. One commit exists from the first implementation round and
every fix **amends** it, so the branch never accumulates a pile of "address review" commits.

## Use it

```bash
scripts/init.sh                      # scaffold .pi/pragmatic-loop-engineering/ in the repo
# stage 1: roles/specifier.md — investigate, then ask until nothing is vague
scripts/spec-lint.sh <slug>          # refuses the review while anything is unresolved
$EDITOR .pi/pragmatic-loop-engineering/specs/<slug>.md    # from templates/spec.md
scripts/discover-tests.sh            # what runs the suite here
scripts/selftest-harness.sh          # prove the harness can go red
scripts/proposal.sh <slug>           # render the spec as an OpenSpec-style proposal
scripts/spec-review.sh .pi/pragmatic-loop-engineering/specs/<slug>.md \
  --present .pi/pragmatic-loop-engineering/specs/<slug>.proposal.md        # human approves, in Plannotator
scripts/loop.sh <slug> --max-rounds 1  # the loop; the round budget is a decision, not a default
```

Stage 1 shows an **OpenSpec-shaped proposal** (`## Why`, `## What Changes`, `## Capabilities`,
`## Impact`, `### Requirement:` → `#### Scenario:` WHEN/THEN, `## Tasks`), generated mechanically
from the spec so the two cannot drift: one scenario per DoD row, its claim as the WHEN and what
the artifact must show as the THEN. The spec stays the machine-readable truth — rows, artifacts,
severity contract — and the proposal is the readable form a human can actually approve.

Stage 10 is a Plannotator gate too: `signoff.sh <slug> --present`, or let `loop.sh` open it and
block until you decide. Every artifact on that page is a clickable hyperlink: the page is read in a
browser, so it cannot use `file:///`, and `scripts/serve-artifacts.sh` serves the repo read-only over
HTTP instead (`PL_LINK_MODE=file` opts back out).

**tmux is required.** Every stage runs as its own `pi` process in its own tmux window inside a
session called `pl-<slug>`, so you can watch the reviewer work and attach when a verdict looks
wrong. If tmux is missing, `loop.sh` stops and says so — there is no fallback runner, by design.

You can watch a stage think, call tools and write — each stage streams its text, thinking and
tool activity into its tmux pane, and keeps the same log plus a clean answer file:

```
logs/<label>.log          live stream (what the pane shows)
logs/<label>.answer.md    that stage's final answer
state/<label>.exit        the exit code the loop actually trusts
```

```bash
tmux attach -t pl-<slug>                            # live; one window per running stage
scripts/status.sh <slug>                           # one-screen summary
tmux capture-pane -pt pl-<slug>:review-1 -S -200    # read a stage without attaching
pi --session-dir .pi/pragmatic-loop-engineering/state/sessions -r   # reopen any agent's own session
```

Finished stages close their window (no dead panes to scroll past); the tmux session itself is
closed when the loop ends. `--keep-session` leaves it up.

Then approve `.pi/pragmatic-loop-engineering/signoff.md` through Plannotator — that gate, not a
reply in chat, is the merge decision.

**The round budget is asked once at the start of every run, default 1.** `--max-rounds n` means n
fix rounds, so the default run is one review, at most one fix, one re-review. `maxRounds` in the
config sets what gets offered; it is never assumed silently.

## Files

| path | what it is |
|---|---|
| `SKILL.md` | the contract the agent loads: stages, refusals, severity, what to check |
| `scripts/prose-lint.sh` | the words gate: filler fails, vague quantities fail in a requirement or a finding |
| `roles/specifier.md` | stage 1: investigate, then interrogate the task until nothing is vague |
| `roles/reviewer{,-defect,-test-integrity}.md` | shared review rules, then the two parallel passes |
| `roles/*.md` | the four role prompts; implementer/reviewer/fixer each run as their own `pi` process |
| `templates/spec.md` | the spec: DoD table, evidence plan, severity, round log |
| `templates/repo-layout.md` | the uniform per-repo tree and the `run.sh` contract |
| `templates/evidence/` | Playwright / curl / psql capture skeletons |
| `extensions/stream-output.ts` | vendored: streams text/thinking/tools to stderr, so `-p` can be watched |
| `templates/findings.json` | JSON schema for reviewer output |
| `scripts/` | `init`, `spec-lint`, `proposal`, `spec-review`, `discover-tests`, `selftest-harness`, `loop`, `run-stage`, `preflight`, `merge-findings`, `status`, `taint`, `capture-evidence`, `base-proof`, `nitpicks`, `signoff`, `config` |
| `fixtures/gamed/` | a deliberately gamed test suite, used by `reviewer-selftest.sh` |

`~/.config/pragmatic-loop-engineering/config.json` holds `reviewerModel` and
`implementerModel`. They must differ; the loop refuses to start otherwise.

## Configuration

`~/.config/pragmatic-loop-engineering/config.json`:

| key | meaning |
|---|---|
| `reviewerModel` | `provider/model` the two reviewers run as; must differ from the implementer |
| `implementerModel` | `provider/model` the implementer and the fixer run as |
| `maxRounds` | the fix-round budget offered at the start of a run (default 1) |

Per stage the thinking level is fixed by `loop.sh`: implementer `medium`, reviewer `high`, fixer
`medium`. Stage startup runs with `--no-extensions` plus only the vendored `stream-output`
extension, which is both faster and a smaller tool surface for an agent that is meant to review.

## The checks that make it real

| check | catches |
|---|---|
| `spec-lint.sh` | a spec with an open question, an unowned edge case, an artifact-less claim |
| `prose-lint.sh` | filler ("robust", "leverage") or vague quantities ("various", "etc.") in a spec, a proposal, or a reviewer's findings |
| `preflight.sh` | a round where the tests or the evidence are already red — skipped, not reviewed |
| failing-first proof (`proof/<row>.txt`) | a test that never failed is a wish |
| harness self-test (`proof/harness.txt`) | a runner that cannot report red |
| base-commit proof (`proof/base-proof.txt`) | a "new" row that already passed before the work |
| taint check | a reviewer that edits what it is judging |
| amend-in-place | a commit pile that hides the actual change |
| `reviewer-selftest.sh` | a review pipeline that passes a gamed suite |

## Self-tests

```bash
scripts/reviewer-selftest.sh     # the make-or-break one: does it catch a gamed suite?
scripts/discover-tests.sh        # try it in any repo
scripts/selftest-harness.sh      # try it in any repo with tests
```

`reviewer-selftest.sh` builds a throwaway repo where the implementation is absent and the tests
are weakened, skipped, tautological and assertion-free. It fails unless the reviewer reports
test-integrity blockers, marks the uncovered DoD row uncovered, and invents no findings whose
locations do not exist.
