// Returns 09 for an eastbound arrival. Far out favor track over side.
// Near TAEM compare both threshold sides before committing to a runway.
GLOBAL FUNCTION ovAuto {
    PARAMETER here, course.
    LOCAL f IS ovFrame(ovEast, 90, here).
    LOCAL side IS ovClip((ovRange(ovEast, ovWest)/2 - f[0])/15000, -1, 1).
    LOCAL wt IS ovMix(0.9, 0.35, ovRange(here, ovEast)/200000).
    IF COS(course - 90) + wt * side >= 0 { RETURN "09". }
    RETURN "27".
}

GLOBAL FUNCTION ovSchedule {
    PARAMETER spd.
    IF spd > 1800 { RETURN 39. }
    IF spd > 1200 { RETURN ovMix(30, 39, (spd - 1200)/600). }
    IF spd > 750 { RETURN ovMix(22, 30, (spd - 750)/450). }
    IF spd > 420 { RETURN ovMix(14, 22, (spd - 420)/330). }
    RETURN ovMix(10, 14, (spd - 250)/170).
}

// Differentiate consecutive raw fixes, not a smoothing transient in dx.
// The caller rejects jumps and invalidates history on loss or frame changes.
GLOBAL FUNCTION ovDxRate {
    PARAMETER prior, deltaX, elapsed.
    IF elapsed <= 0 OR elapsed > 2 { RETURN 0. }
    LOCAL rawRate IS ovClip(deltaX / elapsed, -ovDxRateMax, ovDxRateMax).
    RETURN ovFilter(prior, rawRate, elapsed, ovDxTau).
}

GLOBAL FUNCTION ovRangeBank {
    PARAMETER dx, dxDot, dist.
    LOCAL baseBank IS MAX(0, 18 + 52 * dx / MAX(26000, dist*0.20)).
    LOCAL boost IS ovClip((dxDot - ovDxDead) * ovDxGain, 0, ovDxBoost).
    RETURN MIN(ovBankMax, baseBank + boost).
}

// [signed goal, absolute command limit]. A climbing skip needs no TR fix.
// Fade out lift-down before the hard gates. Rising Q or a steepening
// descent progressively restores lift, even with a large range error.
GLOBAL FUNCTION ovEntryBank {
    PARAMETER goal, sense, pred, dx, vv, ha, dyn, gamma, pitchSat.
    IF pitchSat { RETURN LIST(ovClip(goal,-25,25), 25). }
    LOCAL severe IS pred AND dx > 45000.
    LOCAL skipping IS vv > 5 AND ha > 42000.
    LOCAL cap IS ovBankMax.
    IF (severe OR skipping) AND dyn < 0.24 AND gamma > -9 AND ha > 38000 {
        LOCAL strength IS 0.
        IF severe { SET strength TO ovSmooth((dx-45000)/20000). }
        IF skipping { SET strength TO MAX(strength, ovSmooth((vv-5)/30)). }
        SET cap TO ovMix(ovBankMax, ovBankInvMax, strength * ovSmooth((ha-38000)/4000)).
        SET goal TO sense * cap.
    }
    LOCAL margin IS MIN(ovSmooth((0.24-dyn)/0.08), ovSmooth((gamma+9)/4)).
    SET cap TO ovMix(28, cap, margin).
    RETURN LIST(ovClip(goal, -cap, cap), cap).
}

// The first range is flown on a constant vertical acceleration roundout.
// Integrate a linear change of slope from 3 to 14 degrees above it.
// Returns [height above wheel contact plane, positive descent angle].
GLOBAL FUNCTION ovPath {
    PARAMETER remain.
    LOCAL innerGrad IS TAN(ovInner).
    LOCAL outerGrad IS TAN(ovOuter).
    LOCAL endGrad IS ovSink / ovVref.
    LOCAL roundLen IS 2 * ovFlare / (innerGrad + endGrad).
    LOCAL flatLen IS 200.
    LOCAL knee IS roundLen + flatLen.
    LOCAL kneeH IS ovFlare + flatLen * innerGrad.
    LOCAL span IS 2 * (ovPre - kneeH) / (innerGrad + outerGrad).
    LOCAL s IS MAX(0, remain).
    IF s < roundLen {
        LOCAL m IS ovMix(endGrad, innerGrad, s/roundLen).
        RETURN LIST(s * (endGrad + m)/2, ARCTAN(m)).
    }
    IF s < knee { RETURN LIST(ovFlare + (s - roundLen)*innerGrad, ovInner). }
    IF s < knee + span {
        LOCAL m IS ovMix(innerGrad, outerGrad, (s - knee)/span).
        RETURN LIST(kneeH + (s - knee)*(innerGrad + m)/2, ARCTAN(m)).
    }
    RETURN LIST(ovPre + (s - knee - span)*outerGrad, ovOuter).
}

