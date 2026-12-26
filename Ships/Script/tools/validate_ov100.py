"""Read-only OV-100 checks. Run with python -B from any directory on Windows."""
from pathlib import Path
import math
import re
import subprocess

ARCHIVE = Path(__file__).resolve().parents[1]
ROOT = ARCHIVE.parents[1]
PATCH = ROOT / "GameData/OV100_kOS_GPC/OV100_kOS_GPC.cfg"
FILES = ["shuttle_land.ks", "boot/ov100_gpc.ks"] + [
    f"lib/ov100_{name}.ks" for name in ("config", "geo", "aero", "guidance", "hud")
]


def check(condition, message):
    if not condition:
        raise ValueError(message)


def scan(text, name):
    """Strip line comments outside quotes, retaining columns and newlines."""
    check(text.isascii(), name + ": expected ASCII")
    stack, result = [], []
    match = {")": "(", "]": "[", "}": "{"}
    for n, line in enumerate(text.splitlines(), 1):
        quoted = False
        for i, ch in enumerate(line):
            if ch == '"':
                quoted = not quoted
            if not quoted:
                if line.startswith("//", i):
                    line = line[:i]
                    break
                if ch in "({[":
                    stack.append((ch, n))
                if ch in match:
                    check(stack and stack.pop()[0] == match[ch], f"{name}:{n} {ch}")
        check(not quoted, f"{name}:{n} unterminated string")
        result.append(line)
    check(not stack, f"{name} unclosed {stack}")
    return "\n".join(result)


def compiler():
    # Invoke the actual KS parser/compiler. This checks statement boundaries,
    # declaration grammar, invalid RETURN/BREAK, and protected built-in calls.
    command = r"""
$ErrorActionPreference = "Stop"
$a = [Reflection.Assembly]::LoadFrom((Resolve-Path GameData/kOS/Plugins/kOS.Safe.dll))
foreach ($n in @("UnityEngine.CoreModule", "UnityEngine", "Assembly-CSharp")) {
    [void][Reflection.Assembly]::LoadFrom((Resolve-Path ("KSP_x64_Data/Managed/"+$n+".dll")))
}
$k = [Reflection.Assembly]::LoadFrom((Resolve-Path GameData/kOS/Plugins/kOS.dll))
$fn = @()
foreach ($asm in @($a,$k)) {
    try { $ts = $asm.GetTypes() } catch { $ts = $_.Exception.GetBaseException().Types }
    foreach ($t in $ts) {
        if ($null -eq $t -or $t.FullName -notmatch "Function") { continue }
        foreach ($attr in $t.GetCustomAttributes([kOS.Safe.Function.FunctionAttribute],$false)) {
            [kOS.Safe.Function.FunctionManager]::RegisterMethod($attr,$t)
            $fn += $attr.Names
        }
    }
}
$o = New-Object kOS.Safe.Compilation.CompilerOptions
$o.FuncManager = [kOS.Safe.Function.FunctionManager]::new($null)
$o.LoadProgramsInSameAddressSpace = $true
$c = New-Object kOS.Safe.Compilation.KS.KSScript
Write-Output ($fn -join ",")
foreach ($f in @(__FILES__)) {
    $p = [kOS.Safe.Persistence.GlobalPath]::FromString("0:/"+$f)
    $code = [IO.File]::ReadAllText((Resolve-Path ("Ships/Script/"+$f)))
    try {
        $result = $c.Compile($p,1,$code,"",$o)
        if (!$result.Count) { throw "No compiled code" }
        Write-Output ("PASS " + $f)
    } catch { Write-Output ($f + " " + $_.Exception.GetBaseException().Message); exit 1 }
}
"""
    command = command.replace("__FILES__", ",".join(repr(f) for f in FILES))
    proc = subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive",
                           "-Command", command], cwd=ROOT, capture_output=True, text=True,
                          errors="replace", creationflags=subprocess.CREATE_NO_WINDOW)
    check(proc.returncode == 0, proc.stdout + proc.stderr)
    functions, *results = proc.stdout.splitlines()
    check(results == ["PASS " + f for f in FILES], proc.stdout)
    print("\n".join(results))
    return set(functions.lower().split(","))


