// Use kOS's own starboard basis, avoiding a right-handed cross product.
// Roll the lift vector about velocity FIRST. Then rotate the nose toward it.
GLOBAL FUNCTION ovWind {
    PARAMETER vel, alpha, bankCmd.
    LOCAL axes IS LOOKDIRUP(vel, SHIP:UP:VECTOR).
    LOCAL liftAxis IS axes:TOPVECTOR * COS(bankCmd) + axes:STARVECTOR * SIN(bankCmd).
    RETURN LOOKDIRUP(axes:VECTOR * COS(alpha) + liftAxis * SIN(alpha),
        liftAxis * COS(alpha) - axes:VECTOR * SIN(alpha)).
}

GLOBAL FUNCTION ovAtt {
    PARAMETER az, theta, bankCmd.
    LOCAL axes IS HEADING(az, theta).
    LOCAL level IS LOOKDIRUP(axes:VECTOR, SHIP:UP:VECTOR).
    RETURN LOOKDIRUP(level:VECTOR,
        level:TOPVECTOR * COS(bankCmd) + level:STARVECTOR * SIN(bankCmd)).
}

GLOBAL FUNCTION ovBlend {
    PARAMETER a, b, w.
    RETURN LOOKDIRUP(a:VECTOR * (1-w) + b:VECTOR * w,
        a:TOPVECTOR * (1-w) + b:TOPVECTOR * w).
}

// Limit nose rotation and twist separately, including a 180-degree initial
// misalignment. VCRS and ANGLEAXIS both use Unity's axis convention.
GLOBAL FUNCTION ovLimitAtt {
    PARAMETER prior, goal, dt.
    LOCAL noseErr IS VANG(prior:VECTOR, goal:VECTOR).
    LOCAL turned IS prior.
    IF noseErr > 0.001 {
        LOCAL pivot IS VCRS(prior:VECTOR, goal:VECTOR).
        IF pivot:MAG < 0.00001 { SET pivot TO prior:TOPVECTOR. }
        SET turned TO ANGLEAXIS(MIN(15*dt,noseErr), pivot:NORMALIZED) * prior.
    }
    LOCAL twist IS ARCTAN2(VDOT(goal:TOPVECTOR, turned:STARVECTOR),
        VDOT(goal:TOPVECTOR, turned:TOPVECTOR)).
    IF noseErr > 90 { SET twist TO 0. }
    SET twist TO ovClip(twist, -ovRollRate*dt, ovRollRate*dt).
    RETURN LOOKDIRUP(turned:VECTOR, turned:TOPVECTOR * COS(twist)
        + turned:STARVECTOR * SIN(twist)).
}

GLOBAL FUNCTION ovBank {
    PARAMETER refDir.
    LOCAL level IS LOOKDIRUP(refDir:VECTOR, SHIP:UP:VECTOR).
    RETURN ARCTAN2(VDOT(refDir:TOPVECTOR, level:STARVECTOR),
        VDOT(refDir:TOPVECTOR, level:TOPVECTOR)).
}

// The save uses dots where part configs use underscores.
GLOBAL FUNCTION ovHardware {
    LOCAL fins IS LIST().
    LOCAL bays IS LIST().
    LOCAL chutes IS LIST().
    LOCAL backup IS LIST().
    FOR pt IN SHIP:PARTS {
        LOCAL pn IS pt:NAME:REPLACE("_", ".").
        IF pn = "benjee10.shuttle.rudder" {
            // Index on this part only. Some builds give both panels the same name.
            LOCAL idx IS 0.
            FOR mn IN pt:MODULES {
                IF mn = "SyncModuleControlSurface" OR mn = "ModuleControlSurface" {
                    fins:ADD(pt:GETMODULEBYINDEX(idx)).
                }
                SET idx TO idx + 1.
            }
        }
        IF pn = "benjee10.shuttle.midFuselage" AND pt:HASMODULE("ModuleAnimateGeneric") {
            bays:ADD(pt:GETMODULE("ModuleAnimateGeneric")).
        }
        IF pt:HASMODULE("RealChuteModule") {
            LOCAL canopy IS pt:GETMODULE("RealChuteModule").
            IF pn = "RC.radial" { chutes:ADD(canopy). }
            ELSE { backup:ADD(canopy). }
        }
    }
    // Never fire an ambiguous group of payload recovery systems.
    IF chutes:LENGTH = 0 AND backup:LENGTH = 1 { SET chutes TO backup. }
    RETURN LIST(fins, bays, chutes).
}

