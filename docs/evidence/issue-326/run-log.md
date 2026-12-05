# Issue 326 run log — TooManyMethods finding text misstates counted methods and the allowed count

AFK run for https://github.com/quality-gates/messpy/issues/326, following
`/diagnosing-bugs` in order. Each phase is recorded here before the next
phase starts. Skipped sub-steps carry an explicit justification.

## Environment: locked install

No `.venv` existed in this worktree. Project has no third-party runtime
dependencies; `uv.lock` is untracked local state, generated inside the
workspace:

```sh
uv lock
uv venv --python 3.12 --seed --python-preference only-managed .venv
uv sync --frozen --python 3.12 --managed-python
```

`uv sync --frozen` installed `messpy==0.1.24` into a seeded Python
3.12.12 venv (pip retained for distribution tests, per `AGENTS.md`).
See `uv-lock.log`, `uv-venv.log`, `uv-sync.log`. Dependencies and build
outputs stayed in this workspace; throwaway scripts live in `$TMPDIR`.
No symlink into another checkout was used.

## Phase 1: feedback loop

Loop (`$TMPDIR/issue326_loop.py`, copy in `issue326-loop.py`, output in
`loop-before.log`): runs the real CLI (`messpy <file> text <ruleset>`)
against the issue's exact scenarios and asserts the acceptance criteria —
A: 3 getters with `maxmethods=1` + empty `ignorepattern` flagged without
"non-getter" and with advice allowing 1; B: 26 methods default advice
allows 25; C: 16 fields advice allows 15; D: 2 public methods advice
allows 1; E: threshold 0 flagged without "under 0"; F: counts equal to
the threshold stay exit 0.

Red-capable: asserts the user's exact symptom (message text), not merely
exit 2. Deterministic: fixed fixtures, no RNG/time. Fast: <5 s, 9 CLI
invocations. Agent-runnable: yes.

Before the fix: `VERDICT=FAIL-RED (8 failures)` — A/B/C/D/E message
checks fail while F (equal-threshold-green gates) passes, reproducing
the issue's "messages wrong, gate right" finding.

## Phase 2: reproduce + minimise

`loop-before.log` reproduces every acceptance scenario from the issue
(A–F) on the unmodified code, including the issue's exact CLI
sub-scenario (three getters, empty pattern, `maxmethods` 1 → exit 2 with
"3 non-getter- and setter-methods ... under 1"). Determinism: the same
texts were produced by two independent runs (issue reporter + this loop).

Minimisation: case E (one method, threshold 0 → "under 0") and case A
(three getters, empty pattern) are each minimal — removing the counted
method(s) or raising the threshold by one makes the flag disappear, and
each still shows one of the two defects. No smaller fixture shows both
without both a counted method and a finite threshold. All elements
(counted method/getter, threshold, rule) are load-bearing.

## Phase 3: hypotheses (ranked, before probes)

The issue text already localises the defect; hypotheses are about the
fix shape, ranked:

1. **Single message-builder defect.** `_too_many_methods_message` and
   `_too_many_fields_findings` hardcode "under {threshold}" and
   "non-getter- and setter-methods". Prediction: changing only these
   message strings to "at or under {threshold}" / a generic
   "methods" description turns the loop green with zero gating changes.
2. **Gate off-by-one instead.** Prediction: equal-threshold counts would
   flag — but loop F shows equal counts exit 0, so this is already
   falsified by Phase 2 evidence; the gate is correct.
3. **Counting defect (getters wrongly counted).** Prediction: changing
   the gate would be needed — falsified by #93 (empty pattern counts
   everything, by design) and by the catalogue's "more than" wording;
   the issue explicitly scopes counting as unchanged.
