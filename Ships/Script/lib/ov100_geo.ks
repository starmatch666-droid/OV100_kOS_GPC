// kOS trigonometry is in degrees. All navigation is body-fixed.
GLOBAL FUNCTION ovClip {
    PARAMETER x, lo, hi.
    RETURN MAX(lo, MIN(hi, x)).
}

GLOBAL FUNCTION ovWrap {
    PARAMETER x.
    RETURN x - 360 * FLOOR((x + 180) / 360).
}

GLOBAL FUNCTION ovMix {
    PARAMETER a, b, t.
    RETURN a + (b - a) * ovClip(t, 0, 1).
}

GLOBAL FUNCTION ovSmooth {
    PARAMETER t.
    LOCAL u IS ovClip(t, 0, 1).
    RETURN u * u * (3 - 2 * u).
}

GLOBAL FUNCTION ovFilter {
    PARAMETER x, goal, dt, tau.
    RETURN ovMix(x, goal, dt / (tau + dt)).
}

GLOBAL FUNCTION ovSlew {
    PARAMETER x, goal, rate, dt.
    RETURN x + ovClip(goal - x, -rate * dt, rate * dt).
}

GLOBAL FUNCTION ovRange {
    PARAMETER a, b.
    LOCAL h IS SIN((b:LAT - a:LAT) / 2)^2
        + COS(a:LAT) * COS(b:LAT) * SIN((b:LNG - a:LNG) / 2)^2.
    RETURN 2 * ovRadius * CONSTANT:DEGTORAD * ARCSIN(SQRT(ovClip(h, 0, 1))).
}

GLOBAL FUNCTION ovBearing {
    PARAMETER a, b.
    LOCAL dl IS b:LNG - a:LNG.
    RETURN ARCTAN2(SIN(dl) * COS(b:LAT),
        COS(a:LAT) * SIN(b:LAT) - SIN(a:LAT) * COS(b:LAT) * COS(dl)).
}

GLOBAL FUNCTION ovDest {
    PARAMETER a, az, meters.
    LOCAL d IS meters / ovRadius * CONSTANT:RADTODEG.
    LOCAL phi IS ARCSIN(ovClip(SIN(a:LAT) * COS(d)
        + COS(a:LAT) * SIN(d) * COS(az), -1, 1)).
    LOCAL dl IS ARCTAN2(SIN(az) * SIN(d) * COS(a:LAT),
        COS(d) - SIN(a:LAT) * SIN(phi)).
    RETURN LATLNG(phi, ovWrap(a:LNG + dl)).
}

// [0] signed station from threshold, [1] right-positive cross-track.
GLOBAL FUNCTION ovFrame {
    PARAMETER origin, az, point.
    LOCAL d IS ovRange(origin, point) / ovRadius * CONSTANT:RADTODEG.
    LOCAL da IS ovBearing(origin, point) - az.
    LOCAL scaleM IS ovRadius * CONSTANT:DEGTORAD.
    RETURN LIST(scaleM * ARCTAN2(SIN(d) * COS(da), COS(d)),
        scaleM * ARCSIN(ovClip(SIN(d) * SIN(da), -1, 1))).
}

GLOBAL FUNCTION ovNose {
    LOCAL fwd IS SHIP:FACING:VECTOR.
    RETURN MOD(360 + ARCTAN2(VDOT(fwd, HEADING(90,0):VECTOR),
        VDOT(fwd, HEADING(0,0):VECTOR)),360).
}

GLOBAL FUNCTION ovTrack {
    PARAMETER vel.
    IF SHIP:GROUNDSPEED < 2 { RETURN ovNose(). }
    RETURN ARCTAN2(VDOT(vel, HEADING(90, 0):VECTOR),
        VDOT(vel, HEADING(0, 0):VECTOR)).
}

// Estimated Mach for scheduling, never divide by a vacuum sound speed.
GLOBAL FUNCTION ovMach {
    PARAMETER spd, h.
    LOCAL atmModel IS SHIP:BODY:ATM.
    LOCAL kelvin IS atmModel:ALTTEMP(ovClip(h, 0, ovTop - 1)).
    LOCAL sound IS SQRT(MAX(1, atmModel:ADBIDX * 8.31446 * kelvin
        / MAX(0.001, atmModel:MOLARMASS))).
    IF sound < 200 OR sound > 400 { SET sound TO 300. }
    RETURN spd / sound.
}
