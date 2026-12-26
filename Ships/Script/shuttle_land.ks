PARAMETER rwyChoice IS "AUTO".

RUNONCEPATH("0:/lib/ov100_config.ks").
RUNONCEPATH("0:/lib/ov100_geo.ks").
RUNONCEPATH("0:/lib/ov100_aero.ks").
RUNONCEPATH("0:/lib/ov100_guidance.ks").
RUNONCEPATH("0:/lib/ov100_hud.ks").

LOCAL FUNCTION ovFly {
    PARAMETER selection.
    WAIT UNTIL SHIP:UNPACKED.
    LOCAL choice IS ("" + selection):TOUPPER.
    IF choice = "9" { SET choice TO "09". }
    IF choice <> "AUTO" AND choice <> "09" AND choice <> "27" {
        PRINT "USE AUTO, 09 OR 27".
        RETURN.
    }
    IF ABS(SHIP:BODY:RADIUS - ovRadius) > 1 OR ABS(SHIP:BODY:ATM:HEIGHT - ovTop) > 1 {
        PRINT "INHIBIT - EXPECT JNSQ KERBIN".
        RETURN.
    }
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:STATUS = "LANDED"
        OR SHIP:STATUS = "PRELAUNCH" OR SHIP:STATUS = "SPLASHED" {
        PRINT "INHIBIT - SELECT AIRBORNE ORBITER".
        RETURN.
    }
    LOCAL hw IS ovHardware().
    LOCAL savedElev IS ovGetAuthority(hw[3]).
    LOCAL savedFlap IS ovGetAuthority(hw[4]).
    LOCAL authMode IS "".
    LOCAL authOK IS TRUE.
    LOCAL pitchSat IS FALSE.
    LOCAL lagSince IS -1.
    LOCAL clearSince IS -1.
    LOCAL bayState IS ovBay(hw[1]).
    LOCAL chuteState IS "READY".
    IF hw[2]:LENGTH <> 1 { SET chuteState TO "CHECK". }
    LOCAL sbModes IS LIST("AUTO","OPEN","SHUT").
    LOCAL sbIndex IS 0.
    LOCAL sbAuto IS FALSE.
    LOCAL sbState IS "INIT".
    LOCAL sbLast IS FALSE.
    LOCAL sbTime IS -100.
    LOCAL autoPick IS choice = "AUTO".
    LOCAL rw IS choice.
    IF autoPick { SET rw TO ovAuto(SHIP:GEOPOSITION, ovTrack(SHIP:VELOCITY:SURFACE)). }
    LOCAL threshold IS ovEast.
    LOCAL az IS 90.
    LOCAL strip IS ovRange(ovEast, ovWest).
    LOCAL aimGeo IS threshold.
    LOCAL entryGeo IS threshold.
    LOCAL changeRW IS TRUE.
    LOCAL trUpdate IS TRUE.
    LOCAL pred IS FALSE.
    LOCAL dx IS 0.
    LOCAL dy IS 0.
    LOCAL dxDot IS 0.
    LOCAL lastRawX IS 0.
    LOCAL trChecked IS FALSE.
    LOCAL trWarning IS FALSE.
    LOCAL trClock IS -100.
    LOCAL bankSense IS 1.
    LOCAL lastFlip IS -100.
    LOCAL taem IS FALSE.
    LOCAL finalLeg IS FALSE.
    LOCAL inFlare IS FALSE.
    LOCAL rollout IS FALSE.
    LOCAL contactAt IS -1.
    LOCAL tdVS IS 0.
    LOCAL tdX IS 0.
    LOCAL tdY IS 0.
    LOCAL vsFilt IS SHIP:VERTICALSPEED.
    LOCAL quitNow IS FALSE.
    LOCAL stopped IS FALSE.
    LOCAL bankCmd IS ovBank(SHIP:FACING).
    LOCAL alphaCmd IS 0.
    LOCAL pitchCmd IS 90 - VANG(SHIP:FACING:VECTOR, SHIP:UP:VECTOR).
    LOCAL headingCmd IS ovNose().
    LOCAL demand IS SHIP:FACING.
    LOCAL blend IS 0.
    IF SHIP:ALTITUDE < 10000 { SET blend TO 1. }
    LOCAL firstLoop IS TRUE.
    LOCAL hudClock IS -100.
    LOCAL bayClock IS TIME:SECONDS.
    LOCAL oldRCS IS RCS.
    LOCAL oldSAS IS SAS.
    LOCAL mgr IS STEERINGMANAGER.
    LOCAL oldGains IS LIST(mgr:PITCHTS,mgr:YAWTS,mgr:ROLLTS,
        mgr:MAXSTOPPINGTIME,mgr:ROLLCONTROLANGLERANGE).

    CLEARSCREEN.
    SAS OFF.
    SET SHIP:CONTROL:NEUTRALIZE TO TRUE.
    LOCK THROTTLE TO 0.
    BRAKES OFF.
    SET mgr:PITCHTS TO ovPitchTs.
    SET mgr:YAWTS TO ovYawTs.
    SET mgr:ROLLTS TO ovRollTs.
    SET mgr:MAXSTOPPINGTIME TO ovStopTime.
    SET mgr:ROLLCONTROLANGLERANGE TO 35.
    mgr:RESETPIDS().
    LOCK STEERING TO demand.
    LOCAL lastUT IS TIME:SECONDS.
    UNTIL quitNow OR stopped {
        LOCAL nowUT IS TIME:SECONDS.
        LOCAL dt IS ovClip(nowUT - lastUT, 0.001, 0.25).
        SET lastUT TO nowUT.
        IF SHIP <> KUNIVERSE:ACTIVEVESSEL OR NOT SHIP:UNPACKED OR SHIP:STATUS = "SPLASHED" {
            SET quitNow TO TRUE.
            BREAK.
        }
        UNTIL NOT TERMINAL:INPUT:HASCHAR {
            LOCAL keyHit IS TERMINAL:INPUT:GETCHAR:TOUPPER.
            IF keyHit = "Q" { SET quitNow TO TRUE. BREAK. }
            IF keyHit = "B" { SET sbIndex TO MOD(sbIndex + 1, 3). }
            IF (keyHit = "1" OR keyHit = "2") AND NOT rollout AND contactAt < 0 {
                SET autoPick TO FALSE.
                LOCAL newRW IS "09".
                IF keyHit = "2" { SET newRW TO "27". }
                IF newRW <> rw { SET rw TO newRW. SET changeRW TO TRUE. }
            }
        }
        IF quitNow { BREAK. }

        LOCAL ha IS SHIP:ALTITUDE.
        LOCAL ag IS ALT:RADAR.
        LOCAL h IS ha - ovField - ovCG.
        LOCAL vel IS SHIP:VELOCITY:SURFACE.
        LOCAL sp IS vel:MAG.
        LOCAL gs IS SHIP:GROUNDSPEED.
        LOCAL dyn IS SHIP:Q.
        LOCAL ma IS ovMach(sp, ha).
        LOCAL here IS SHIP:GEOPOSITION.
        LOCAL hd IS ovNose().
        LOCAL course IS ovTrack(vel).
        LOCAL gamma IS ARCTAN2(SHIP:VERTICALSPEED, MAX(1, gs)).
        LOCAL theta IS 90 - VANG(SHIP:FACING:VECTOR, SHIP:UP:VECTOR).
        LOCAL aa IS ARCTAN2(-VDOT(vel, SHIP:FACING:TOPVECTOR),
            VDOT(vel, SHIP:FACING:VECTOR)).
        LOCAL grounded IS SHIP:STATUS = "LANDED".
        IF firstLoop {
            SET alphaCmd TO ovClip(aa, -15, 45).
            SET firstLoop TO FALSE.
        }
        IF NOT taem AND ha < 22500 AND (ma <= 2.2 OR ha < 14500) {
            SET taem TO TRUE.
            IF autoPick { SET rw TO ovAuto(here, course). SET changeRW TO TRUE. }
            SET trUpdate TO TRUE.
            SET pred TO FALSE.
        }
        IF changeRW {
            SET inFlare TO FALSE.
            SET threshold TO ovEast.
            SET az TO 90.
            IF rw = "27" { SET threshold TO ovWest. SET az TO 270. }
            SET aimGeo TO ovDest(threshold, az, ovAim).
            SET entryGeo TO ovDest(threshold, az, -ovGate).
            SET finalLeg TO FALSE.
            SET pred TO FALSE.
            SET trUpdate TO TRUE.
            SET trClock TO -100.
            SET changeRW TO FALSE.
        }
        IF NOT pred { SET dxDot TO 0. }
        LOCAL pos IS ovFrame(threshold, az, here).
        LOCAL station IS pos[0].
        LOCAL xt IS pos[1].
        LOCAL dist IS ovRange(here, threshold).
        LOCAL remain IS ovAim - station.
        LOCAL pathRef IS ovPath(remain).
        LOCAL gsErr IS h - pathRef[0].
        LOCAL vTarget IS ovVref + ovClip((h-450)*0.023, 0, 360).
        LOCAL surplus IS gsErr + (sp^2 - vTarget^2) / 19.62.
        LOCAL alert IS "".
        LOCAL phaseName IS "ENTRY".
        LOCAL modeName IS "MAN".
        IF autoPick { SET modeName TO "AUTO". }

        // Touchdown sample is the last airborne filtered VS, not the zeroed
        // landed value. A bounce restarts confirmation, never fires a chute.
        IF NOT rollout {
            IF grounded {
                IF contactAt < 0 {
                    SET contactAt TO nowUT.
                    SET tdVS TO vsFilt.
                    SET tdX TO station.
                    SET tdY TO xt.
                }
                IF nowUT - contactAt >= 0.32 { SET rollout TO TRUE. }
            } ELSE {
                SET contactAt TO -1.
                SET vsFilt TO ovFilter(vsFilt, SHIP:VERTICALSPEED, dt, 0.22).
            }
        }
        IF nowUT - bayClock > 3 AND ha > 22000 {
            SET bayState TO ovBay(hw[1]).
            SET bayClock TO nowUT.
        }
        // Compare actual AoA with the previous slewed command, never the
        // full schedule step. Both timers require continuous evidence.
        LOCAL aoaLag IS alphaCmd - aa.
        IF NOT pitchSat {
            IF sp > 1400 AND ha < ovTop AND dyn > 0.005 AND aoaLag > 6 {
                IF lagSince < 0 { SET lagSince TO nowUT. }
                IF nowUT - lagSince > 0.6 { SET pitchSat TO TRUE. }
            } ELSE { SET lagSince TO -1. }
        } ELSE {
            IF aoaLag < 3 {
                IF clearSince < 0 { SET clearSince TO nowUT. }
            } ELSE { SET clearSince TO -1. }
            IF sp < 1200 OR (clearSince >= 0 AND nowUT - clearSince > 1) {
                SET pitchSat TO FALSE.
                SET lagSince TO -1.
                SET clearSince TO -1.
            }
        }
        IF pitchSat OR ha >= ovTop OR (ha > 42000 AND (dyn < 0.008 OR (dyn < 0.015 AND mgr:ANGLEERROR > 16))) {
            IF NOT RCS { RCS ON. }
        } ELSE IF ha < 32000 OR dyn > 0.015 {
            IF RCS { RCS OFF. }
        }
        // Write on transitions only. Reassert full travel on SAT entry.
        LOCAL wantedMode IS "ENTRY".
        LOCAL elevPct IS 100.
        LOCAL flapPct IS 100.
        IF pitchSat { SET wantedMode TO "SAT". }
        ELSE IF taem {
            SET wantedMode TO "TAEM".
            SET elevPct TO 60.
            SET flapPct TO 75.
        }
        IF wantedMode <> authMode {
            SET authMode TO wantedMode.
            SET authOK TO TRUE.
            IF savedElev:LENGTH = 0 { SET authOK TO FALSE. }
            ELSE IF NOT ovSetAuthority(hw[3], elevPct) { SET authOK TO FALSE. }
            IF savedFlap:LENGTH = 0 { SET authOK TO FALSE. }
            ELSE IF NOT ovSetAuthority(hw[4], flapPct) { SET authOK TO FALSE. }
        }
        IF trUpdate AND ADDONS:TR:AVAILABLE {
            ADDONS:TR:SETTARGET(aimGeo).
            SET trUpdate TO FALSE.
        }
        // TR impact is a range proxy, not a prediction of the next bank.
        // Project onto the same runway frame as the aircraft, low-pass at 2 Hz.
        IF nowUT - trClock >= 0.5 {
            LOCAL interval IS nowUT - trClock.
            SET trClock TO nowUT.
            LOCAL validFix IS FALSE.
            LOCAL resetTR IS FALSE.
            SET trWarning TO FALSE.
            IF ADDONS:TR:AVAILABLE {
                // kOS 1.6.0.1 exposes Boolean SetSuffix fields on TR 2.2+.
                // Leave custom mixed profiles and later pilot choices alone.
                IF ADDONS:TR:ISVERTWOTWO {
                    SET trWarning TO ADDONS:TR:RETROGRADE.
                    IF NOT trChecked AND NOT taem {
                        SET trChecked TO TRUE.
                        IF trWarning {
                            SET ADDONS:TR:PROGRADE TO TRUE.
                            SET resetTR TO TRUE.
                            SET trWarning TO ADDONS:TR:RETROGRADE OR NOT ADDONS:TR:PROGRADE.
                        }
                    }
                } ELSE { SET trWarning TO TRUE. }
                IF NOT taem AND NOT trWarning AND NOT resetTR AND ADDONS:TR:HASIMPACT {
                    LOCAL ip IS ovFrame(threshold, az, ADDONS:TR:IMPACTPOS).
                    LOCAL rawX IS ip[0] + ovGate.
                    IF pred AND interval <= 2 {
                        LOCAL deltaX IS rawX - lastRawX.
                        IF ABS(deltaX) <= ovDxJump * interval {
                            SET dxDot TO ovDxRate(dxDot, deltaX, interval).
                            SET dx TO ovFilter(dx, rawX, interval, 2).
                            SET dy TO ovFilter(dy, ip[1], interval, 2).
                            SET validFix TO TRUE.
                        }
                    } ELSE {
                        SET dxDot TO 0.
                        SET dx TO rawX.
                        SET dy TO ip[1].
                        SET validFix TO TRUE.
                    }
                    SET lastRawX TO rawX.
                }
            }
            SET pred TO validFix.
            IF NOT pred { SET dxDot TO 0. }
        }

        LOCAL bankGoal IS 0.
        LOCAL bankCap IS ovBankMax.
        LOCAL alphaGoal IS ovSchedule(sp).
        LOCAL pitchGoal IS theta.
        LOCAL hdGoal IS hd.
        LOCAL windOK IS gs > 5 AND sp > 10.
        IF NOT taem {
            IF ha >= ovTop {
                SET phaseName TO "PRE-EI".
                SET alphaGoal TO 39.
                SET sbAuto TO FALSE.
            } ELSE {
                LOCAL miss IS ovWrap(ovBearing(here, entryGeo) - course).
                SET bankGoal TO ovClip(miss * 0.75, -25, 25).
                IF pred {
                    LOCAL band IS ovClip(0.045 * dist, 1800, 32000).
                    LOCAL magnitude IS ovRangeBank(dx, dxDot, dist).
                    // Right-positive impact error calls for a left turn
                    // on an aligned arrival. Reverse the sense if outbound.
                    LOCAL sideErr IS dy.
                    IF COS(course-az) < 0 { SET sideErr TO -dy. }
                    IF NOT pitchSat AND ABS(sideErr) > band AND nowUT - lastFlip > 9
                        AND bankCmd * bankSense >= 0 {
                        LOCAL wanted IS 1.
                        IF sideErr > 0 { SET wanted TO -1. }
                        IF wanted <> bankSense {
                            SET bankSense TO wanted.
                            SET lastFlip TO nowUT.
                        }
                    }
                    IF ABS(sideErr) > band {
                        SET magnitude TO MAX(magnitude, MIN(30, ABS(miss)*0.8)).
                    }
                    SET bankGoal TO magnitude * bankSense.
                    IF ABS(miss) > 65 { SET bankGoal TO ovClip(miss, -52, 52). }
                    SET alphaGoal TO ovClip(alphaGoal + ovClip(dx/50000, -1, 1), 9, 40).
                }
                LOCAL entryBank IS ovEntryBank(bankGoal, bankSense, pred, dx,
                    SHIP:VERTICALSPEED, ha, dyn, gamma, pitchSat).
                SET bankGoal TO entryBank[0].
                SET bankCap TO entryBank[1].
                IF sp > 1500 AND (dyn > 0.32 OR gamma < -13) {
                    SET alphaGoal TO MAX(38, alphaGoal).
                    SET bankCap TO 22.
                    SET bankGoal TO ovClip(bankGoal, -22, 22).
                    SET alert TO "ENTRY LOAD - LIFT UP".
                }
                IF ma < 2.6 AND pred AND dx > 12000 AND dyn < 0.45 { SET sbAuto TO TRUE. }
                IF ma > 2.8 OR NOT pred OR dx < 4000 OR dyn >= 0.45 { SET sbAuto TO FALSE. }
            }
        } ELSE IF NOT rollout {
            SET phaseName TO "TAEM/HAC".
            IF NOT finalLeg AND station > -12500 AND station < ovAim
                AND ABS(xt) < 1800 AND ABS(ovWrap(course-az)) < 38 {
                SET finalLeg TO TRUE.
            }
            IF NOT GEAR AND (h < 450 OR dist < 3500 OR ag < 400) { GEAR ON. }
            LOCAL guidanceAz IS az.
            IF finalLeg {
                SET phaseName TO "FINAL".
                SET guidanceAz TO ovLine(az, xt, sp, h).
            } ELSE {
                LOCAL corridor IS ovClip((-station - 9000)*0.17, 800, 6500).
                IF xt > corridor { SET bankSense TO -1. }
                IF xt < -corridor { SET bankSense TO 1. }
                SET guidanceAz TO ovCapture(here, threshold, az, station, xt,
                    h, sp, surplus, bankSense).
                // Avoid a low-altitude turn back to an already passed field.
                IF h < 900 AND (station > ovAim OR ABS(ovWrap(guidanceAz-course)) > 75) {
                    SET guidanceAz TO course.
                    SET alert TO "MISSED APPROACH - PILOT TAKE OVER".
                }
            }
            LOCAL hdErr IS ovWrap(guidanceAz - course).
            LOCAL limitBank IS ovBankLimit(h, finalLeg).
            SET bankGoal TO ovClip(hdErr * 1.45, -limitBank, limitBank).
            // Coordinated bank does most of the turning. Limit direct yaw.
            SET hdGoal TO course + ovClip(hdErr * 0.22, -3, 3).
            IF finalLeg AND h < 250 {
                SET hdGoal TO course + ovClip(ovWrap(az-course), -4, 4).
            }
            // Radar measures terrain, which can lie well below the extended
            // runway. Allow that offset only inside an aligned final corridor.
            LOCAL nearAxis IS dist < 3500 AND ABS(xt) < 400 AND ABS(ovWrap(course-az)) < 35.
            LOCAL radarOK IS ag < ovFlare + 45 OR (finalLeg AND ag >= h AND ag <= ha + 5).
            LOCAL flareReady IS inFlare OR (nearAxis AND radarOK AND h < ovFlare + 20).
            LOCAL deep IS ovMix(pathRef[1], 16, ovSmooth((h-3500)/4500)).
            SET pitchGoal TO ovPitch(deep, gsErr, sp, vTarget, gamma, h, vsFilt, remain, flareReady).
            IF surplus < -900 AND h > ovPre AND sp > 100 {
                SET pitchGoal TO MAX(pitchGoal, gamma + ovClip(ovGlideAlpha + (-8-gamma)*0.45, 3, 11)).
                SET pitchGoal TO MIN(pitchGoal, 4).
                SET bankGoal TO ovClip(bankGoal, -23, 23).
                SET alert TO "LOW ENERGY - RANGE GLIDE".
            }
            IF surplus > MAX(180, 0.12*h) AND sp > vTarget - 6 { SET sbAuto TO TRUE. }
            IF surplus < MAX(35, 0.04*h) OR sp < vTarget - 12 OR sp < 95 { SET sbAuto TO FALSE. }
            IF h < ovPre AND finalLeg { SET phaseName TO "PRE-FLARE". }
            // Both runway height and terrain must agree near the runway.
            IF flareReady AND h < ovFlare {
                SET inFlare TO TRUE.
            }
            IF inFlare OR grounded {
                SET phaseName TO "FLARE".
                SET bankGoal TO 0.
                SET sbAuto TO FALSE.
                SET hdGoal TO az.
                IF grounded { SET pitchGoal TO MAX(0, theta). }
            }
            IF h < 100 AND NOT inFlare AND NOT finalLeg {
                SET bankGoal TO 0.
                SET hdGoal TO course.
                SET alert TO "OFF PATH - PILOT TAKE OVER".
            }
        }
        IF rollout {
            SET phaseName TO "ROLLOUT".
            SET vsFilt TO SHIP:VERTICALSPEED.
            SET bankGoal TO 0.
            SET pitchGoal TO 0.
            SET hdGoal TO az.
            SET sbAuto TO TRUE.
            IF grounded {
                IF chuteState = "READY" OR chuteState = "HOLD" {
                    SET chuteState TO ovChute(hw[2]).
                }
                IF NOT BRAKES AND (theta < 3 OR gs < 80) { BRAKES ON. }
                LOCAL steerErr IS ovWrap(az - hd) - ovClip(xt*0.12, -4, 4).
                LOCAL wheelLim IS ovMix(0.45, 0.10, gs/90).
                SET SHIP:CONTROL:WHEELSTEER TO ovClip(steerErr*ovWheelGain, -wheelLim, wheelLim).
                IF gs < 1 { SET stopped TO TRUE. }
            } ELSE {
                SET SHIP:CONTROL:WHEELSTEER TO 0.
                BRAKES OFF.
                SET pitchGoal TO MAX(0, theta).
            }
        }
        IF sp < 95 AND NOT rollout { SET sbAuto TO FALSE. }
        LOCAL sbWant IS sbAuto.
        IF sbIndex = 1 { SET sbWant TO TRUE. }
        IF sbIndex = 2 { SET sbWant TO FALSE. }
        IF (sbLast <> sbWant OR sbState = "INIT" OR (sbState = "CHECK" AND nowUT-sbTime > 5)) AND
            (nowUT - sbTime > 2 OR sbIndex <> 0 OR rollout OR sp < 95 OR inFlare) {
            SET sbTime TO nowUT.
            SET sbLast TO sbWant.
            SET sbState TO "SHUT".
            IF sbWant { SET sbState TO "OPEN". }
            IF NOT ovBrake(hw[0], sbWant) { SET sbState TO "CHECK". }
        }

        // Limit commands in simulation seconds, independent of terminal rate.
        // Remove unsafe targets immediately. ovLimitAtt still rate-limits
        // the physical roll request while returning from an inverted bank.
        IF pitchSat { SET bankCap TO MIN(25, bankCap). }
        SET bankCmd TO ovClip(ovSlew(bankCmd, bankGoal, ovRollRate, dt), -bankCap, bankCap).
        SET alphaCmd TO ovSlew(alphaCmd, alphaGoal, ovAlphaRate, dt).
        LOCAL pitchRate IS ovPitchRate.
        IF rollout { SET pitchRate TO 1.7. }
        SET pitchCmd TO ovSlew(pitchCmd, pitchGoal, pitchRate, dt).
        SET headingCmd TO headingCmd + ovClip(ovWrap(hdGoal-headingCmd), -6*dt, 6*dt).
        LOCAL req IS ovAtt(headingCmd, pitchCmd, bankCmd).
        IF taem { SET blend TO MIN(1, blend + dt/6). }
        IF windOK AND blend < 1 AND NOT rollout {
            SET req TO ovBlend(ovWind(vel, alphaCmd, bankCmd), req, ovSmooth(blend)).
        }
        // Suppress single-tick jumps if the velocity frame changes abruptly.
        SET demand TO ovLimitAtt(demand, req, dt).
        IF nowUT - hudClock >= 0.4 {
            SET hudClock TO nowUT.
            IF sbState = "CHECK" { SET alert TO "CHECK BOTH RUDDER PANELS". }
            IF sp < 95 AND NOT rollout { SET alert TO "LOW SPEED - CHECK PITCH". }
            IF sbIndex = 1 AND sp < 95 AND NOT rollout { SET alert TO "LOW SPEED - SB FORCED OPEN". }
            IF bayState <> "CLOSED" AND NOT taem { SET alert TO "CHECK PAYLOAD BAY BEFORE ENTRY". }
            IF bayState = "OPEN" AND NOT taem { SET alert TO "WARNING - PAYLOAD BAY OPEN". }
            ovHud(phaseName,rw,modeName,ha,ag,ma,sp,vsFilt,dyn,aa,ovBank(SHIP:FACING),
                hd,course,dist,xt,gsErr,pred,dx,dy,sbModes[sbIndex],sbState,
                chuteState,bayState,alert,alphaCmd,bankCmd,pitchCmd,blend,
                dxDot,pitchSat,trWarning,authOK).
        }
        WAIT 0.
    }

    UNLOCK STEERING.
    UNLOCK THROTTLE.
    SET SHIP:CONTROL:WHEELSTEER TO 0.
    SET SHIP:CONTROL:NEUTRALIZE TO TRUE.
    SET mgr:PITCHTS TO oldGains[0].
    SET mgr:YAWTS TO oldGains[1].
    SET mgr:ROLLTS TO oldGains[2].
    SET mgr:MAXSTOPPINGTIME TO oldGains[3].
    SET mgr:ROLLCONTROLANGLERANGE TO oldGains[4].
    mgr:RESETPIDS().
    LOCAL restoredElev IS ovRestoreAuthority(hw[3], savedElev).
    LOCAL restoredFlap IS ovRestoreAuthority(hw[4], savedFlap).
    IF stopped {
        BRAKES ON.
        LOCAL stoppedAt IS ovFrame(threshold,az,SHIP:GEOPOSITION).
        ovReport(rw,tdVS,tdX,tdY,stoppedAt[0],stoppedAt[1],strip,chuteState).
    } ELSE {
        IF oldRCS { RCS ON. } ELSE { RCS OFF. }
        IF oldSAS { SAS ON. }
        CLEARSCREEN.
        PRINT "OV-100 DISENGAGED - PILOT CONTROL".
        PRINT "CHECK THROTTLE, GEAR, BRAKES AND SB.".
    }
    IF NOT restoredElev OR NOT restoredFlap { PRINT "CHECK PITCH AUTHORITY RESTORE". }
}

ovFly(rwyChoice).
