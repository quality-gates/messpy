# Using messpy

Point messpy at Python source, pick a report format, pick a policy, and read the findings. It never imports your code, never installs your dependencies, and never runs your tests.

```console
messpy <path[,path...]> <format> <ruleset[,ruleset...]> [options]
```

Examples:

```console
messpy src text python --ignore-tests
messpy app,lib json python,opinionated --reportfile messpy.json
messpy . github path/to/team-policy.xml --exclude generated --ignore-tests
```

Supported interpreters are every released Python minor from 3.11 onward. Syntax acceptance follows the interpreter running messpy: if that interpreter cannot parse a file, messpy records a processing error for that file and continues with the rest.

## Choose a format

| Format | Use it when |
|---|---|
| `text` | You are reading findings in a terminal. |
| `ansi` | Same as `text`, always with color. |
| `json` / `xml` | You are writing a custom consumer or storing a full machine report. |
| `html` | You want a simple browsable table. |
| `github` | GitHub Actions should annotate the relevant lines. |
| `gitlab` | GitLab Code Quality should show findings on the merge request. |
| `checkstyle` | An existing Checkstyle-compatible CI step will ingest the file. |
| `sarif` | You are uploading to code scanning or another SARIF consumer. |

Field-level shapes for every format are in [reports.md](reports.md).

## Choose a policy

| Ruleset | Intent |
|---|---|
| `python` | Recommended default. Low noise on ordinary Python. |
| `opinionated` | The stricter checks `python` deliberately omits. Combine as `python,opinionated`. |
| `codesize` | Size and complexity only. |
| `naming` | Name length, constants, boolean getters. |
| `unusedcode` | Unused locals, parameters, and private members. |
| `cleancode` | Boolean flags, dead `else`, static access, walrus-in-condition, duplicate dict keys. |
| `design` | Exits, empty handlers, coupling, globals, cohesion, development leftovers. |
| `controversial` | CapWords classes and snake_case identifiers. |
| `explicitness` | Implicit inputs and outputs: data that enters a function other than by its arguments, or leaves it other than by its return value. |
| `strictexplicitness` | `explicitness` plus instance and class state read or written through `self` / `cls`. |
| `onion` | Actions and outer-layer imports in the domain layer. Set `domain` and `outer-layers` in XML. |

Comma-separated values may mix built-ins and custom XML paths:

```console
messpy src text python,path/to/extra.xml --ignore-tests
```

Membership, defaults, thresholds, and Python-specific behavior for every rule are in [rules.md](rules.md).

## Options

| Option | Meaning |
|---|---|
| `-h`, `--help` | Show command help. |
| `-v`, `--version` | Show the package version. |
| `--suffixes LIST` | Replace the default `.py,.pyi` suffix list. |
| `--exclude LIST` | Exclude matching normalized path components (generated trees, vendored code, one awkward package). |
| `--ignore-tests` | Skip conventional test directories and `test_*.py` / `*_test.py` modules. Use this for a production-code gate. |
| `--only LIST`, `--enable LIST` | Keep only named rules already present in the loaded policy. Useful for bisecting a noisy run. |
| `--disable LIST` | Remove named loaded rules without writing new XML. |
| `--minimumpriority 1-5`, `--maximumpriority 1-5` | Inclusive priority filters. Start enforcement at priority 1–2, then widen. Kebab-case aliases are accepted. |
| `--reportfile PATH` | Atomically replace a report file instead of writing stdout. `--report-file` is accepted. |
| `--color auto\|always\|never` | Control text color; `ansi` always uses color. |
| `--strict` | Include findings hidden by source suppressions so exceptions stay auditable. |
| `--verbose` | Write loaded-rule diagnostics to stderr when a ruleset is not loading as expected. |
| `--ignore-errors-on-exit` | Return success despite operational or processing errors. Report contents still include the errors. |
| `--ignore-violations-on-exit` | Return success despite findings. Useful while adopting; report contents stay complete. |

Value options accept `--option value` or `--option=value`.

## Exit status

Wire these into CI the same way you would any other quality gate.

| Code | Meaning |
|---:|---|
| 0 | Clean, or every relevant failure was explicitly ignored. |
| 1 | Command, configuration, discovery, report-write, or source processing error. Errors take precedence over findings. |
| 2 | Selected findings and no non-ignored processing error. |

Ignore-on-exit flags change only the process status. They never remove rows from the report.

## Package API

Python code can run the same analysis without a command line. `analyze` resolves and walks the paths, loads nothing itself, and returns findings and processing errors as values:

```python
from messpy.analyzer import analyze
from messpy.rulesets import RuleSelection, select_rules

rules = select_rules(RuleSelection(rulesets=("python",)))
analysis = analyze(["src"], rules=rules, ignore_tests=True)

for finding in analysis.findings:
    print(finding.path, finding.line, finding.rule_name, finding.message)
for error in analysis.errors:
    print(error.path, error.line, error.message)
```

Suppression directives are applied and recorded on each finding through its `suppressed` flag; reports omit those findings unless `--strict` is set. `analyze` accepts `Path` objects or strings for `paths`, and optional `suffixes`, `exclusions`, and `ignore_tests` mirror the command-line options with the same defaults.

Use `analyze_source` for a source string without file discovery or reading. It accepts the same `rules` and an optional `filename`, which defaults to `<string>`. The filename appears in findings and errors and determines domain path matching. For relative imports, pass the module name as a tuple of components, such as `module=("app", "domain", "orders")`. Without it, the module name is unknown. For a package, use an `__init__.py` filename so relative imports resolve within that package.

```python
from messpy.analyzer import analyze_source

analysis = analyze_source("def work():\n    pass\n", rules=rules, filename="buffer.py")
```

## What gets scanned

