---
name: pragmatic-loop-engineering
description: Run one deliverable through spec → failing tests → implement → strict review by a different model in a separate process → fix → evidence → human sign-off. Use when the user wants a task finished to a concrete definition of done, wants an independent adversarial review loop rather than ad-hoc prompting, or says "run the loop", "pragmatic loop", "done loop".
---

# pragmatic-loop-engineering

One deliverable. One commit, amended in place. A different model, in a different process,
between the work and the word "done". Evidence for the human, at the end. Nothing merges on
an agent's word.

Read `README.md` next to this file only if you are implementing or debugging the skill itself.
Otherwise work from this file.

## Hard rules — refuse, do not improvise

Stop and tell the human if any of these is true:

1. No spec with DoD rows (`templates/spec.md`) → no code.
2. **`spec-lint.sh` not passing → do not present the spec.** An unresolved open question, an
   unowned edge case, an assumption with no confidence, a leftover placeholder — all of them mean
   stage 1 is not finished.
3. A DoD row with no artifact is not a DoD row.
4. No evidence plan, or a row whose harness does not exist → no code.
5. A bootstrapped harness that never produced a red result → no loop.
6. `~/.config/pragmatic-loop-engineering/config.json` has no `reviewerModel` → no review.
7. A round cannot exit while a `blocker` or `major` is open — and a green preflight is not a
   review: the mechanical gate only buys the right to skip a review, never the right to skip it
   for a round that passed it.
8. The fixer never sees a `nit`.
9. A test that never failed before the code existed is unproven — say so, don't count it.
10. Nothing is pushed or merged before the human signs off.
11. Never a second commit: fix rounds `git commit --amend`.
12. Never assume the round budget. **Ask** (default 1), then pass `--max-rounds <n>`. A run that
    silently gets three rounds is a run where the human lost the cheapest decision they had.
13. Every artifact a human reads follows **Words** above. Filler is a defect, not a style.

## Words

One standard, every stage, every artifact a human reads: the spec, the proposal, the findings,
the fix notes, the commit message, the sign-off page, and your replies in chat.

- One idea per sentence. If it needs a semicolon, it is two sentences.
- Concrete nouns, real numbers. "rejects an empty password with 400" beats "handles invalid
  input gracefully".
- No filler: comprehensive, robust, seamless, leverage, various, appropriate, as needed, etc.
- No hedging in a claim. "seems", "might", "possibly" are how a reviewer avoids being wrong.
- No preamble, no praise, no apology, no restating the question. Say the thing, then stop.

`scripts/prose-lint.sh` is the mechanical half of this: `spec-lint` runs it on the spec, the
proposal renderer runs it on the proposal, and the loop reports it on findings. The rest is on you.

## Pipeline

| # | Stage | Who | Artifact |
|---|-------|-----|----------|
| 1 | Spec: investigate, interrogate the task until nothing is vague, then DoD + evidence plan. Linted, rendered as an OpenSpec-style proposal, and presented in Plannotator. | human + agent | `.pi/pragmatic-loop-engineering/specs/<slug>.md` → `<slug>.proposal.md` |
| 2 | Bootstrap a test harness if the repo has none, prove it can go red | agent | `.pi/pragmatic-loop-engineering/proof/harness.txt` |
| 3 | Write tests that fail without the work, record each failure | agent | `.pi/pragmatic-loop-engineering/proof/<row>.txt` |
| 4 | Implement until those tests pass | agent | working tree |
| 5 | First commit | agent | one commit on `loop/<slug>` |
| 6 | Strict review — two passes in parallel: defects, and test integrity | separate `pi` processes, different model | `.pi/pragmatic-loop-engineering/findings/<n>.json` |
| 7 | Fix blockers + majors, then `git commit --amend` | agent | amended commit |
| 8 | Repeat 6–7, up to the round budget (default 1, asked at the start) | — | `.pi/pragmatic-loop-engineering/findings/` |
| 9 | Capture evidence from the final commit | script | `.pi/pragmatic-loop-engineering/runs/<sha>/` |
| 10 | Human checks evidence, reads nitpicks, signs off **in Plannotator** | human | `.pi/pragmatic-loop-engineering/signoff.md` → `signoff.decision.json` |
| 11 | Push / merge | human | — |

Stage 1 and stage 10 are Plannotator reviews. Chat is where refinement happens; Plannotator is
where it is decided.

## Runtime

Every stage is its own `pi` process in its own **tmux window**, inside one session named
`pl-<slug>`. That is the only runtime this skill has. `loop.sh` refuses to start if tmux is
missing and tells the human to install it. There is no fallback runner: a run you cannot watch is
not this loop.

