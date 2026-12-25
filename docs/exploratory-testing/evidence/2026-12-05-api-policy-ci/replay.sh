#!/bin/sh
# Replay the 2026-12-05 exploratory pass.
# Usage: sh replay.sh /absolute/path/to/messpy /absolute/path/to/empty-scratch
set -eu
MESSPY=${1:?messpy command}
ROOT=${2:?empty scratch directory}
PYTHON=$(dirname "$MESSPY")/python
if [ ! -x "$PYTHON" ]; then
  PYTHON=python3
fi
mkdir -p "$ROOT"
cd "$ROOT"

run() {
  label=$1
  shift
  echo "----- $label -----"
  set +e
  "$MESSPY" "$@"
  code=$?
  set -e
  echo "exit=$code"
}

echo "===== bug: TooManyMethods message ====="
mkdir -p bug
cat > bug/policy.xml << 'XML'
<ruleset name="t">
  <rule ref="TooManyMethods">
    <properties>
      <property name="maxmethods" value="1" />
      <property name="ignorepattern" value="" />
    </properties>
  </rule>
</ruleset>
XML
cat > bug/worker.py << 'PY'
class Worker:
    def get_one(self):
        return 1
    def get_two(self):
        return 2
    def get_three(self):
        return 3
PY
"$PYTHON" - << 'PY'
from pathlib import Path
Path("bug/one.py").write_text("class Worker:\n    def get_one(self):\n        return 1\n")
Path("bug/twenty_five.py").write_text(
    "class Worker:\n" + "".join(f"    def method_{i}(self):\n        return {i}\n" for i in range(25))
)
Path("bug/twenty_six.py").write_text(
    "class Worker:\n" + "".join(f"    def method_{i}(self):\n        return {i}\n" for i in range(26))
)
Path("bug/fields15.py").write_text("class Box:\n" + "".join(f"    field_{i} = {i}\n" for i in range(15)))
Path("bug/fields16.py").write_text("class Box:\n" + "".join(f"    field_{i} = {i}\n" for i in range(16)))
Path("bug/public.xml").write_text(
    "<ruleset><rule ref=\"TooManyPublicMethods\"><properties>"
    "<property name=\"maxmethods\" value=\"1\" />"
    "<property name=\"ignorepattern\" value=\"\" />"
    "</properties></rule></ruleset>\n"
)
Path("bug/public.py").write_text(
    "class Box:\n    def get_one(self):\n        return 1\n    def get_two(self):\n        return 2\n"
)
PY
run bug-getters bug/worker.py text bug/policy.xml
run bug-one bug/one.py text bug/policy.xml
run bug-25 bug/twenty_five.py text TooManyMethods
run bug-26 bug/twenty_six.py text TooManyMethods
run bug-fields15 bug/fields15.py text TooManyFields
run bug-fields16 bug/fields16.py text TooManyFields
run bug-public bug/public.py text bug/public.xml

echo "===== J1 package API ====="
mkdir -p j1/service/app j1/tests
printf '%s\n' '"""Billing package."""' > j1/service/app/__init__.py
cat > j1/service/app/billing.py << 'PY'
def net(gross: int, rate: int) -> int:
    return gross - gross * rate // 100

def announce(total: int) -> None:
    print(total)

# messpy-disable-next-line DevelopmentCodeFragment
# TODO: keep this waiver for the audit trail
def waived() -> int:
    return 1

def load_account() -> str:
    customer_account_identifier_value_for_invoice = "acct-1"
    return customer_account_identifier_value_for_invoice
PY
printf '%s\n' 'def broken(' > j1/service/app/broken.py
printf '%s\n' '# TODO: test marker' > j1/tests/test_billing.py
(
  cd j1
  "$PYTHON" - << 'PY'
from messpy.analyzer import analyze
from messpy.rulesets import RuleSelection, select_rules
rules = select_rules(RuleSelection(rulesets=("python",)))
analysis = analyze(["service"], rules=rules, ignore_tests=True)
print("FINDINGS", len(analysis.findings), "ERRORS", len(analysis.errors))
for finding in analysis.findings:
    print(finding.path.name, finding.line, finding.rule_name, finding.suppressed)
for error in analysis.errors:
    print("ERR", error.path.name, error.message)
PY
  run cli service text python --ignore-tests
)

echo "===== J2 nested policy ====="
mkdir -p j2/policy j2/src
cat > j2/policy/first.xml << 'XML'
<ruleset>
  <rule ref="ExcessiveMethodLength">
    <priority>4</priority>
    <properties>
      <property name="minimum" value="50" />
    </properties>
  </rule>
</ruleset>
XML
cat > j2/policy/second.xml << 'XML'
<ruleset>
  <rule ref="ExcessiveMethodLength">
    <priority>2</priority>
    <properties>
      <property name="minimum" value="3" />
    </properties>
  </rule>
</ruleset>
XML
cat > j2/policy/wrapper.xml << 'XML'
<ruleset>
  <rule ref="first.xml" />
  <rule ref="second.xml" />
</ruleset>
XML
cat > j2/policy/priority-only.xml << 'XML'
<ruleset>
  <rule ref="first.xml" />
  <rule ref="ExcessiveMethodLength">
    <priority>1</priority>
  </rule>
