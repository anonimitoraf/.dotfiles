# Archives

Skills and config that are switched off but kept, so they can come back without archaeology.

| Archive | Archived | Why | Source state |
| --- | --- | --- | --- |
| `pragmatic-loop-engineering-2026-12-13-0e8dcd0.tar.gz` | 2026-12-13 | Not in use for now; its work keeps surfacing in sessions where the loop was not asked for | dotfiles `0e8dcd0`, working tree clean |

## pragmatic-loop-engineering

The skill that ran one deliverable through spec → failing tests → implement → independent review by a
different model → fix → evidence → human sign-off. 45 files, 360 KB unpacked, 71 KB packed.

Contents: `SKILL.md`, `README.md`, `FLOW.md`, `FLOW.html`, plus `roles/` (specifier, implementer,
reviewer, fixer), `scripts/` (init, loop, run-stage, signoff, selftest, taint, preflight, …),
`templates/` (spec, findings, evidence harness) and `fixtures/` (a worked `gamed` example).

It was removed from `~/.pi/agent/skills/pragmatic-loop-engineering/`, so Pi no longer loads it and
`/skill:pragmatic-loop-engineering` no longer resolves.

### Restore

From this tarball:

```sh
cd ~/.dotfiles
tar xzf archives/pragmatic-loop-engineering-2026-12-13-0e8dcd0.tar.gz -C .pi/agent/skills
```

Or from git history, if the removal is already committed:

```sh
cd ~/.dotfiles
git checkout 0e8dcd0 -- .pi/agent/skills/pragmatic-loop-engineering
```

Then `/reload` in Pi.

### Notes

- It was self-contained: no other skill imports it, and nothing in the dotfiles outside `plans/`
  and `.plannotator/` history refers to it.
- `plans/done-loop.md` and `plans/pragmatic-skills-review.md` are the design documents for it.
- The tarball is a snapshot of a clean tree, so it matches commit `0e8dcd0` exactly; git history
  above that commit is unchanged and still the better long-term source.