4. **Conditional wording needed.** Prediction: a generic "methods"
   description would lose information for the default-pattern case —
   acceptable per the issue ("A generic counted-methods description is
   acceptable"); a pattern-driven conditional is optional complexity.

Checkpoint note: AFK run, proceeded with ranking above. Hypotheses 2–3
are falsified by Phase 2; hypothesis 1 is the fix target.

## Phase 4: instrument

No `[DEBUG-...]` logs were added: this is a message-text defect, so
boundary inspection (one variable at a time: gate vs message) is the
correct probe. Evidence in `instrument.log` / `test-impact.log`:

- Gates: `_too_many_fields_findings` and `_too_many_methods_findings`
  return early on `count <= threshold` (analyzer.py:4528, :4558) — equal
  counts are allowed, matching the catalogue's "more than" wording
  (`docs/rules.md:25-27`). This confirms hypotheses 2–3 are falsified:
  the gate is right, only the messages are wrong.
- Out-of-scope gates confirmed correct and left alone:
  `ExcessivePublicCount` flags at the threshold (`count < threshold`,
  :4507) so "less than" advice is right; `CouplingBetweenObjects`
  (`count < maximum`, :1028) so "under {maximum}" is right.
  `ExcessiveParameterList` ("less than", :4078) likewise untouched.
- Message sites: exactly three — fields (:4536), public-only (:4569),
  plain methods (:4572-4573, the "non-getter-" claim).
- Test impact: `tests/test_cli.py` asserts the old text in 6 tests
  (lines 2531–5493) plus a now-vacuous `assertNotIn("Conditional has 3
  non-getter", ...)` at :2639 (updated to the new counted-methods
  description in Phase 5). Historical exploratory-testing evidence
  quoting the old text is out of scope per the issue and untouched.

## Phase 5: fix + regression test

Correct seam: the existing CLI acceptance tests in `tests/test_cli.py`
exercise the real message text via `run(...)` (same seam as the Phase 1
loop). Tests updated **before** the source fix:

- 7 tests failed red against old source (`regression-red.log`:
  `FAILED (failures=7)` of 217) — proving the new expectations catch
  the defect.
- The now-vacuous `assertNotIn("Conditional has 3 non-getter", ...)`
  was updated to `assertNotIn("Conditional has 3 methods", ...)` so it
  still asserts the counted total (2, not 3) under the new wording.

Fix (only `src/messpy/analyzer.py`, message strings; zero gating or
counting changes — hypothesis 1 confirmed, per Phase 4):

- Fields: "to keep the number of fields at or under {threshold}."
- Public methods: "to keep number of public methods at or under
  {threshold}."
- Plain methods: "The class {name} has {count} methods." (generic
  description, per the issue: acceptable for any `ignorepattern`) and
  "to keep number of methods at or under {threshold}."

Wording rationale: "at or under" states the threshold itself is
allowed and is satisfiable at threshold 0 (keep at or under 0 = keep
none), unlike "under 0" which no class can satisfy. A conditional
getter/setter description driven by the pattern was rejected as
unnecessary complexity; the issue explicitly allows the generic form.

After the fix: `tests.test_cli` 217 tests OK (`regression-after.log`),
Phase 1 loop `VERDICT=PASS` (`loop-after.log`).

Loop note: the first loop version used bare-substring checks
("under 1" is a substring of "at or under 1"); after tightening them
to compare against the stripped text, the pristine code re-runs to
`VERDICT=FAIL-RED (8 failures)` (`loop-before-fixed.log`, stashed
source re-run) and the fixed code to `VERDICT=PASS`. Both verdicts are
therefore on the same loop version.

## Phase 6: cleanup

- [x] Original repro no longer reproduces: `loop-after.log` PASS
- [x] Regression tests pass: full suite 521 tests OK (skipped=2,
  expected Atheris/distribution skips per AGENTS.md) — `tests.log`
- [x] No `[DEBUG-...]` instrumentation added (message-text defect;
  Phase 4 inspection only) — `grep DEBUG-` empty
- [x] Throwaway loop lives in `$TMPDIR`; evidence copy in
  `docs/evidence/issue-326/issue326-loop.py`
- [x] Hypothesis stated: hypothesis 1 (message-builder strings wrong,
  gate right) — see commit message / PR body
- Self-analysis: `verify_self_analysis.py` exits 0 (silent on success)
  — `self-analysis.log`; accumulator check clean — `accumulator.log`

## Independent review + landing

Independent reviewer (fresh `pi` session, given only the diff, the
issue, and this run log): re-ran the full suite (521 OK, skipped=2),
self-analysis (exit 0), accumulator check (clean), and manual CLI
checks (3-getter flagged "has 3 methods ... at or under 1", exit 2;
equal-threshold exit 0). Confirmed `ExcessivePublicCount` /
`CouplingBetweenObjects` wordings unchanged and gates untouched; no
stale old-text expectations outside the historical exploratory-testing
report. Full text: `review.log`.

VERDICT=PASS — recorded before shipping.

Landing (land-the-plane + ship-pr): PR #328
(`fleet/worktree-messpy-326` → `main`), head `8add3c8`, all CI checks
pass (Python 3.11–3.14 ubuntu/macos/windows, self-analysis build,
explicitness conformance). Issue #326 re-read immediately before merge:
assignees empty, state OPEN — merged. Merge method `merge` (the only
method allowed by the `main` branch ruleset). Merge commit `67e1779`;
`gh pr merge` hit a local "main already checked out" git guard, so the
merge was done via the GitHub API with the gated head SHA. Issue #326
closed by the PR's "Fixes #326". Local `main` (Code-2 checkout)
fast-forwarded to `67e1779`, matching `origin/main`. Remote head
branch deleted.