```bash
tmux attach -t pl-<slug>                          # live, one window per stage
tmux capture-pane -pt pl-<slug>:review-1 -S -200   # dump a stage without attaching
scripts/status.sh <slug>                          # one-screen summary
pi --session-dir .pi/pragmatic-loop-engineering/state/sessions -r  # reopen an agent's own session afterwards
```

Each stage's exit code is written to `.pi/pragmatic-loop-engineering/state/<label>.exit`; the loop polls that
file rather than inferring completion from terminal state. tmux's job is placement and
visibility, not control flow.

Each round is two gates, in this order:

1. **preflight** — `scripts/preflight.sh` runs the test suite and the evidence harness. Red here
   means there is nothing to judge yet, so the round goes **straight to the fixer** and no review
   is spent on it. This is where most of the speed comes from: a review is for judgement, not for
   discovering that `npm test` is red.
2. **review** — two passes launched **in parallel** in two windows: `review-defect` and
   `review-tests`. They share `roles/reviewer.md` and differ in the pass file. `merge-findings.sh`
   combines them into `findings/<round>.json`, conservative about DoD coverage and recomputing
   counts rather than averaging.

Thinking level is per stage: implementer `medium`, reviewer `high`, fixer `medium`. Extensions are
disabled for every stage except the vendored `stream-output`, which saves startup and prompt
weight and keeps the tool surface small.

You can watch a stage work. Each stage runs through `scripts/run-stage.sh`, which splits three
things that are usually tangled:

| stream | where |
|---|---|
| live text, thinking, tool calls and tool results | `logs/<label>.log` — and the tmux pane, as it happens |
| the final answer | `logs/<label>.answer.md` |
| the exit code | `state/<label>.exit` |

The live stream comes from the vendored `extensions/stream-output.ts` (`--stream=all`); set
`PL_STREAM=message,tools` for a quieter pane, or `off`. When nothing is written for 15s the
wrapper prints `· still working — no output for Ns`, because a long provider call is otherwise
indistinguishable from a hang.

A stage window closes when its process exits, so attaching only ever shows work that is actually
running. A keeper window holds the session open between stages, and the session is **closed when
the loop ends** — pass `--keep-session` if you want to poke at it afterwards. To read a finished
stage, use its log or its kept pi session, not a dead pane.

## Stage notes

**0. Before anything: ask for the round budget.** One question, at the start, every run: *how many
fix rounds should I allow — default 1?* It is the cheapest decision the human makes and the most
expensive one to assume. Then `scripts/config.sh set maxRounds <n>` or pass `--max-rounds <n>`.
A `nit` is never a reason for another round, so one round is usually right.

**1. Spec — uncover everything, then present.** This is the highest-leverage stage in the loop:
a vague DoD row becomes three rounds of a reviewer arguing about intent. Follow
`roles/specifier.md` exactly. The order is not negotiable:

1. **Investigate before asking.** Read the code the task touches, existing tests, previous
   `specs/` + `findings/` + `signoff.md`, `discover-tests.sh`, the evidence harness, house rules,
   and recent history on those files. Never ask what the repo already answers.
2. **Ask in batched rounds, every question with a recommended default.** Work the checklist in
   `roles/specifier.md`: intent · scope · behaviour · data · interfaces · non-functional ·
   process. Every row, either answered by investigation or asked. "We'll see" becomes an
   `Assumption` with a confidence, never a silent guess.
3. **Write it** from `templates/spec.md`: requirements `R1…` each ending `→ D<n>` / `→ manual` /
   `→ out of scope`; DoD rows as *claim · kind · artifact · must show*; edge cases each ending
   `→ D<n>` or `→ out of scope`; assumptions with `confidence:`; **open questions empty**.
4. **Lint it:** `scripts/spec-lint.sh <slug>`. It is mechanical and it will find what you missed.
   Not ready → do not present.
5. **Render the proposal:** `scripts/proposal.sh <slug>`. It rewrites the spec into OpenSpec's
   shape — `## Why`, `## What Changes`, `## Capabilities`, `## Impact`, then
   `### Requirement:` → `#### Scenario:` with WHEN/THEN, then `## Tasks` — mechanically, so the two
   can never drift. One scenario per DoD row: claim is the WHEN, what the artifact must show is the
   THEN. A scenario that proves nothing means the row it came from is weak — fix the row.
6. **Present the proposal, not the spec:**
   `scripts/spec-review.sh specs/<slug>.md --present specs/<slug>.proposal.md --title "<title>"`.
   It lints the spec (which is where the gaps are) and puts the proposal in front of the human.
   Revise, re-render, re-present until approved. The decision is recorded next to the spec.

While they read, do nothing else: no tests, no implementation, no "getting ahead".

**Models.** `~/.config/pragmatic-loop-engineering/config.json`. If `reviewerModel` is unset or
null, ask the human once and write it back. Never start a review without it. The reviewer model
should differ from the implementer model.

