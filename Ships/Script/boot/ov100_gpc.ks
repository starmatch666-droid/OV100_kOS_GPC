WAIT UNTIL SHIP:UNPACKED.
CLEARSCREEN.
LOCAL dq IS CHAR(34).
LOCAL cmd IS "RUNPATH(" + dq + "0:/shuttle_land.ks" + dq.
PRINT "OV-100 GPC    /    JNSQ KSC".
PRINT "STANDBY - PILOT HAS CONTROL".
PRINT "Deorbit first. Close payload bay.".
PRINT "Keep AA and MJ Smart A.S.S. OFF.".
PRINT "Use 1x and keep this ship active.".
PRINT cmd + ").".
PRINT cmd + ", " + dq + "09" + dq + ").".
PRINT cmd + ", " + dq + "27" + dq + ").".
