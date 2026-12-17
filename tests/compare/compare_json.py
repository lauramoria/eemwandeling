"""Compare two JSON files (e.g. web/data.json of the Python and the R run) key by key.

Usage: python tests/compare/compare_json.py a.json b.json [tolerance]
Numbers are equal within `tolerance` (default 1e-5); prints the first difference per top-level key.
"""
import json
import sys


def diff(a, b, tol, path):
    if isinstance(a, bool) or isinstance(b, bool):
        return None if a == b else f"{path}: {a!r} vs {b!r}"
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return None if abs(a - b) <= tol else f"{path}: {a} vs {b}"
    if type(a) != type(b):
        return f"{path}: type {type(a).__name__} vs {type(b).__name__} ({str(a)[:60]} vs {str(b)[:60]})"
    if isinstance(a, dict):
        if set(a) != set(b):
            return f"{path}: keys {sorted(set(a) ^ set(b))}"
        for k in a:
            d = diff(a[k], b[k], tol, f"{path}.{k}")
            if d:
                return d
        return None
    if isinstance(a, list):
        if len(a) != len(b):
            return f"{path}: length {len(a)} vs {len(b)}"
        for i, (x, y) in enumerate(zip(a, b)):
            d = diff(x, y, tol, f"{path}[{i}]")
            if d:
                return d
        return None
    return None if a == b else f"{path}: {str(a)[:80]!r} vs {str(b)[:80]!r}"


a, b = json.load(open(sys.argv[1], encoding="utf-8")), json.load(open(sys.argv[2], encoding="utf-8"))
tol = float(sys.argv[3]) if len(sys.argv) > 3 else 1e-5
ok = True
for k in sorted(set(a) | set(b)):
    if k not in a or k not in b:
        print(f"ONLY IN {'b' if k not in a else 'a'}: {k}")
        ok = False
        continue
    d = diff(a[k], b[k], tol, k)
    print(("SAME     " + k) if not d else ("DIFFERS  " + d))
    ok = ok and not d
sys.exit(0 if ok else 1)
