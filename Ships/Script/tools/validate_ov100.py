"""Read-only OV-100 checks. Run with python -B from any directory on Windows."""
from pathlib import Path
import argparse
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


def compiler(probes):
    # Invoke the actual KS parser/compiler. This checks statement boundaries,
    # declaration grammar, invalid RETURN/BREAK, and protected built-in calls.
    command = r"""
$ErrorActionPreference = "Stop"
$a = [Reflection.Assembly]::LoadFrom((Resolve-Path GameData/kOS/Plugins/kOS.Safe.dll))
foreach ($n in @("UnityEngine.CoreModule", "UnityEngine", "Assembly-CSharp")) {
    [void][Reflection.Assembly]::LoadFrom((Resolve-Path ("KSP_x64_Data/Managed/"+$n+".dll")))
}
$k = [Reflection.Assembly]::LoadFrom((Resolve-Path GameData/kOS/Plugins/kOS.dll))
if ($k.GetName().Version.ToString() -ne "1.6.0.1") { throw "Unexpected kOS version" }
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
# Run pure KerboScript probes with the installed kOS.Safe VM. Supply an
# in-memory IConfig with default properties, without loading a KSP game.
$iface = [kOS.Safe.Encapsulation.IConfig]
$asm = [AppDomain]::CurrentDomain.DefineDynamicAssembly(
    [Reflection.AssemblyName]::new("Offline"), [Reflection.Emit.AssemblyBuilderAccess]::Run)
$stub = $asm.DefineDynamicModule("Offline").DefineType("OfflineConfig", "Public")
$stub.AddInterfaceImplementation($iface)
foreach ($it in @($iface) + $iface.GetInterfaces()) {
    foreach ($m in $it.GetMethods()) {
        $argsT = @($m.GetParameters() | ForEach-Object { $_.ParameterType })
        $impl = $stub.DefineMethod($m.Name, "Public,Virtual", $m.ReturnType, [type[]]$argsT)
        $il = $impl.GetILGenerator()
        if ($m.ReturnType -ne [void]) {
            $il.Emit([Reflection.Emit.OpCodes]::Ldloc, $il.DeclareLocal($m.ReturnType))
        }
        $il.Emit([Reflection.Emit.OpCodes]::Ret)
    }
}
$cfg = [Activator]::CreateInstance($stub.CreateType())
[kOS.Safe.Utilities.SafeHouse]::Init($cfg,$null,"",$true,(Resolve-Path Ships/Script).Path)
$shared = [kOS.Safe.SafeSharedObjects]::new()
$shared.FunctionManager = [kOS.Safe.Function.FunctionManager]::new($shared)
$cpu = [kOS.Safe.Execution.CPU]::new($shared)
$ctx = [kOS.Safe.Execution.ProgramContext]::new($false)
$cpu.GetType().GetField("currentContext","NonPublic,Instance").SetValue($cpu,$ctx)
$ctx.AddParts($c.Compile($p,1,[Console]::In.ReadToEnd(),"",$o))
$cpu.PushArgumentStack([kOS.Safe.Execution.KOSArgMarkerType]::new())
for ($i=0; $i -lt 100000; $i++) {
    $op = $ctx.Program[$ctx.InstructionPointer]
    if ($op.GetType().Name -eq "OpcodeEOP") { break }
    $op.Execute($cpu)
    $ctx.InstructionPointer += $op.DeltaInstructionPointer
}
if ($i -ge 100000) { throw "Probe instruction budget exceeded" }
Write-Output ("PROBES " + $cpu.GetValue('$ovresult',$false).ToString())
"""
    command = command.replace("__FILES__", ",".join(repr(f) for f in FILES))
    proc = subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive",
                           "-Command", command], cwd=ROOT, input=probes, capture_output=True, text=True,
                          errors="replace", creationflags=subprocess.CREATE_NO_WINDOW)
    check(proc.returncode == 0, proc.stdout + proc.stderr)
    functions, *results = proc.stdout.splitlines()
    check(results == ["PASS " + f for f in FILES] + ["PROBES PASS"], "\n".join(results))
    print("\n".join(results[:-1]))
    print(f"PASS kOS 1.6.0.1 compiler {len(FILES)}/{len(FILES)}")
    print("PASS kOS.Safe probes: TR, dxDot, bank gates, SAT/RCS, PAW schedule/restore, 39x18 HUD")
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