- Paths are resolved, walked recursively, normalized to `/`, sorted, and deduplicated so repeated inputs do not double findings.
- Default suffixes are `.py` and `.pyi`. `--suffixes` replaces that list for both explicit files and discovered files.
- Nested directory symlinks are not followed. An explicitly supplied directory symlink is resolved and scanned.
- Default skipped directory names include VCS directories, virtual environments, `site-packages`, `__pycache__`, Python tool caches, and common build, dist, coverage, generated, output, and temporary directories.
- Tests are included unless `--ignore-tests` is set, so excluding test quality is an explicit choice.
- A malformed or unreadable file, and a directory that cannot be listed, become a `ProcessingError`. Other valid files still analyze.

A pass over a production gate, team policy, and onion checks is recorded in [the 2026-10-10 exploratory report](exploratory-testing/2026-10-10-gate-policy-onion.md). An unreadable directory is a `ProcessingError` and the rest of that scan continues; see [#258](https://github.com/quality-gates/messpy/issues/258).

## Custom XML policy

Keep team thresholds next to the code:

```xml
<ruleset name="team policy">
  <rule ref="python">
    <exclude name="DevelopmentCodeFragment" />
  </rule>
  <rule ref="LongVariable">
    <priority>2</priority>
    <properties>
      <property name="maximum" value="50" />
    </properties>
  </rule>
</ruleset>
```

```console
messpy src text path/to/team-policy.xml --ignore-tests
```

References are case-insensitive and may name a built-in, one rule, `rulesets/name.xml`, or another XML file relative to the current file. Rulesets can nest; cycles and unknown references fail. Later explicitly configured priority and property values override earlier values. Fields omitted by a later reference keep their earlier values. `<exclude name="..."/>` removes a rule from the referenced set.

## Onion architecture

`onion` checks a domain layer made of calculations. Interaction with the world stays in the interaction layer. Configure it in the team ruleset:

```xml
<ruleset name="team">
    <rule ref="onion">
        <properties>
            <property name="domain" value="*/myapp/domain/*" />
            <property name="outer-layers" value="myapp.infra,myapp.web,requests,sqlalchemy" />
        </properties>
    </rule>
</ruleset>
```

```console
messpy src text path/to/team.xml
```

`domain` is a comma-separated list of shell patterns. Each pattern is matched against the file's absolute path, and `*` matches across directories, so `messpy .` and `messpy src` report the same domain files. `outer-layers` is a comma-separated list of module names. A module matches an entry when it is that module or a submodule (`myapp.infra` covers `myapp.infra.db`). A trailing `.*` is accepted as shorthand for the same root and its submodules.

`DomainAction` reports an action in a domain module: an implicit input, an implicit output, a write to `self` or `cls` outside a constructor, ambient I/O at import time, or a call to another action in the same module. Import-time I/O includes annotations Python evaluates while loading the module: module and class variables, and signatures of module-level functions and methods. Those expressions stay quiet under `from __future__ import annotations`, and on Python 3.14 or later, where annotations are deferred. A `type` alias value stays quiet. The spread finding names the chain and points at the call. `DomainOuterImport` reports an import of an outer layer, including `import`, `from ... import`, relative imports, imports inside functions, and imports under `if TYPE_CHECKING:`.

Selecting `onion` without `domain`, or loading `DomainOuterImport` without `outer-layers`, fails with exit code 1.

A clean `onion` report is not proof of purity. Three blind spots remain:

- The analysis stays inside one file. `DomainAction` does not follow a call into another module.
- An injected callback or repository is not treated as an action. `repo.add(order)` is reported because `add` is a mutator name. `notify(order)` and `repo.save(order)` stay quiet.
- Mutators are recognized by name, using the same list as `ImplicitOutput`.

A user pass of this behavior is recorded in [exploratory testing: onion and explicitness](exploratory-testing/2026-09-23-onion-production.md).

Follow-up feedback on call-based cohesion, aliased imports, and source
non-execution is in [the 2026-09-26 exploratory report](exploratory-testing/2026-09-26-call-graph-cli.md).
CI pipeline outputs, exit gate precedence, Python 3.12 syntax, and lexical scope isolation are recorded in [the 2026-10-03 exploratory report](exploratory-testing/2026-10-03-ci-syntax-scopes.md).
Team policy, onion call spreads, and discovery of an unreadable directory are recorded in [the 2026-10-10 exploratory report](exploratory-testing/2026-10-10-gate-policy-onion.md).
Explicitness calculations, loop-else false positives, and CI report contracts are recorded in [the 2026-10-17 exploratory report](exploratory-testing/2026-10-17-explicitness-design-ci.md).
Production gates, team policy, and saved JSON reports are covered in [the 2026-11-02 exploratory report](exploratory-testing/2026-11-02-cli-gates.md).
Package API adoption, nested team policy, and a mixed-tree CI report are covered in [the 2026-12-05 exploratory report](exploratory-testing/2026-12-05-api-policy-ci.md).

## Suppressions in source

Waive one intentional finding without weakening the whole gate:

```python
# messpy-disable-next-line LongVariable,CyclomaticComplexity
def deliberately_dense_helper(...):
    ...

# messpy-disable-next-line CamelCaseMethodName
@functools.cache
def cached_method(...):
    ...

# messpy-disable DevelopmentCodeFragment
# ... temporary debug region ...
# messpy-enable DevelopmentCodeFragment
```

A next-line directive above a `def` or its decorators also covers every line of a wrapped signature, so parameter findings stay waived when a formatter splits the parameters. Names are case-insensitive. Region disables nest and must be enabled independently. Malformed directives are ignored and never reinterpret `noqa`, type-checker, formatter, or coverage comments. Normal reports omit suppressed findings; `--strict` keeps them marked suppressed.
