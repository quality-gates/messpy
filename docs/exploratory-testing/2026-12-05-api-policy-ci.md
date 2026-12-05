# Exploratory testing: package gate, team policy, and a CI tree

Date: 2026-12-05

Build under test: messpy 0.1.25 at `5146b31a586548bd97d048c98e936884b77d7d7c` (`release/v0.1.25`). Python 3.12.12, macOS 26.6.2 arm64. `uv sync --frozen` audited the lockfile and changed nothing.

The same journeys were rerun on `origin/main` at `b4d60cac6c3b832831b9b01d71e763f8688e6eba` (package version 0.1.24). The only output difference was the checkstyle tool version string. The filed finding is present on both.

Interface: the `messpy` command and `analyze` / `select_rules`. Evidence is [replay.sh](evidence/2026-12-05-api-policy-ci/replay.sh) and [output.txt](evidence/2026-12-05-api-policy-ci/output.txt). `output.txt` is the 0.1.25 capture. Pass an absolute path to `messpy`; the script changes directory.

## Journeys

### 1. Adopt the package API and compare it with the CLI

A billing package has a long variable, a suppressed `TODO`, a syntax error, and a test file. `analyze(["service"], ignore_tests=True)` returns the suppressed `DevelopmentCodeFragment`, the `LongVariable` finding, and the parse error. The CLI prints the long variable and the parse error, omits the suppressed finding, and exits 1.

Explored. The API/CLI difference matches `docs/usage.md`: reports omit suppressed findings unless `--strict` is set.

### 2. Replace a length threshold with a nested team policy, then mistype the policy name

Two policy files set `ExcessiveMethodLength` to priority 4 / minimum 50, then priority 2 / minimum 3. A wrapper that references those files reports the same finding as passing the files directly: a 4-line function at priority 2, threshold 3. A later priority-only override keeps minimum 50 and sets priority 1; a 61-line function is flagged against 50. A missing ruleset exits 1 and leaves a prewritten `--reportfile` unchanged.

Explored. The nested-precedence contract from [#311](https://github.com/quality-gates/messpy/issues/311) holds.

### 3. Gate a mixed tree and read the CI report

The tree has a production `TODO`, a syntax error, an unreadable directory, a test `TODO`, a generated `TODO`, and a symlink to a secret outside the tree. `messpy project text python --ignore-tests` reports the production marker, the parse error, and the permission error, then exits 1. It does not report the test file, the generated file, or the secret. `generated` is a default skipped directory name. Directory symlinks are not followed, so the secret stays out of the scan. After the syntax error, the directory permission, and the marker are fixed, the same command exits 0.

Explored.

## Confirmed bugs

### TooManyMethods finding text does not match the rule that fired

Filed: [#326](https://github.com/quality-gates/messpy/issues/326).

With `maxmethods` 1 and an empty `ignorepattern`, three getters produce:

```text
The class Worker has 3 non-getter- and setter-methods. Consider refactoring Worker to keep number of methods under 1.
```

One getter exits 0. Twenty-five methods under the default rule exit 0. Twenty-six methods exit 2 and say to keep the number under 25. `docs/rules.md` says the rule flags more than `maxmethods` concrete methods after `ignorepattern` exclusions.

`TooManyFields` and `TooManyPublicMethods` use the same `under <threshold>` advice. Fifteen fields are clean; sixteen fields say under 15. One public method is allowed; two say under 1.

Replayed from a fresh directory by `replay.sh`, and twice more during the pass before filing. No open or closed issue already reported this message.

## Rejected

- Nested wrapper and direct refs disagree. Rejected. The replay prints the same finding.
- A later priority-only override resets `minimum`. Rejected. The 61-line function still uses threshold 50.
- A bad ruleset name clobbers `--reportfile`. Rejected. The sentinel JSON is unchanged.
- Checkstyle emits a later-path error before an earlier finding. Rejected. Findings are rendered before processing errors. See [#277](https://github.com/quality-gates/messpy/issues/277).
- GitLab fingerprints change across two checkouts with the same relative paths. Rejected. The replay prints `gitlab fingerprints equal True`. See [#278](https://github.com/quality-gates/messpy/issues/278).
- GitHub `file=` must percent-encode spaces. Rejected. `docs/reports.md` leaves space and `=` unencoded. The replay encodes `%` and `,` and leaves the space and `&` raw.
- HTML leaves `&` raw in a path. Rejected. The path cell is `fish &amp; chips.py`.

## Usability

- A property on a ruleset reference applies to every rule in that ruleset that has the property. `minimum=3` on `codesize` flags both a 4-line function and a 4-parameter function. The documented example sets the property on one rule. Not filed; tests already accept this form.
- A later file that excludes `DevelopmentCodeFragment` from its own `python` reference does not remove that rule if an earlier file already loaded `python`. An exclude on the reference that loads the rule does remove it. This matches the documented "exclude removes rules from the referenced set" behavior. Not filed.
- An explicit path containing a comma is still a path separator. `messpy a%b,c:d.py` exits 1 with `Input path does not exist`. A directory scan still reports the file. Previously noted. Not refiled.
- `--ignore-tests` skips `tests/app.py` when the path relative to the working directory contains `tests` (exit 0 from the parent). The same tree reports `app.py` when the command runs from inside `tests` (exit 2). Not filed. [#157](https://github.com/quality-gates/messpy/issues/157) required ancestor names not to suppress a scan, and the tests do not require the scan root's own name to suppress the scan when that directory is the working directory.

## Not explored

A Homebrew or pip install, a real GitHub or GitLab upload, Python versions other than 3.12, and SARIF upload to a scanner host. Those were not needed to finish the three journeys.

## Deviation

The scratch path was also written to `/tmp/messpy-et-scratch-path` outside the scratch directory. That file was removed. No product check depended on it. The committed replay was run in a fresh scratch directory.
