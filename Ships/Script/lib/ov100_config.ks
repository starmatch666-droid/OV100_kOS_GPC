// SI units, degrees. One shared configuration per program context.
GLOBAL ovRadius IS 1600000.
GLOBAL ovTop IS 80000.
GLOBAL ovField IS 318.
// Named by direction of travel, not the geographical end.
GLOBAL ovEast IS LATLNG(0.01779, -91.84733).
GLOBAL ovWest IS LATLNG(0.01779, -91.75900).
GLOBAL ovAim IS 200.
GLOBAL ovGate IS 18000.
GLOBAL ovCG IS 3.5.       // COM above pavement with main wheels loaded.
GLOBAL ovOuter IS 14.
GLOBAL ovInner IS 3.
GLOBAL ovPre IS 650.
GLOBAL ovFlare IS 55.
GLOBAL ovVref IS 107.     // Surface m/s at the inner slope, dry orbiter.
GLOBAL ovGlideAlpha IS 7.  // Initial range-glide trim, tune from coast tests.
GLOBAL ovSink IS 1.6.
GLOBAL ovMaxPitch IS 11.5.
GLOBAL ovRollRate IS 11.
GLOBAL ovAlphaRate IS 2.8.
GLOBAL ovPitchRate IS 4.5.
GLOBAL ovBankMax IS 88.
GLOBAL ovBankInvMax IS 108.
GLOBAL ovDxTau IS 2.5.     // Seconds, raw TR station derivative at 2 Hz.
GLOBAL ovDxRateMax IS 400. // m/s before filtering.
GLOBAL ovDxJump IS 2500.   // m/s, reject a discontinuous impact solution.
GLOBAL ovDxDead IS 80.
GLOBAL ovDxGain IS 0.06.   // Degrees per m/s above deadband.
GLOBAL ovDxBoost IS 14.    // Magnitude only, never changes turn sense.
// First flight at 1x: D is relative to the gate 18 km before the threshold.
// Compare DXD, commanded/actual bank, AoA and Q through 50-40 km. Check
// skin and core temperature separately. Do not tune range during pitch SAT.
// If DXD chatters, raise ovDxTau first. For sustained creep with bank
// headroom and good AoA tracking, try a small increase in ovDxGain.
GLOBAL ovWheelGain IS 0.035.
GLOBAL ovPitchTs IS 2.6.
GLOBAL ovYawTs IS 3.0.
GLOBAL ovRollTs IS 2.3.
GLOBAL ovStopTime IS 1.6.
