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
  human gate                                              review ⇄ fix  (max 3 rounds)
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
scripts/spec-review.sh .pi/pragmatic-loop-engineering/specs/<slug>.md   # human approves the spec
scripts/loop.sh <slug>               # the loop
```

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

Then read `.pi/pragmatic-loop-engineering/signoff.md` — or approve it through Plannotator, which is the merge
decision.

## Files

| path | what it is |
|---|---|
| `SKILL.md` | the contract the agent loads: stages, refusals, severity, what to check |
| `roles/specifier.md` | stage 1: investigate, then interrogate the task until nothing is vague |
| `roles/reviewer{,-defect,-test-integrity}.md` | shared review rules, then the two parallel passes |
| `roles/*.md` | the four role prompts; implementer/reviewer/fixer each run as their own `pi` process |
| `templates/spec.md` | the spec: DoD table, evidence plan, severity, round log |
| `templates/repo-layout.md` | the uniform per-repo tree and the `run.sh` contract |
| `templates/evidence/` | Playwright / curl / psql capture skeletons |
| `extensions/stream-output.ts` | vendored: streams text/thinking/tools to stderr, so `-p` can be watched |
| `templates/findings.json` | JSON schema for reviewer output |
| `scripts/` | `init`, `spec-lint`, `spec-review`, `discover-tests`, `selftest-harness`, `loop`, `run-stage`, `preflight`, `merge-findings`, `status`, `taint`, `capture-evidence`, `base-proof`, `nitpicks`, `signoff`, `config` |
| `fixtures/gamed/` | a deliberately gamed test suite, used by `reviewer-selftest.sh` |

`~/.config/pragmatic-loop-engineering/config.json` holds `reviewerModel` and
`implementerModel`. They must differ; the loop refuses to start otherwise.

## The checks that make it real

| check | catches |
|---|---|
| `spec-lint.sh` | a spec with an open question, an unowned edge case, an artifact-less claim |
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
