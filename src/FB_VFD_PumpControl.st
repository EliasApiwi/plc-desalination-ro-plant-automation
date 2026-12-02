(*
    FB_VFD_PumpControl.st
    ------------------------------------------------------------------
    Wraps one variable-frequency-driven pump.

    States (E_PumpState)
        PUMP_IDLE           ready, drive disabled
        PUMP_STARTING       contactor closed, run command, speed ramping up
        PUMP_RUNNING        run feedback present, hours counted
        PUMP_STOPPING       speed ramped down, then run command removed
        PUMP_FAULT          latched trip, reset required
        PUMP_MAINTENANCE    field isolator open, pump unavailable

    Protection
        - run-feedback timeout while starting (ALM_START_TIMEOUT)
        - run feedback lost while running (ALM_VFD_FAULT)
        - drive fault, over-current, over-temperature (ALM_VFD_FAULT)
        - dry run: flow below rMinFlow_m3h for rDryRunDelay_s while running
          (ALM_DRYRUN) - running with no flow destroys the mechanical seal
        - suction level lost (ALM_LOW_LEVEL)
        - ESD (ALM_ESD) trips the drive and drops the input contactor at once

    All timers are REAL second counters advanced by rCycleTime_s, so the
    block behaves identically in a 10 ms, 100 ms or 1 s task and can be
    simulated without vendor timer libraries.
*)

FUNCTION_BLOCK FB_VFD_PumpControl
VAR_INPUT
    (* Commands *)
    xStartCmd          : BOOL;
    xStopCmd           : BOOL;
    xResetCmd          : BOOL;
    xESD               : BOOL;
    xMaintenanceOk     : BOOL := TRUE;
    xSuctionLevelOk    : BOOL := TRUE;
    eRole              : E_PumpRole := ROLE_STANDBY;

    (* Drive feedback *)
    xDriveReady        : BOOL;
    xDriveRunning      : BOOL;
    xDriveFault        : BOOL;
    rSpeedAct_Hz       : REAL;
    rMotorCurrent_A    : REAL;
    rDriveTemp_degC    : REAL;

    (* Process feedback *)
    rDischargeFlow_m3h : REAL;
    xFlowValid         : BOOL := TRUE;

    (* Parameters *)
    rSpeedSetpoint_Hz  : REAL := 45.0;
    rMinSpeed_Hz       : REAL := 20.0;
    rMaxSpeed_Hz       : REAL := 50.0;
    rRampRate_Hz_s     : REAL := 5.0;
    rMinFlow_m3h       : REAL := 5.0;
    rDryRunDelay_s     : REAL := 5.0;
    rStartTimeout_s    : REAL := 20.0;
    rStopTimeout_s     : REAL := 10.0;
    rMaxDriveTemp_degC : REAL := 85.0;
    rMaxMotorCurrent_A : REAL := 120.0;
    rCycleTime_s       : REAL := 0.1;
    rPeerHours_h       : REAL := 0.0;
    rBalanceHyst_h     : REAL := 50.0;
END_VAR
VAR_OUTPUT
    stStatus           : ST_PumpStatus;
    xRunDrive          : BOOL;
    xEnableContactor   : BOOL;
    rSpeedRef_Hz       : REAL;
    xDryRunTrip        : BOOL;
    xFault             : BOOL;
    xDutyPreferred     : BOOL;
    eAlarm             : E_AlarmCode;
END_VAR
VAR
    eState             : E_PumpState;
    xFaultLatched      : BOOL;
    xResetMem          : BOOL;
    xStartMem          : BOOL;
    rStartElapsed_s    : REAL;
    rStopElapsed_s     : REAL;
    rDryElapsed_s      : REAL;
    rNoRunElapsed_s    : REAL;
    rSpeedRefInt_Hz    : REAL;
    tNow_s             : REAL;   (* running clock, used for alarm stamps *)
END_VAR

tNow_s := tNow_s + rCycleTime_s;