def arity(s, start):
    stack, count = [], 0
    for i in range(start, len(s)):
        c = s[i]
        if c in "([":
            stack.append(c)
        if c in ")]":
            stack.pop()
            if not stack:
                return count + int(bool(s[start + 1:i].strip()))
        if c == "," and len(stack) == 1:
            count += 1
    raise ValueError("unclosed call")


def validate(files, builtins):
    libs = re.findall(r'RUNONCEPATH\("0:/([^"]+)"\)\.', files[FILES[0]])
    check(sorted(libs) == sorted(FILES[2:]), "missing or unexpected library")
    check("RUNPATH" in files[FILES[1]] and not re.search(
        r"(?im)^\s*(lock|set\s+ship|stage|sas|rcs|gear|brakes|runpath)\b",
        files[FILES[1]]), "boot must stay passive")
    source = "\n".join(files.values())
    text = re.sub(r'"[^"]*"', '"s"', source).lower()
    check(not re.search(r"\bstage\b", text), "staging prohibited")
    check(not re.search(r"\bset\s+[\w:\[\]]+\s*=", text), "use SET ... TO")
    check(not re.search(r"\b(?:local|global)\s+\w+\s*=", text), "use IS")
    check(not re.search(r"\breturn\s*\.\s*$", files[FILES[0]], re.I), "bare top level return")
    check(set(re.findall(r"addons:tr:(\w+)", text)) ==
          {"available", "hasimpact", "impactpos", "settarget"}, "TR suffix mismatch")
    defs = {}
    for m in re.finditer(r"\bfunction\s+(\w+)\s*{\s*(?:parameter\s+([^.]*)\.)?", text):
        key, args = m.groups()
        check(key not in defs and key not in builtins, "duplicate name " + key)
        defs[key] = len(args.split(",")) if args else 0
    for m in re.finditer(r"(?<![:\w])(\w+)\s*\(", text):
        key = m[1]
        if key in defs:
            check(arity(text, m.end()-1) == defs[key], "wrong argument count " + key)
        elif key.startswith("ov"):
            raise ValueError("missing function " + key)
    declared = set(re.findall(r"\b(?:local|global)\s+(\w+)\s+is\b", text))
    for p in re.findall(r"\bparameter\s+([^.]*)\.", text):
        declared.update(a.strip().split()[0] for a in p.split(","))
    declared.update(re.findall(r"\bfor\s+(\w+)\s+in\b", text))
    check(not declared & builtins, f"built-in collision {declared & builtins}")
    for v in re.findall(r"\bset\s+(\w+)", text):
        check(v in declared or v == "ship", "undeclared SET " + v)
    conf = files["lib/ov100_config.ks"]
    for item in ("ovRadius IS 1600000.", "ovTop IS 85000.", "ovField IS 318.",
                 "ovEast IS LATLNG(0.01779, -91.84733).",
                 "ovWest IS LATLNG(0.01779, -91.75900)."):
        check(item in conf, "bad config " + item)
    print(f"PASS {len(defs)} function signatures, paths, bindings, ASCII and TR")


