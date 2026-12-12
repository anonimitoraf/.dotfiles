# pragmatic-loop-engineering — high-level flow

One deliverable. One commit, amended in place. A different model reviews it. Evidence for the
human. Nothing merges on an agent's word.

## Mermaid

```mermaid
flowchart TD
    START([task]) --> S1

    subgraph HUMAN["human in the loop"]
        S1["1 · Spec<br/>investigate → interrogate → DoD rows + evidence plan"]
        S10["10 · Sign-off<br/>check evidence, read nitpicks, approve"]
        S11["11 · Push / merge"]
    end

    S1 -->|"spec-lint.sh fails"| S1
    S1 -->|"linted + Plannotator approved"| S2["2 · Harness<br/>discover-tests.sh, prove it can go red<br/>proof/harness.txt"]
    S2 --> S3["3 · Failing tests<br/>one protecting test per DoD row,<br/>failure recorded → proof/&lt;row&gt;.txt"]
    S3 --> S4["4 · Implement<br/>make them green, don't touch the spec"]
    S4 --> S5["5 · First commit<br/>loop/&lt;slug&gt;"]

    S5 --> LOOP

    subgraph LOOP["review loop · round budget (default 1), fix rounds amend"]
        S6["6 · Strict review<br/>separate pi process, different model,<br/>--no-session, taint-wrapped<br/>inputs: spec + tests.diff + impl.diff + proof"]
        S7["7 · Fix<br/>blockers + majors only<br/>git commit --amend"]
        S6 -->|"blockers or majors open"| S7
        S7 -->|"next round"| S6
    end

    LOOP -->|"0 blockers, 0 majors"| S9["9 · Evidence<br/>capture-evidence.sh → runs/&lt;sha&gt;/ + status.tsv"]
    S9 --> S10
    S10 -->|"annotations"| S1
    S10 -->|"approved"| S11

    GATE{{"hard gates — refuse, don't improvise"}}
    GATE -.->|"no DoD row, no artifact,<br/>no evidence plan, no red run,<br/>no reviewerModel"| S1
    GATE -.-> S2
    GATE -.-> S6
```

## ASCII

```
                              task
                               │
                               ▼
        ┌──────────────────────────────────────────────┐
        │ 1 · SPEC            human + agent            │
        │   investigate → batched questions → R/D rows │◄──┐
        │   spec-lint.sh green → Plannotator review    │   │
        └──────────────────┬───────────────────────────┘   │
             lint fails    │  linted + approved            │
                  └────────┤                               │
                           ▼                               │
        ┌──────────────────────────────────────────────┐   │
        │ 2 · HARNESS         agent                    │   │
        │   discover-tests.sh → prove red              │   │
        │   → proof/harness.txt                        │   │
        └──────────────────┬───────────────────────────┘   │
                           ▼                               │
        ┌──────────────────────────────────────────────┐   │
        │ 3 · FAILING TESTS   agent                    │   │
        │   one protecting test per DoD row, run       │   │
        │   before the code → proof/<row>.txt          │   │
        └──────────────────┬───────────────────────────┘   │
                           ▼                               │
        ┌──────────────────────────────────────────────┐   │
        │ 4 · IMPLEMENT       agent                    │   │
        │   turn the tests green, don't touch the spec │   │
        └──────────────────┬───────────────────────────┘   │
                           ▼                               │
        ┌──────────────────────────────────────────────┐   │
        │ 5 · COMMIT          agent                    │   │
        │   one commit on loop/<slug>                  │   │
        └──────────────────┬───────────────────────────┘   │
                           ▼                               │
   ┌───────────────────────────────────────────────┐       │
   │  REVIEW LOOP   round budget, default 1                   │       │
   │                                               │       │
   │   6 · REVIEW   separate pi process,           │       │
   │       different model, --no-session,          │       │
   │       taint-wrapped                           │       │
   │       in: spec + tests.diff + impl.diff       │       │
   │           + proof files                       │       │
   │              │                                │       │
   │   blockers   │ 0 blockers                     │       │
   │   or majors  │ 0 majors                       │       │
   │      ┌───────┴────────┐                       │       │
   │      ▼                ▼                       │       │
   │   7 · FIX        (exit loop)                  │       │
   │   blockers +                                  │       │
   │   majors only                                 │       │
   │   --amend ──► back to 6                       │       │
   └───────────────────────┬───────────────────────┘       │
                           ▼                               │
        ┌──────────────────────────────────────────────┐   │
        │ 9 · EVIDENCE        script                   │   │
        │   capture-evidence.sh → runs/<sha>/          │   │
        │   + status.tsv; new SHA ⇒ recapture          │   │
        └──────────────────┬───────────────────────────┘   │
                           ▼                               │
        ┌──────────────────────────────────────────────┐   │
        │ 10 · SIGN-OFF       human                    │───┘
        │   DoD rows + artifact paths + failing-first  │  annotations
        │   proof + round history + SHA + nitpicks     │  → back to spec
        │   Plannotator review                         │
        └──────────────────┬───────────────────────────┘
                           ▼ approved
        ┌──────────────────────────────────────────────┐
        │ 11 · PUSH / MERGE   human                    │
        └──────────────────────────────────────────────┘

  HARD GATES (stop and tell the human, never improvise)
  ─ no spec with DoD rows ....... no code
  ─ lint not green .............. spec is not presented
  ─ DoD row without artifact .... not a DoD row
  ─ no evidence plan / no red ... no code, no loop
  ─ no reviewerModel ............ no review
  ─ open blocker or major ....... round cannot exit
  ─ second commit ............... forbidden (amend only)
  ─ before sign-off ............. nothing pushed or merged
```

## Reading it

- Three actors, three levels of trust: the **agent** does the work, a **different model in a
  different process** judges it, the **human** signs off. Chat is where refinement happens;
  Plannotator is where it is decided (stages 1 and 10).
- The dashed "lint fails" arrow is the only intentional back-edge before stage 6: a vague DoD row
  becomes three review rounds, so the loop spends its effort up front.
- Stages 6–7 are the inner loop. Tests are the only source of truth about behavior, so the
  reviewer's first duty is "can I trust these tests", and the fixer never sees a `nit`.
- One commit throughout, amended each fix round — which is why the reviewer receives two
  diffs (`tests.diff`, `impl.diff`) against the base commit instead of history.
- Every stage is its own `pi` process in its own tmux window inside session `pl-<slug>`; the loop
  polls `state/<label>.exit`, not terminal state.