(* ------------------------------------------------------------------ *)
(* Trip evaluation. First cause wins and is latched until a reset.     *)
(* ------------------------------------------------------------------ *)
IF xESD THEN
    IF NOT xFaultLatched THEN
        stStatus.eLastAlarm := ALM_ESD;
    END_IF;
    xFaultLatched := TRUE;
END_IF;

IF xDriveFault OR (rMotorCurrent_A > rMaxMotorCurrent_A)
   OR (rDriveTemp_degC > rMaxDriveTemp_degC) THEN
    IF NOT xFaultLatched THEN
        stStatus.eLastAlarm := ALM_VFD_FAULT;
    END_IF;
    xFaultLatched := TRUE;
END_IF;

IF NOT xSuctionLevelOk THEN
    IF NOT xFaultLatched THEN
        stStatus.eLastAlarm := ALM_LOW_LEVEL;
    END_IF;
    xFaultLatched := TRUE;
END_IF;

IF xDryRunTrip THEN
    IF NOT xFaultLatched THEN
        stStatus.eLastAlarm := ALM_DRYRUN;
    END_IF;
    xFaultLatched := TRUE;
END_IF;

(* Reset needs a rising edge and all trip causes gone. *)
IF xResetCmd AND NOT xResetMem AND NOT xESD AND NOT xDriveFault
   AND xSuctionLevelOk THEN
    xFaultLatched  := FALSE;
    xDryRunTrip    := FALSE;
    stStatus.eLastAlarm := ALM_NONE;
END_IF;
xResetMem := xResetCmd;
eAlarm    := ALM_NONE;

(* ------------------------------------------------------------------ *)
(* State machine.                                                      *)
(* ------------------------------------------------------------------ *)
IF xFaultLatched THEN
    eState           := PUMP_FAULT;
    xRunDrive        := FALSE;
    xEnableContactor := FALSE;
    rSpeedRefInt_Hz  := 0.0;
    rDryElapsed_s    := 0.0;
    eAlarm           := stStatus.eLastAlarm;
ELSIF NOT xMaintenanceOk THEN
    eState           := PUMP_MAINTENANCE;
    xRunDrive        := FALSE;
    xEnableContactor := FALSE;
    rSpeedRefInt_Hz  := 0.0;
ELSE

CASE eState OF

PUMP_IDLE:
    xRunDrive        := FALSE;
    xEnableContactor := FALSE;
    rSpeedRefInt_Hz  := 0.0;
    rStartElapsed_s  := 0.0;
    rStopElapsed_s   := 0.0;
    rNoRunElapsed_s  := 0.0;
    IF xStartCmd AND NOT xStartMem THEN
        eState := PUMP_STARTING;
    END_IF;

PUMP_STARTING:
    (* Close the input contactor, then command the drive. *)
    xEnableContactor := TRUE;
    IF xDriveReady THEN
        xRunDrive := TRUE;
    ELSE
        xRunDrive := FALSE;
    END_IF;
    IF xRunDrive THEN
        rSpeedRefInt_Hz := MIN(rSpeedRefInt_Hz + rRampRate_Hz_s * rCycleTime_s,
                               MIN(rSpeedSetpoint_Hz, rMaxSpeed_Hz));
    END_IF;
    rStartElapsed_s := rStartElapsed_s + rCycleTime_s;
    IF xDriveRunning AND (rSpeedAct_Hz >= rMinSpeed_Hz) THEN
        eState := PUMP_RUNNING;
        rStartElapsed_s := 0.0;
    ELSIF rStartElapsed_s >= rStartTimeout_s THEN
        stStatus.eLastAlarm := ALM_START_TIMEOUT;
        xFaultLatched := TRUE;
    END_IF;
    IF xStopCmd THEN
        eState := PUMP_STOPPING;
        rStopElapsed_s := 0.0;
    END_IF;