def geometry(conf):
    # Independent numeric checks of the conventions and config, not a flight sim.
    cfg = {k: float(v) for k, v in re.findall(r"GLOBAL (ov\w+) IS ([\d.]+)\.", conf)}
    rad, deg = math.radians, math.degrees
    sin, cos, atan2, asin = math.sin, math.cos, math.atan2, math.asin
    r = cfg["ovRadius"]
    a, b = [(rad(float(lat)), rad(float(lon))) for lat, lon in
            re.findall(r"LATLNG\(([-\d.]+), ([-\d.]+)\)", conf)]

    def frame(start, finish, az):
        lat, lon = start
        y, x = finish
        d = 2 * asin(math.sqrt(sin((y-lat)/2)**2 + cos(lat)*cos(y)*sin((x-lon)/2)**2))
        da = atan2(sin(x-lon)*cos(y), cos(lat)*sin(y)-sin(lat)*cos(y)*cos(x-lon)) - rad(az)
        return r*atan2(sin(d)*cos(da), cos(d)), r*asin(sin(d)*sin(da))

    for start, end, az in ((a, b, 90), (b, a, 270)):
        station, cross = frame(start, end, az)
        check(abs(station-2467) < 2 and abs(cross) < .01, "runway projection")
        check(frame(start, (start[0]-sin(rad(az))*100/r, start[1]), az)[1] > 99, "XTK sign")
        for s in (-cfg["ovGate"], -5000, 0, cfg["ovAim"]):
            lat, lon = start
            y = asin(sin(lat)*cos(s/r) + cos(lat)*sin(s/r)*cos(rad(az)))
            x = lon + atan2(sin(rad(az))*sin(s/r)*cos(lat), cos(s/r)-sin(lat)*sin(y))
            ss, xx = frame(start, (y, x), az)
            check(abs(ss-s) < .01 and abs(xx) < .01, "station round-trip")
    g0 = cfg["ovSink"]/cfg["ovVref"]
    g1, g2 = [math.tan(rad(cfg[k])) for k in ("ovInner", "ovOuter")]
    check(0 < g0 < g1 < g2, "slope order")
    flare = 2*cfg["ovFlare"]/(g0+g1)
    knee = cfg["ovFlare"] + 200*g1
    length = 2*(cfg["ovPre"]-knee)/(g1+g2)
    check(0 < cfg["ovAim"] < flare < flare+length+200 < 12500, "approach gates")
    print(f"PASS 09/27 length {station:.2f} m | preflare {flare+200+length:.0f} m"
          f" | flare {flare:.0f} m before aim")
    for bank in range(-180,181,5):
        for alpha in (0,10,22,30,39,40):
            # Orthonormal wind frame in forward/right/up component order.
            c, s = cos(rad(alpha)), sin(rad(alpha))
            t, u = sin(rad(bank)), cos(rad(bank))
            nose, top = (c,s*t,s*u), (-s,c*t,c*u)
            check(abs(sum(x*y for x,y in zip(nose,top))) < 1e-10, "frame orthogonality")
            check(abs(deg(atan2(-top[0],nose[0]))-alpha) < 1e-8, "AoA sign")
            check(abs(deg(atan2(top[1],top[2]))-bank) < 1e-8, "bank sign")
    print("PASS 438 wind-frame checks including inverted attitudes")


def main():
    check(ARCHIVE == ROOT / "Ships/Script", "archive root")
    for file in [ARCHIVE / name for name in FILES] + [Path(__file__).resolve(), PATCH]:
        check(file.resolve() == file and file.is_file(), f"missing or redirected: {file}")
    mm = scan(PATCH.read_text(encoding="ascii"), PATCH.name)
    expected = """@PART[benjee10_shuttle_forwardFuselage]:HAS[!MODULE[kOSProcessor]]:NEEDS[kOS]:AFTER[kOS]
    { MODULE { name = kOSProcessor diskSpace = 250000 ECPerBytePerSecond = 0
    ECPerInstruction = 0.000004 bootFile = /boot/ov100_gpc.ks KOSNameTag = OV100_GPC }
    @MODULE[KOSNameTag] { %nameTag = OV100_GPC } }"""
    check(mm.split() == expected.split(), "MM selector or values")
    check(len(re.findall(r"(?m)^\s*[\w%]+ = \S+\s*$", mm)) == 7, "MM line boundaries")
    print("PASS scope and guarded MM patch")
    files = {f: scan((ARCHIVE/f).read_text(encoding="ascii"), f) for f in FILES}
    validate(files, compiler())
    geometry(files["lib/ov100_config.ks"])


if __name__ == "__main__":
    main()