def flight_probes(files):
    """Exercise the actual flight code with synthetic UT, TR and PAW fields."""
    main = files["shuttle_land.ks"]
    timers = main[main.index("LOCAL aoaLag"):main.index("LOCAL wantedMode")]
    timers = timers.replace("RCS ON.", "SET mockRCS TO TRUE.").replace("RCS OFF.", "SET mockRCS TO FALSE.")
    timers = re.sub(r"\bRCS\b", "mockRCS", timers).replace("mgr:ANGLEERROR", "0")
    sensor = main[main.index("IF nowUT - trClock"):main.index("LOCAL bankGoal")]
    sensor = sensor.replace("ovFrame(threshold, az, ADDONS:TR:IMPACTPOS)", "mockTR:IMPACTPOS")
    sensor = sensor.replace("ADDONS:TR", "mockTR")
    schedule = main[main.index("LOCAL wantedMode"):main.index("IF trUpdate AND")]
    hud = files["lib/ov100_hud.ks"].split("GLOBAL FUNCTION ovReport")[0]
    hud = re.sub(r"\+ (GEAR|RCS|BRAKES)\)", "+ FALSE)", hud)
    hud = hud.replace("PRINT s:PADRIGHT(39):SUBSTRING(0,39) AT(0,rowNum).",
                      'expect(s:LENGTH <= 39 AND rowNum = rowsOut:LENGTH, "HUD overflow").\n'
                      '    rowsOut:ADD(s:PADRIGHT(39):SUBSTRING(0,39)).')
    config = re.sub(r"^GLOBAL .*LATLNG.*$", "", files[FILES[2]], flags=re.M)
    return "\n".join([config, *(files[f] for f in FILES[3:6]), """
GLOBAL ovResult IS "PASS".
FUNCTION expect {
    PARAMETER condition, description.
    IF NOT condition { SET ovResult TO ovResult + " FAILED " + description. }
}
GLOBAL pitchSat IS FALSE.
GLOBAL mockRCS IS FALSE.
GLOBAL lagSince IS -1.
GLOBAL clearSince IS -1.
GLOBAL taem IS FALSE.
FUNCTION sampleLag {
    PARAMETER nowUT, sp, ha, dyn, aa.
    LOCAL alphaCmd IS 39.
""", timers, """
}
sampleLag(0,2900,46000,0.1,32).
sampleLag(0.5,2900,46000,0.1,32).
sampleLag(0.6,2900,46000,0.1,33).
sampleLag(1.5,2900,46000,0.005,29).
sampleLag(2,1400,46000,0.1,29).
sampleLag(3,2900,85000,0.1,29).
sampleLag(4,2900,46000,0.1,32).
expect(NOT pitchSat, "transient or gate").
sampleLag(4.61,2900,46000,0.1,32).
expect(pitchSat, "sustained lag").
sampleLag(5,1300,31000,0.1,37).
sampleLag(5.9,1300,31000,0.1,36).
sampleLag(6.1,1300,31000,0.1,37).
expect(pitchSat AND mockRCS, "interrupted recovery or low-altitude RCS cutoff").
sampleLag(7.2,1300,31000,0.1,37).
expect(NOT pitchSat AND NOT mockRCS, "recovered").
sampleLag(8,1600,31000,0.1,30).
sampleLag(9,1600,31000,0.1,30).
sampleLag(10,1199,31000,0.1,30).
expect(NOT pitchSat, "speed release").

GLOBAL trClock IS -100.
GLOBAL pred IS FALSE.
GLOBAL dx IS 0.
GLOBAL dy IS 0.
GLOBAL dxDot IS 0.
GLOBAL lastRawX IS 0.
GLOBAL trChecked IS FALSE.
GLOBAL trWarning IS FALSE.
GLOBAL mockTR IS LEXICON("AVAILABLE",TRUE,"ISVERTWOTWO",TRUE,"RETROGRADE",TRUE,
    "PROGRADE",FALSE,"HASIMPACT",TRUE,"IMPACTPOS",LIST(0,0)).
FUNCTION sampleTR {
    PARAMETER nowUT, station.
    SET mockTR:IMPACTPOS TO LIST(station-ovGate,0).
""", sensor, """
}
sampleTR(0,0).
expect(mockTR:PROGRADE AND trWarning AND NOT pred, "TR setter and failed readback").
SET mockTR:PROGRADE TO FALSE.
sampleTR(0.5,0).
expect(NOT mockTR:PROGRADE AND trWarning, "single TR write").
SET mockTR:RETROGRADE TO FALSE.
SET mockTR:PROGRADE TO TRUE.
sampleTR(1,0).
sampleTR(1.5,100).
expect(pred AND ABS(dxDot-200/6) < 0.0001 AND ABS(dx-20) < 0.0001, "2 Hz derivative").
sampleTR(2,200).
sampleTR(2.5,300).
expect(dxDot > 80 AND ovRangeBank(0,dxDot,100000) > 18, "creep anticipation").
sampleTR(3,-80000).
expect(NOT pred AND dxDot = 0, "TR flip").
sampleTR(3.5,100).
expect(pred AND dxDot = 0 AND dx = 100, "reseed").
sampleTR(4,1100).
expect(ABS(dxDot-400/6) < 0.0001, "derivative clamp").
sampleTR(7,2000).
expect(pred AND dxDot = 0, "stale interval").
SET mockTR:HASIMPACT TO FALSE.
sampleTR(7.5,0).
expect(NOT pred AND dxDot = 0, "loss of fix").
expect(ovDxRate(200,500,0) = 0 AND ovDxRate(200,500,3) = 0, "bad dt").
expect(ovRangeBank(0,80,100000) = 18 AND ovRangeBank(0,-400,100000) = 18, "deadband").
expect(ovRangeBank(0,9999,100000) = 32 AND ovRangeBank(90000,400,100000) = 88, "PD bounds").
FOR sense IN LIST(-1,1) {
    LOCAL high IS sense*88.
    expect(ovEntryBank(high,sense,TRUE,70000,0,46000,0.1,-3,FALSE)[0] = sense*108, "lift down").
    expect(ovEntryBank(0,sense,FALSE,0,40,46000,0.1,1,FALSE)[0] = sense*108, "skip without TR").
    expect(ovEntryBank(high,sense,TRUE,45000,5,46000,0.1,-3,FALSE)[0] = high, "strict trigger").
    expect(ovEntryBank(high,sense,FALSE,70000,40,42000,0.1,1,FALSE)[0] = high, "skip floor").
    expect(ovEntryBank(high,sense,TRUE,70000,0,38000,0.1,-3,FALSE)[0] = high, "altitude gate").
    expect(ovEntryBank(high,sense,TRUE,70000,0,46000,0.24,-3,FALSE)[0] = sense*28, "Q gate").
    expect(ovEntryBank(high,sense,TRUE,70000,0,46000,0.1,-9,FALSE)[0] = sense*28, "gamma gate").
    expect(ovEntryBank(high,sense,TRUE,70000,40,46000,0.1,1,TRUE)[0] = sense*25, "SAT priority").
    LOCAL prior IS 108.
    FROM { LOCAL j IS 0. } UNTIL j > 8 STEP { SET j TO j+1. } DO {
        LOCAL mag IS ABS(ovEntryBank(high,sense,TRUE,70000,0,46000,0.16+j*0.01,-3,FALSE)[0]).
        expect(mag <= prior AND mag >= 28, "smooth lift recovery").
        SET prior TO mag.
    }
}

FUNCTION mockPanel {
    PARAMETER nameText, initial, prefix.
    LOCAL state IS LIST(initial,0).
    RETURN LEXICON("HASFIELD",{ PARAMETER lbl. RETURN lbl = nameText. },
        "ALLFIELDS",LIST(prefix + nameText:TOLOWER + ", is Scalar"),
        "GETFIELD",{ PARAMETER lbl. RETURN state[0]. },
        "SETFIELD",{ PARAMETER lbl, val. SET state[0] TO val. SET state[1] TO state[1]+1. },
        "record",state).
}
LOCAL en IS "Authority Limiter".
LOCAL cn IS CHAR(20559)+CHAR(36716)+CHAR(31243)+CHAR(24230)+CHAR(38480)+CHAR(21046).
LOCAL leftTest IS mockPanel(en,85,"(settable) ").
LOCAL rightTest IS mockPanel(cn,81,"(settable) ").
LOCAL flapTest IS mockPanel(cn,100,"(settable) ").
LOCAL readOnlyTest IS mockPanel(en,45,"(get-only) ").
expect(NOT ovSetAuthority(LIST(leftTest,readOnlyTest),100) AND leftTest:record[1] = 0,
    "read-only group").
expect(ovGetAuthority(LIST(readOnlyTest)):LENGTH = 0, "no unsafe snapshot").
expect(NOT ovSetAuthority(LIST(mockPanel("Other",50,"(settable) ")),60), "unknown field").
GLOBAL hw IS LIST(0,0,0,LIST(leftTest,rightTest),LIST(flapTest)).
GLOBAL savedElev IS ovGetAuthority(hw[3]).
GLOBAL savedFlap IS ovGetAuthority(hw[4]).
GLOBAL authMode IS "".
GLOBAL authOK IS TRUE.
FUNCTION scheduleTest {
""", schedule, """
}
scheduleTest().
expect(authOK AND leftTest:record[0] = 100 AND rightTest:record[0] = 100, "entry authority").
SET taem TO TRUE.
scheduleTest().
scheduleTest().
expect(leftTest:record[0] = 60 AND flapTest:record[0] = 75 AND leftTest:record[1] = 2,
    "TAEM authority or chatter").
SET pitchSat TO TRUE.
scheduleTest().
expect(rightTest:record[0] = 100 AND flapTest:record[0] = 100, "SAT authority").
expect(ovRestoreAuthority(hw[3],savedElev) AND ovRestoreAuthority(hw[4],savedFlap),
    "restore status").
expect(leftTest:record[0] = 85 AND rightTest:record[0] = 81 AND flapTest:record[0] = 100,
    "individual restore").
""", hud, """
GLOBAL rowsOut IS LIST().
ovHud("PRE-FLARE","27","AUTO",85000,84999.5,12.87,4200.4,-1100.3,0.2345,
    39.8,-108,359.9,-179.9,5026548,-2513274,-1250000,TRUE,-5026548,-2513274,
    "AUTO","CHECK","ACTIVE","CLOSED","MISSED APPROACH - PILOT TAKE OVER",
    39,-108,-19,0,-400,TRUE,TRUE,FALSE).
expect(rowsOut:LENGTH = 18 AND rowsOut[14]:STARTSWITH("PITCH SAT - HOLD AOA  CHECK AUTH")
    AND rowsOut[17]:STARTSWITH("DXD -400 m/s  SET TRAJ PROGRADE"), "simultaneous HUD alerts").
"""])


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
          {"available", "hasimpact", "impactpos", "settarget", "isvertwotwo",
           "retrograde", "prograde"}, "TR suffix mismatch")
    check(text.count("set addons:tr:prograde to true.") == 1 and
          "set addons:tr:retrograde" not in text, "TR Boolean assignment")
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
        check(v in declared or v in ("ship", "addons"), "undeclared SET " + v)
    aero = files["lib/ov100_aero.ks"]
    for name, args in (("ovGetAuthority", "surfaces"), ("ovSetAuthority", "surfaces, pct")):
        check(f"FUNCTION {name} {{\n    PARAMETER {args}." in aero, "bad signature " + name)
    for part in ("elevon1", "elevon2", "bodyFlap"):
        check(f'"benjee10.shuttle.{part}"' in aero, "missing pitch surface " + part)
    check("RETURN LIST(fins, bays, chutes, elevons, flaps)." in aero, "hardware order")
    wind = "".join(aero[:aero.index("GLOBAL FUNCTION ovAtt")].split())
    for expr in ("axes:TOPVECTOR*COS(bankCmd)+axes:STARVECTOR*SIN(bankCmd)",
                 "axes:VECTOR*COS(alpha)+liftAxis*SIN(alpha)",
                 "liftAxis*COS(alpha)-axes:VECTOR*SIN(alpha)"):
        check(expr in wind, "wind frame mismatch " + expr)
    label = aero[aero.index("FUNCTION ovAuthorityLabel"):aero.index("FUNCTION ovGetAuthority")]
    for fragment in ('"Authority Limiter"', 'panel:HASFIELD(label)', 'panel:ALLFIELDS',
                     'STARTSWITH("(settable) " + label:TOLOWER + ",")',
                     'CHAR(20559)+CHAR(36716)+CHAR(31243)+CHAR(24230)+CHAR(38480)+CHAR(21046)'):
        check(fragment in label, "authority label guard " + fragment)
    hud = files["lib/ov100_hud.ks"]
    check(re.findall(r"ovRow\((\d+),", hud) == list(map(str, range(18))) and
          's:PADRIGHT(39):SUBSTRING(0,39) AT(0,rowNum)' in hud, "HUD bounds")
    for msg in ("SET TRAJ PROGRADE", "PITCH SAT - HOLD AOA", "DXD ", "CHECK AUTH"):
        check(msg in hud, "missing alert " + msg)
    check("if pitchsat or ha >= ovtop" in text and
          "if pitchsat { set bankcap to min(25, bankcap)." in text, "SAT overrides")
    check(text.count("ovrestoreauthority(hw[") == 2, "restore on both exits")
    conf = files["lib/ov100_config.ks"]
    for item in ("ovRadius IS 1600000.", "ovTop IS 80000.", "ovField IS 318.",
                 "ovEast IS LATLNG(0.01779, -91.84733).",
                 "ovWest IS LATLNG(0.01779, -91.75900).",
                 "ovBankMax IS 88.", "ovBankInvMax IS 108.", "ovDxTau IS 2.5."):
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
    banks = sorted(set(range(-180,181,5)) | set(range(-108,109)))
    for bank in banks:
        for alpha in (0,10,22,30,39,40):
            # Orthonormal wind frame in forward/right/up component order.
            c, s = cos(rad(alpha)), sin(rad(alpha))
            t, u = sin(rad(bank)), cos(rad(bank))
            nose, top = (c,s*t,s*u), (-s,c*t,c*u)
            check(abs(sum(x*y for x,y in zip(nose,top))) < 1e-10, "frame orthogonality")
            check(abs(deg(atan2(-top[0],nose[0]))-alpha) < 1e-8, "AoA sign")
            check(abs(deg(atan2(top[1],top[2]))-bank) < 1e-8, "bank sign")
            # Positive AoA is measured toward the rolled lift axis, not
            # planetary up. Beyond 90 degrees both nose and lift tilt down.
            check(abs(deg(atan2(nose[1]*t + nose[2]*u, nose[0]))-alpha) < 1e-8,
                  "nose relative to velocity in banked pitch plane")
            if 90 < abs(bank) <= cfg["ovBankInvMax"]:
                check(u < 0 and top[2] < 0 and (not alpha or nose[2] < 0), "lift-down sign")
    print(f"PASS {len(banks)*6} wind frames, including +/-91 through +/-108 deg")


