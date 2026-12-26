// Exactly 39 columns on rows 0..17. Leave both bottom rows unused.
GLOBAL FUNCTION ovRow {
    PARAMETER rowNum, s.
    PRINT s:PADRIGHT(39):SUBSTRING(0,39) AT(0,rowNum).
}

GLOBAL FUNCTION ovHud {
    PARAMETER phaseName, rw, modeName, ha, ag, ma, sp, vv, dyn,
        aa, rollNow, hd, course, dist, xt, gsErr, pred, dx, dy,
        sbMode, sbState, chuteState, bayState, alert, cmdA, cmdB, cmdP, blend,
        dxDot, pitchSat, trWarning, authOK.
    ovRow(0, "OV-100  | " + phaseName + "  KSC " + rw + " " + modeName).
    ovRow(1, "ALT " + ROUND(ha) + "   AGL " + ROUND(ag,1) + " m").
    ovRow(2, "MACH~ " + ROUND(ma,2) + "   SPD " + ROUND(sp,1) + " m/s").
    ovRow(3, "VS " + ROUND(vv,1) + "   Q " + ROUND(dyn,4) + " atm").
    ovRow(4, "AOA " + ROUND(aa,1) + "   BANK " + ROUND(rollNow,1)).
    ovRow(5, "HDG " + ROUND(hd,1) + "   TRK " + ROUND(MOD(course+360,360),1)).
    ovRow(6, "DIST " + ROUND(dist/1000,2) + " km  XTK " + ROUND(xt) + " m").
    ovRow(7, "GS-ERR " + ROUND(gsErr) + " m   (+ HIGH)").
    LOCAL trText IS "TR-ERR  -- / NAV ONLY".
    IF pred { SET trText TO "TR-ERR D " + ROUND(dx) + " X " + ROUND(dy) + " m". }
    ovRow(8, trText).
    LOCAL cmdText IS "CMD AOA " + ROUND(cmdA,1).
    IF blend > 0 AND blend < 1 { SET cmdText TO "BLEND " + ROUND(blend*100) + "%". }
    IF blend >= 1 { SET cmdText TO "CMD PITCH " + ROUND(cmdP,1). }
    ovRow(9, cmdText + "   BANK " + ROUND(cmdB,1)).
    ovRow(10, "SB " + sbMode + "/" + sbState + "   GEAR " + GEAR).
    ovRow(11, "CHUTE " + chuteState + "   RCS " + RCS).
    ovRow(12, "BAY " + bayState + "   BRAKES " + BRAKES).
    ovRow(13, alert).
    LOCAL guardText IS "".
    IF pitchSat { SET guardText TO "PITCH SAT - HOLD AOA". }
    IF NOT authOK { SET guardText TO guardText + "  CHECK AUTH". }
    ovRow(14, guardText).
    ovRow(15, "CTRL+C TO ABORT | NO HOTKEYS").
    ovRow(16, "AA / MJ SMART A.S.S. OFF     1x").
    LOCAL rateText IS "DXD --".
    IF pred { SET rateText TO "DXD " + ROUND(dxDot) + " m/s". }
    IF trWarning { SET rateText TO rateText + "  SET TRAJ PROGRADE". }
    ovRow(17, rateText).
}

GLOBAL FUNCTION ovReport {
    PARAMETER rw, tdVS, tdX, tdY, endX, endY, strip, chuteState.
    CLEARSCREEN.
    PRINT "OV-100  |  ROLLOUT COMPLETE".
    PRINT "KSC " + rw + "     " + SHIP:STATUS.
    PRINT "TOUCHDOWN VS  " + ROUND(tdVS,2) + " m/s".
    PRINT "THRESHOLD +   " + ROUND(tdX,1) + " m".
    PRINT "TD XTK (+R)   " + ROUND(tdY,1) + " m".
    PRINT "ROLLOUT AXIAL " + ROUND(endX-tdX,1) + " m".
    PRINT "STOP XTK      " + ROUND(endY,1) + " m".
    PRINT "REMAINING     " + ROUND(strip-endX,1) + " m".
    PRINT "CHUTE " + chuteState + "   BRAKES ON".
    IF tdX < 0 OR endX > strip OR ABS(endY) > 35 {
        PRINT "CHECK RUNWAY LIMITS".
    }
    PRINT "PILOT CONTROL".
}