// GUI labels are localized. CHAR keeps all source and terminal text ASCII.
// KSP #6001333, #6001338, #6001339. Use absolute commands, never toggle.
GLOBAL FUNCTION ovPanel {
    PARAMETER panel, opened.
    FOR label IN LIST("Deploy", CHAR(20559) + CHAR(36716)) {
        IF panel:HASFIELD(label) {
            IF panel:GETFIELD(label) = opened { RETURN TRUE. }
            // HASFIELD covers visibility, not editability. Skip read-only PAW controls.
            FOR desc IN panel:ALLFIELDS {
                IF desc:TOLOWER:STARTSWITH("(settable) " + label:TOLOWER + ",") {
                    panel:SETFIELD(label, opened).
                    RETURN panel:GETFIELD(label) = opened.
                }
            }
            BREAK.
        }
    }
    LOCAL labels IS LIST("Retract", "ActionRetract", CHAR(25910) + CHAR(22238)).
    IF opened { SET labels TO LIST("Extend", "ActionExtend", CHAR(20280) + CHAR(20986)). }
    FOR label IN labels {
        IF CAREER:CANDOACTIONS AND panel:HASACTION(label) {
            panel:DOACTION(label, TRUE).
            RETURN TRUE.
        }
    }
    RETURN FALSE.
}

GLOBAL FUNCTION ovBrake {
    PARAMETER fins, opened.
    IF fins:LENGTH <> 2 { RETURN FALSE. }
    LOCAL countOk IS 0.
    FOR panel IN fins {
        IF ovPanel(panel, opened) { SET countOk TO countOk + 1. }
    }
    IF countOk = 2 AND fins:LENGTH = 2 { RETURN TRUE. }
    // Fail closed if only one side responds.
    IF opened {
        FOR panel IN fins { ovPanel(panel, FALSE). }
    }
    RETURN FALSE.
}

GLOBAL FUNCTION ovBay {
    PARAMETER bays.
    LOCAL known IS bays:LENGTH > 0.
    FOR bay IN bays {
        IF bay:HASHIDDENFIELD("animTime") {
            IF bay:GETHIDDENFIELD("animTime") < 0.995 { RETURN "OPEN". }
        } ELSE IF bay:HASEVENT("Close") OR bay:HASEVENT(CHAR(20851)+CHAR(38381)) {
            RETURN "OPEN".
        } ELSE IF NOT (bay:HASEVENT("Open") OR bay:HASEVENT(CHAR(25171)+CHAR(24320))) {
            SET known TO FALSE.
        }
    }
    IF known { RETURN "CLOSED". }
    RETURN "CHECK".
}

GLOBAL FUNCTION ovChute {
    PARAMETER chutes.
    IF SHIP:STATUS <> "LANDED" OR SHIP:GROUNDSPEED <= 5 { RETURN "HOLD". }
    IF chutes:LENGTH <> 1 { RETURN "CHECK". }
    LOCAL canopy IS chutes[0].
    IF canopy:HASHIDDENFIELD("staged") {
        IF canopy:GETHIDDENFIELD("staged") { RETURN "ACTIVE". }
    }
    LOCAL cn IS CHAR(23637)+CHAR(24320)+CHAR(38477)+CHAR(33853)+CHAR(20254).
    FOR label IN LIST("Deploy chute", cn, "ActionDeploy") {
        IF canopy:HASEVENT(label) {
            canopy:DOEVENT(label).
            RETURN "SENT".
        }
        IF CAREER:CANDOACTIONS AND canopy:HASACTION(label) {
            canopy:DOACTION(label, TRUE).
            RETURN "SENT".
        }
    }
    RETURN "CHECK".
}
