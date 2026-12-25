"""Phase 1 loop: asserts exact symptom from #326 acceptance criteria."""
import subprocess, sys, tempfile
from pathlib import Path
MESS="/Users/jonathanbaldie/.fleet/worktrees/messpy-326/.venv/bin/messpy"
def run(tmp, filename, content, ruleset_name):
    f=Path(tmp)/filename; f.write_text(content)
    r=subprocess.run([MESS, str(f), "text", ruleset_name], capture_output=True, text=True, cwd=tmp)
    return r.returncode, r.stdout.strip(), r.stderr.strip()
fails=[]
def check(desc, cond, detail=""):
    print(("PASS " if cond else "FAIL ")+desc+(f" | {detail}" if detail and not cond else ""))
    if not cond: fails.append(desc)
with tempfile.TemporaryDirectory() as d:
    # A: 3 getters, maxmethods=1, empty ignorepattern
    Path(d+"/policy.xml").write_text('<ruleset name="t"><rule ref="TooManyMethods"><properties><property name="maxmethods" value="1" /><property name="ignorepattern" value="" /></properties></rule></ruleset>')
    rc,out,_=run(d,"worker.py","class Worker:\n    def get_one(self):\n        return 1\n    def get_two(self):\n        return 2\n    def get_three(self):\n        return 3\n","policy.xml")
    print(f"A rc={rc} out={out}")
    check("A flagged exit2", rc==2)
    check("A does NOT call getters non-getters", "non-getter" not in out)
    check("A advice allows 1 (no bare 'under 1')", "under 1" not in out.replace("at or under 1","") and "1" in out)
    check("A advice states threshold allowed", ("at or under 1" in out or "at most 1" in out or "1 or fewer" in out or "no more than 1" in out))
    # B: 26 methods default rule
    rc,out,_=run(d,"m26.py","class Worker:\n"+"".join(f"    def method_{i}(self):\n        return {i}\n" for i in range(26)),"TooManyMethods")
    print(f"B rc={rc} out={out}")
    check("B flagged exit2", rc==2)
    check("B advice allows 25 (no bare 'under 25')", "under 25" not in out.replace("at or under 25",""))
    check("B advice states 25 allowed", ("at or under 25" in out or "at most 25" in out or "25 or fewer" in out or "no more than 25" in out))
    # C: 16 fields default
    rc,out,_=run(d,"f16.py","class Box:\n"+"".join(f"    field_{i} = {i}\n" for i in range(16)),"TooManyFields")
    print(f"C rc={rc} out={out}")
    check("C flagged exit2", rc==2)
    check("C no bare 'under 15', states 15 allowed", "under 15" not in out.replace("at or under 15","") and ("at or under 15" in out or "no more than 15" in out or "15 or fewer" in out or "at most 15" in out))
    # D: 2 public methods max 1 empty pattern
    Path(d+"/public.xml").write_text('<ruleset><rule ref="TooManyPublicMethods"><properties><property name="maxmethods" value="1" /><property name="ignorepattern" value="" /></properties></rule></ruleset>')
    rc,out,_=run(d,"pub.py","class Box:\n    def get_one(self):\n        return 1\n    def get_two(self):\n        return 2\n","public.xml")
    print(f"D rc={rc} out={out}")
    check("D flagged exit2", rc==2)
    check("D no bare 'under 1', states 1 allowed", "under 1" not in out.replace("at or under 1","") and ("at or under 1" in out or "no more than 1" in out or "1 or fewer" in out or "at most 1" in out))
    # E: threshold 0 coherent
    Path(d+"/zero.xml").write_text('<ruleset><rule ref="TooManyMethods"><properties><property name="maxmethods" value="0" /></properties></rule></ruleset>')
    rc,out,_=run(d,"one.py","class W:\n    def m(self):\n        return 1\n","zero.xml")
    print(f"E rc={rc} out={out}")
    check("E flagged, no bare 'under 0'", rc==2 and "under 0" not in out.replace("at or under 0",""))
    # F: equal threshold clean
    rc,out,_=run(d,"one2.py","class Worker:\n    def get_one(self):\n        return 1\n","policy.xml")
    print(f"F rc={rc}")
    check("F equal threshold clean exit0", rc==0)
    rc,out,_=run(d,"m25.py","class Worker:\n"+"".join(f"    def method_{i}(self):\n        return {i}\n" for i in range(25)),"TooManyMethods")
    check("F 25 default clean exit0", rc==0)
    rc,out,_=run(d,"f15.py","class Box:\n"+"".join(f"    field_{i} = {i}\n" for i in range(15)),"TooManyFields")
    check("F 15 fields clean exit0", rc==0)
print("VERDICT="+("PASS" if not fails else f"FAIL-RED ({len(fails)} failures)"))
sys.exit(0 if not fails else 1)