</ruleset>
XML
printf '%s\n' 'def sample():' '    pass' '    pass' '    pass' > j2/src/four.py
"$PYTHON" - << 'PY'
from pathlib import Path
Path("j2/src/long.py").write_text("def long_sample():\n" + "\n".join(["    pass"] * 60) + "\n")
PY
echo '{"sentinel": true}' > j2/sentinel.json
(
  cd j2
  run direct src/four.py text policy/first.xml,policy/second.xml
  run wrapper src/four.py text policy/wrapper.xml
  run priority-only src/long.py text policy/priority-only.xml
  set +e
  echo "----- typo -----"
  "$MESSPY" src/four.py text policy/missing.xml --reportfile sentinel.json
  echo "exit=$?"
  set -e
  echo "sentinel:"
  cat sentinel.json
  echo
)

echo "===== J3 mixed tree ====="
mkdir -p j3/project/src j3/project/tests j3/project/generated j3/outside/secret
printf '%s\n' '# TODO: production' > j3/project/src/app.py
printf '%s\n' 'def ready(value: int) -> int:' '    return value + 1' > j3/project/src/clean.py
printf '%s\n' 'def broken(' > j3/project/src/broken.py
printf '%s\n' '# TODO: test' > j3/project/tests/test_app.py
printf '%s\n' '# TODO: generated' > j3/project/generated/gen.py
printf '%s\n' '# TODO: secret' > j3/outside/secret/hidden.py
ln -s ../../outside/secret j3/project/src/linked_secret
mkdir -p j3/project/unreadable
chmod 000 j3/project/unreadable
(
  cd j3
  run ordinary project text python --ignore-tests
  printf '%s\n' 'def broken():' '    return 1' > project/src/broken.py
  chmod 755 project/unreadable
  printf '%s\n' 'x = 1' > project/src/app.py
  run corrected project text python --ignore-tests
)
echo "===== extra report checks ====="
mkdir -p extra/checkout-a/pkg extra/checkout-b/pkg extra/parent/tests/service extra/tests
printf '%s\n' '# TODO: marker' > "extra/a%b,c:d.py"
printf '%s\n' '# TODO: fish & chips' > "extra/fish & chips.py"
printf '%s\n' 'def broken(' > extra/checkout-a/pkg/broken.py
printf '%s\n' '# TODO: same' > extra/checkout-a/pkg/ok.py
cp extra/checkout-a/pkg/broken.py extra/checkout-b/pkg/broken.py
cp extra/checkout-a/pkg/ok.py extra/checkout-b/pkg/ok.py
printf '%s\n' '# TODO: inside tests parent' > extra/parent/tests/service/app.py
printf '%s\n' '# TODO: scan root named tests' > extra/tests/app.py
printf '%s\n' 'def z():' '    return 1' > extra/z_ok.py
printf '%s\n' 'def broken(' > extra/m_broken.py
(
  cd extra
  run github-escape . github python --ignore-tests --only DevelopmentCodeFragment
  set +e
  echo "----- comma-path -----"
  "$MESSPY" "a%b,c:d.py" text python
  echo "exit=$?"
  set -e
  run html "fish & chips.py" html python --only DevelopmentCodeFragment
  run parent-tests parent/tests/service text python --ignore-tests --only DevelopmentCodeFragment
  run checkstyle . checkstyle python --only DevelopmentCodeFragment
  run named-tests tests text python --ignore-tests --only DevelopmentCodeFragment
  set +e
  (cd checkout-a && "$MESSPY" pkg gitlab python --reportfile ../left.json)
  echo "left_exit=$?"
  (cd checkout-b && "$MESSPY" pkg gitlab python --reportfile ../right.json)
  echo "right_exit=$?"
  set -e
)
"$PYTHON" - << 'PY'
import json
from pathlib import Path
left = json.loads(Path("extra/left.json").read_text())
right = json.loads(Path("extra/right.json").read_text())
print("gitlab fingerprints equal", [row["fingerprint"] for row in left] == [row["fingerprint"] for row in right])
print("gitlab paths", sorted(row["location"]["path"] for row in left), sorted(row["location"]["path"] for row in right))
PY

echo "===== policy notes ====="
mkdir -p notes/src
cat > notes/wide.xml << 'XML'
<ruleset>
  <rule ref="codesize">
    <properties>
      <property name="minimum" value="3" />
    </properties>
  </rule>
</ruleset>
XML
printf '%s\n' 'def branched(a, b, c, d):' '    if a:' '        return b' '    return c' > notes/src/fan.py
cat > notes/later.xml << 'XML'
<ruleset>
  <rule ref="python">
    <exclude name="DevelopmentCodeFragment" />
  </rule>
</ruleset>
XML
printf '%s\n' '# TODO: marker' 'x = 1' > notes/src/todo.py
(
  cd notes
  run fanout src/fan.py text wide.xml
  run exclude-on-ref src/todo.py text later.xml --only DevelopmentCodeFragment
  run later-file src/todo.py text later.xml,later.xml --only DevelopmentCodeFragment
)
cat > notes/second.xml << 'XML'
<ruleset>
  <rule ref="python">
    <exclude name="DevelopmentCodeFragment" />
  </rule>
</ruleset>
XML
printf '%s\n' '<ruleset><rule ref="python" /></ruleset>' > notes/first.xml
(
  cd notes
  run later-exclude src/todo.py text first.xml,second.xml --only DevelopmentCodeFragment
)

echo "----- ignore-tests from inside the tests directory -----"
set +e
(cd extra/tests && "$MESSPY" . text python --ignore-tests --only DevelopmentCodeFragment)
echo "from_inside_exit=$?"
set -e
echo "===== replay complete ====="