**2. Harness.** Run `scripts/discover-tests.sh` in the repo. If it finds no test command, add the
standard runner for the stack — never invent one — then prove it red:
`scripts/selftest-harness.sh`. Its output goes to `.pi/pragmatic-loop-engineering/proof/harness.txt`. No proof
file, no loop.

**3. Failing tests.** For each DoD row, the protecting test must be written and *run* before the
implementation exists. Save the failing output to `.pi/pragmatic-loop-engineering/proof/<row>.txt`. A test that
passes on first run is not evidence — either it is tautological or the row was already true.

**4. Implement.** Make the tests green. Do not touch the spec.

**5. Commit.** One commit, message derived from the spec title. Everything after this amends it.

**6. Review.** Launch `roles/reviewer.md` in a **separate `pi` process** with a **different
model**, `--no-session`, and only these inputs: the spec, the two diffs, the proof files. Never
the implementer's conversation. Wrap the run in `scripts/taint.sh` — if the reviewer modified the
tree, the round is invalid; two tainted rounds in a row stops the loop and alerts the human.

**7. Fix.** Feed the fixer `blockers` and `majors` only (`scripts/nitpicks.sh --filter`).
Amend the commit. If the fixer believes a finding is wrong, it writes a note; the human
arbitrates at the end.

**8. Rounds.** Exit when a fresh review of the final state reports zero blockers and zero majors.
Up to `--max-rounds` (default 1, asked at the start). The same finding surviving two attempts
escalates immediately — retrying an unreproducible disagreement is not a strategy.

**9. Evidence.** `scripts/capture-evidence.sh <slug>` — creates `runs/<sha>/` fresh, runs the
repo's `.pi/pragmatic-loop-engineering/evidence/run.sh`, writes `status.tsv`. If a fix lands after capture, the
new SHA invalidates the directory; capture again.

**10. Sign-off — in Plannotator, explicitly.** `scripts/signoff.sh <slug> --present` renders
`.pi/pragmatic-loop-engineering/signoff.md` and opens it as a Plannotator gate
(`signoff.decision.json`). `loop.sh` does this for you and blocks until the human decides;
`--no-signoff` renders without opening it. A "looks good" in chat is not a sign-off.

The page lists each DoD row with its artifact, the failing-first proof, the base-commit proof, the
round history, the final SHA, and the deduped nitpicks. Every path on it is a hyperlink you can
click: a browser refuses to follow a `file:///` link from a page it loaded over http, so
`signoff.sh` serves the repo read-only on 127.0.0.1 (and maps it onto the tailnet when tailscale is
present) with `scripts/serve-artifacts.sh`, then points the links at that copy. Set
`PL_LINK_MODE=file` to keep plain `file://` paths for an editor.

## Diffs the reviewer gets

There is one commit, amended each round, so history says nothing. Build the two views from the
working tree against the base commit in the spec:

```bash
git diff "$BASE" -- <test paths>   > .pi/pragmatic-loop-engineering/diff/tests.diff
git diff "$BASE" -- . ':(exclude)<test paths>' > .pi/pragmatic-loop-engineering/diff/impl.diff
```

Any hunk in `tests.diff` that removes an assertion, deletes a case, adds `.skip`/`.only`, raises
a timeout, or regenerates a snapshot is a **flagged event**, not a judgment call.

## Severity

Defined in the spec at stage 1, never by the reviewer:

- **blocker** — a DoD row unmet; a test-integrity break; data loss; security; broken build
- **major** — wrong behavior the DoD doesn't forbid; new logic untested; unhandled error path
- **nit** — naming, style, wording, formatting

Free-form severity makes "nothing left to address" meaningless.

## Test integrity — the reason this exists

The agents judge code and tests. Tests are therefore the only source of truth about behavior,
so the reviewer's first duty is **"can I trust these tests"**, not "is this code nice".

For each DoD row, the reviewer must name the test that protects it and describe its failure.
Then hunt: weakened assertion · deleted assertion · removed/renamed/skipped test · assertion on
a mock instead of behavior · expected value computed by the code under test · unit under test
mocked out · snapshot regenerated to match output · fixture edited to match buggy output ·
timeout or retry raised to hide a flake · test that asserts nothing · test at the wrong layer.

## Layout

`roles/specifier.md` is stage 1 and is the one role that is not launched by `loop.sh` — you run
it by hand, because it is a conversation with the human. Skill files are relative to this directory. Per repo, everything lives under `.pi/pragmatic-loop-engineering/`
(see `templates/repo-layout.md`); a new run reads `.pi/pragmatic-loop-engineering/evidence/` first and extends
the existing harness rather than writing a second one.