def check_patch():
    check(PATCH.resolve() == PATCH and PATCH.is_file(), "missing or redirected MM patch")
    mm = scan(PATCH.read_text(encoding="ascii"), PATCH.name)
    expected = """@PART[benjee10_shuttle_forwardFuselage]:HAS[!MODULE[kOSProcessor]]:NEEDS[kOS]:AFTER[kOS]
    { MODULE { name = kOSProcessor diskSpace = 250000 ECPerBytePerSecond = 0
    ECPerInstruction = 0.000004 bootFile = /boot/ov100_gpc.ks KOSNameTag = OV100_GPC }
    @MODULE[KOSNameTag] { %nameTag = OV100_GPC } }"""
    check(mm.split() == expected.split(), "MM selector or values")
    check(len(re.findall(r"(?m)^\s*[\w%]+ = \S+\s*$", mm)) == 7, "MM line boundaries")
    print("PASS guarded MM patch")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-patch", action="store_true",
                        help="also read the external OV100 ModuleManager patch")
    args = parser.parse_args()
    check(ARCHIVE == ROOT / "Ships/Script", "archive root")
    for file in [ARCHIVE / name for name in FILES] + [Path(__file__).resolve()]:
        check(file.resolve() == file and file.is_file(), f"missing or redirected: {file}")
    check({p.relative_to(ARCHIVE).as_posix() for p in ARCHIVE.rglob("*.ks")} == set(FILES),
          "unexpected or missing .ks file")
    print("PASS scope and complete script inventory")
    if args.check_patch:
        check_patch()
    files = {f: scan((ARCHIVE/f).read_text(encoding="ascii"), f) for f in FILES}
    validate(files, compiler(flight_probes(files)))
    geometry(files["lib/ov100_config.ks"])


if __name__ == "__main__":
    main()