// Continuous virtual HAC. Capture back along the extended centerline,
// progress to the aim point, then look past it to keep steering stable.
// Extra energy increases the lateral excursion, not the maximum bank.
GLOBAL FUNCTION ovCapture {
    PARAMETER here, threshold, az, station, xt, h, spd, surplus, sense.
    LOCAL look IS ovClip(spd * 19, 2800, 11500).
    LOCAL capture IS ovClip(station + look, -ovGate, ovAim).
    LOCAL wp IS ovDest(threshold, az, capture).
    LOCAL azCmd IS ovBearing(here, wp).
    LOCAL width IS 38 * ovSmooth((surplus - 800)/4500)
        * ovSmooth((h - 3200)/4000) * ovSmooth((-station - 12500)/10000).
    IF station > -5000 AND ABS(xt) < 2500 { SET azCmd TO az - ovClip(ARCTAN2(xt, look), -30, 30). }
    RETURN azCmd + sense * width.
}

GLOBAL FUNCTION ovLine {
    PARAMETER az, xt, spd, h.
    LOCAL cap IS ovMix(4, 24, h/1200).
    RETURN az - ovClip(ARCTAN2(xt, MAX(350, spd * 6)), -cap, cap).
}

GLOBAL FUNCTION ovBankLimit {
    PARAMETER h, finalLeg.
    LOCAL lim IS ovMix(5, 20, (h - 250)/600).
    IF NOT finalLeg { SET lim TO ovMix(lim, 48, (h - 1200)/3300). }
    RETURN lim * ovSmooth((h - ovFlare)/130).
}

// Height and energy errors shape the descent. Slow aircraft must lower
// the nose to recover speed, even when short. Positive GS error = high.
GLOBAL FUNCTION ovPitch {
    PARAMETER slope, gsErr, spd, vTarget, gamma, h, vsFilt, remain, flareReady.
    LOCAL trim IS ovClip(7.8 * (ovVref / MAX(70, spd))^2, 2.8, 10).
    LOCAL dive IS ovClip(gsErr / MAX(22, ABS(remain)*0.012), -8, 6).
    LOCAL slow IS ovClip((vTarget - spd)*0.095, -2.5, 6).
    LOCAL pathCmd IS ovClip(-slope - dive - slow, -21, -2).
    LOCAL cmdPitch IS pathCmd + trim + ovClip((pathCmd - gamma)*0.48, -4, 5).
    IF NOT flareReady { RETURN ovClip(cmdPitch, -19, ovMaxPitch). }
    // Fade from the geometric path into a vertical-speed loop at flare.
    LOCAL grad IS ovSink + (ovVref*TAN(ovInner) - ovSink)
        * ovClip(remain / (2*ovFlare/(TAN(ovInner)+ovSink/ovVref)), 0, 1).
    LOCAL sinkCmd IS ovClip(grad + 0.10*gsErr, ovSink, 6.5).
    SET sinkCmd TO ovMix(ovSink, sinkCmd, ovSmooth(h/18)).
    LOCAL roundPitch IS trim - ARCTAN2(sinkCmd, MAX(60, spd))
        + ovClip((-sinkCmd - vsFilt)*0.95, -3, 5).
    SET cmdPitch TO ovMix(cmdPitch, roundPitch, ovSmooth((ovFlare + 16 - h)/24)).
    RETURN ovClip(cmdPitch, -19, ovMaxPitch).
}
