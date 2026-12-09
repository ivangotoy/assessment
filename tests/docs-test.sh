#!/bin/bash
# Behaviour test: the README Inputs and Outputs tables and terraform.tfvars.example match the module.
# Usage: tests/docs-test.sh [repo dir]
set -u
R=$(cd "${1:-$(dirname "$0")/..}" && pwd)
python3 -I - "$R" <<'PY'
import glob, os, re, sys
r = sys.argv[1]
hs = os.path.join(r, "hardened-server")
tf = ""
for p in sorted(glob.glob(os.path.join(hs, "*.tf"))):
    tf += open(p).read() + "\n"
variables = set(re.findall(r'^variable "([^"]+)"', tf, re.M))
outputs = set(re.findall(r'^output "([^"]+)"', tf, re.M))
readme = open(os.path.join(r, "README.md")).read()


def table(title):
    m = re.search(r"^## " + title + r"\n(.*?)(?=^## |\Z)", readme, re.M | re.S)
    if not m:
        return None
    return set(re.findall(r"^\| `([^`]+)` \|", m.group(1), re.M))


fail = 0


def check(ok, what):
    global fail
    print(("PASS " if ok else "FAIL ") + what)
    fail += not ok


for title, names in (("Inputs", variables), ("Outputs", outputs)):
    doc = table(title)
    if doc is None:
        check(False, "README has no ## %s table" % title)
        continue
    check(doc == names, "README %s table == module (missing %s, extra %s)"
          % (title, sorted(names - doc), sorted(doc - names)))
ex = open(os.path.join(hs, "terraform.tfvars.example")).read()
used = set(re.findall(r"^#?\s*([a-z_][a-z0-9_]*)\s*=", ex, re.M))
check(used <= variables, "terraform.tfvars.example names only declared variables (unknown %s)" % sorted(used - variables))
# A variable is optional when its block has a default = attribute (not the word in a description).
blocks = dict(re.findall(r'^variable "([^"]+)" \{\n(.*?)^\}', tf, re.M | re.S))
req = {v for v in variables if not re.search(r'^\s*default\s*=', blocks.get(v, ""), re.M)}
check(req <= used, "terraform.tfvars.example sets every required variable (missing %s)" % sorted(req - used))
sys.exit(1 if fail else 0)
PY