PUMP_RUNNING:
    xEnableContactor := TRUE;
    xRunDrive        := TRUE;
    rSpeedRefInt_Hz  := LIMIT(
        rMinSpeed_Hz,
        rSpeedRefInt_Hz + rRampRate_Hz_s * rCycleTime_s,
        MIN(rSpeedSetpoint_Hz, rMaxSpeed_Hz));

    (* Dry run: flow below the limit for longer than the delay. *)
    IF xFlowValid AND (rDischargeFlow_m3h < rMinFlow_m3h) THEN
        rDryElapsed_s := rDryElapsed_s + rCycleTime_s;
    ELSE
        rDryElapsed_s := 0.0;
    END_IF;
    IF rDryElapsed_s >= rDryRunDelay_s THEN
        xDryRunTrip := TRUE;
    END_IF;

    (* Run feedback lost although the drive is commanded. *)
    IF NOT xDriveRunning THEN
        rNoRunElapsed_s := rNoRunElapsed_s + rCycleTime_s;
        IF rNoRunElapsed_s >= 2.0 THEN
            stStatus.eLastAlarm := ALM_VFD_FAULT;
            xFaultLatched := TRUE;
        END_IF;
    ELSE
        rNoRunElapsed_s := 0.0;
    END_IF;

    IF xStopCmd OR NOT xStartCmd THEN
        eState := PUMP_STOPPING;
        rStopElapsed_s := 0.0;
    END_IF;

PUMP_STOPPING:
    xRunDrive := TRUE;
    (* Controlled stop: ramp down to minimum speed. *)
    rSpeedRefInt_Hz := MAX(0.0, rSpeedRefInt_Hz - rRampRate_Hz_s * rCycleTime_s);
    rStopElapsed_s  := rStopElapsed_s + rCycleTime_s;
    IF (rSpeedRefInt_Hz <= 0.5) OR (rStopElapsed_s >= rStopTimeout_s) THEN
        xRunDrive        := FALSE;
        rSpeedRefInt_Hz  := 0.0;
        xEnableContactor := FALSE;
        eState := PUMP_IDLE;
    END_IF;

PUMP_FAULT:
    xRunDrive        := FALSE;
    xEnableContactor := FALSE;
    rSpeedRefInt_Hz  := 0.0;
    eAlarm           := stStatus.eLastAlarm;

PUMP_MAINTENANCE:
    xRunDrive        := FALSE;
    xEnableContactor := FALSE;
    rSpeedRefInt_Hz  := 0.0;

END_CASE;
END_IF;

(* ------------------------------------------------------------------ *)
(* Running hours and start counter.                                    *)
(* ------------------------------------------------------------------ *)
IF xDriveRunning THEN
    stStatus.rHoursTotal_h := stStatus.rHoursTotal_h + rCycleTime_s / 3600.0;
END_IF;

IF (eState = PUMP_RUNNING) AND (stStatus.eState <> PUMP_RUNNING) THEN
    stStatus.iStartCount := stStatus.iStartCount + 1;
END_IF;

(* ------------------------------------------------------------------ *)
(* Runtime balancing: the pump with fewer hours asks to be the duty    *)
(* pump, with a hysteresis so the two drives do not fight.             *)
(* ------------------------------------------------------------------ *)
xDutyPreferred := stStatus.xAvailable
              AND (rPeerHours_h > stStatus.rHoursTotal_h + rBalanceHyst_h);

(* ------------------------------------------------------------------ *)
(* Publish.                                                            *)
(* ------------------------------------------------------------------ *)
stStatus.eState       := eState;
stStatus.eRole        := eRole;
stStatus.rSpeedRef_Hz := rSpeedRefInt_Hz;
stStatus.xRunning     := xDriveRunning;
stStatus.xFault       := xFaultLatched;
stStatus.xAvailable   := xMaintenanceOk AND NOT xFaultLatched;

rSpeedRef_Hz := rSpeedRefInt_Hz;
xFault       := xFaultLatched;
xStartMem    := xStartCmd;

END_FUNCTION_BLOCK
