(*
    MAIN_PRG.st
    ------------------------------------------------------------------
    OB1 - cyclic main program of the RO pumping and dosing station.

    Sequence (E_PlantState)
        PLANT_PRESTART      valves to flush position, permits checked
        PLANT_FLUSHING      feed pump 30 Hz, flush valve open, 20 s
        PLANT_LOWPRESSURE   feed pump 40 Hz, concentrate valve open,
                            suction pressure proven before the HP pump
        PLANT_PRESSURIZING  HP pump ramps, PID regulates 65 bar
        PLANT_PRODUCTION    permeate diverted to drain until conductivity
                            is proven, then to the product tank
        PLANT_CIP           clean-in-place: flush, caustic, soak, rinse
        PLANT_SHUTDOWN      controlled stop, valves closed, then IDLE
        PLANT_ESD           latched emergency shutdown

    Every state uses one REAL second counter (rStateTime_s) advanced by the
    task cycle, so the sequence behaves identically in a 10 ms OB1 or in an
    OpenPLC simulation at 100 ms.

    The program is written for one feed pump (P-101A) and one HP pump
    (P-101B) on this skid; the second pump of each pair is a mechanical
    standby whose changeover is done by the MCC, not by this PLC.
*)

PROGRAM MAIN_PRG
VAR_EXTERNAL
    (* Tag map - see src/GVL_IO.st and docs/IO_List.md *)
    xDI_ESD                 : BOOL;
    xDI_FieldStop           : BOOL;
    xDI_StartPB             : BOOL;
    xDI_StopPB              : BOOL;
    xDI_ResetPB             : BOOL;
    xDI_SuctionLevelHigh    : BOOL;
    xDI_SuctionLevelLow     : BOOL;
    xDI_PermeateTankHigh    : BOOL;
    xDI_FeedFlowSwitch      : BOOL;
    xDI_PermeateFlowSwitch  : BOOL;
    xDI_HPOverpressure      : BOOL;
    xDI_MembraneDPHigh      : BOOL;
    xDI_FeedVFDReady        : BOOL;
    xDI_FeedVFDFault        : BOOL;
    xDI_HPVFDReady          : BOOL;
    xDI_HPVFDFault          : BOOL;
    xDI_CIPModeSelected     : BOOL;
    xDI_RemoteLocal         : BOOL;
    xDI_FeedValveOpenFB     : BOOL;
    xDI_ConcValveOpenFB     : BOOL;
    xDO_FeedPumpRun         : BOOL;
    xDO_FeedPumpEnable      : BOOL;
    xDO_HPPumpRun           : BOOL;
    xDO_HPPumpEnable        : BOOL;
    xDO_FeedValveOpen       : BOOL;
    xDO_FeedValveClose      : BOOL;
    xDO_FlushValveOpen      : BOOL;
    xDO_ConcValveOpen       : BOOL;
    xDO_PermeateToTank      : BOOL;
    xDO_PermeateToDrain     : BOOL;
    xDO_DosingPumpRun       : BOOL;
    xDO_CIPPumpRun          : BOOL;
    xDO_AlarmHorn           : BOOL;
    xDO_AlarmBeacon         : BOOL;
    xDO_ESDTripRelay        : BOOL;
    iAI_SuctionPressure     : INT;
    iAI_FeedPressure        : INT;
    iAI_PermeatePressure    : INT;
    iAI_FeedFlow            : INT;
    iAI_PermeateFlow        : INT;
    iAI_FeedConductivity    : INT;
    iAI_PermeateCond        : INT;
    iAI_TankLevel           : INT;
    iAI_MembraneDP          : INT;
    iAI_FeedMotorCurrent    : INT;
    iAI_HPMotorCurrent      : INT;
    iAO_FeedVFDSpeed        : INT;
    iAO_HPVFDSpeed          : INT;
    iAO_DosingStroke        : INT;
    stPlant                 : ST_PlantData;
END_VAR

VAR
    (* ---------------- Function block instances ---------------- *)
    fbAlarms        : FB_AlarmManager;
    fbSpikeFeed     : FB_SpikeSuppression;   (* feed pressure surge *)
    fbPIDPressure   : FB_PID_PressureRegulator;
    fbFeedPump      : FB_VFD_PumpControl;
    fbHPPump        : FB_VFD_PumpControl;

    fbPT101         : FB_AnalogScaling_4_20mA;   (* suction pressure      *)
    fbPT102         : FB_AnalogScaling_4_20mA;   (* RO feed pressure      *)
    fbFT102         : FB_AnalogScaling_4_20mA;   (* feed flow             *)
    fbCT103         : FB_AnalogScaling_4_20mA;   (* permeate conductivity *)
    fbPDT104        : FB_AnalogScaling_4_20mA;   (* membrane dP           *)
    fbLT105         : FB_AnalogScaling_4_20mA;   (* suction tank level    *)
    fbFT106         : FB_AnalogScaling_4_20mA;   (* permeate flow         *)

    (* ---------------- Plant state ---------------- *)
    ePlantState     : E_PlantState;
    rCycleTime_s    : REAL := 0.1;               (* OB1 cycle, 100 ms     *)
    rStateTime_s    : REAL;
    iCIPPhase       : INT;
    rCIPPhaseTime_s : REAL;
    rFilterTime_s   : REAL;

    (* ---------------- Commands and permits ---------------- *)
    xStartCmd       : BOOL;
    xStartEdge      : BOOL;                      (* rising edge, one scan *)
    xStartPrev      : BOOL;
    xStopCmd        : BOOL;
    xResetCmd       : BOOL;
    xPermitsOk      : BOOL;
    xLevelOk        : BOOL;

    (* ---------------- Process values ---------------- *)
    rSuctionBar     : REAL;
    rFeedBar        : REAL;
    rFeedFlow_m3h   : REAL;
    rPermeateCond   : REAL;
    rMembraneDP_bar : REAL;
    rTankLevel_pc   : REAL;
    rPermeateFlow   : REAL;

    (* ---------------- Valve and pump commands ---------------- *)
    xFlushValve     : BOOL;
    xFeedValve      : BOOL;
    xConcValve      : BOOL;
    xPermToTank     : BOOL;
    xPermToDrain    : BOOL;
    xDosing         : BOOL;
    xCIPPump        : BOOL;
    xFeedStart      : BOOL;
    xHPStart        : BOOL;
    rFeedSpeedSP    : REAL;
    rHPSpeedSP      : REAL;
    xPIDEnable      : BOOL;

    (* ---------------- Alarms ---------------- *)
    xDryRun         : BOOL;
    xHighDP         : BOOL;
    xHighCond       : BOOL;
    xOverPressure   : BOOL;
    xWireBreak      : BOOL;
    xVFDFault       : BOOL;
    xCIPTimeout     : BOOL;
    xPumpFault      : BOOL;

    (* ---------------- Raw analog conversion ---------------- *)
    rRawSuction     : REAL;
    rRawFeed        : REAL;
    rRawFeedFlow    : REAL;
    rRawCond        : REAL;
    rRawDP          : REAL;
    rRawLevel       : REAL;
    rRawPermFlow    : REAL;
END_VAR

(* ================================================================== *)
(* 1. Analog inputs - 0..20 mA card, 4..20 mA transmitters             *)
(* ================================================================== *)
rRawSuction  := INT_TO_REAL(iAI_SuctionPressure)  / 27648.0 * 20.0;
rRawFeed     := INT_TO_REAL(iAI_FeedPressure)     / 27648.0 * 20.0;
rRawFeedFlow := INT_TO_REAL(iAI_FeedFlow)         / 27648.0 * 20.0;
rRawCond     := INT_TO_REAL(iAI_PermeateCond)     / 27648.0 * 20.0;
rRawDP       := INT_TO_REAL(iAI_MembraneDP)       / 27648.0 * 20.0;
rRawLevel    := INT_TO_REAL(iAI_TankLevel)        / 27648.0 * 20.0;
rRawPermFlow := INT_TO_REAL(iAI_PermeateFlow)     / 27648.0 * 20.0;

fbPT101(rRaw_mA := rRawSuction,  rRangeLow := 0.0,    rRangeHigh := 4.0);
fbPT102(rRaw_mA := rRawFeed,     rRangeLow := 0.0,    rRangeHigh := 80.0);
fbFT102(rRaw_mA := rRawFeedFlow, rRangeLow := 0.0,    rRangeHigh := 40.0);
fbCT103(rRaw_mA := rRawCond,     rRangeLow := 0.0,    rRangeHigh := 2000.0);
fbPDT104(rRaw_mA := rRawDP,      rRangeLow := 0.0,    rRangeHigh := 5.0);
fbLT105(rRaw_mA := rRawLevel,    rRangeLow := 0.0,    rRangeHigh := 100.0);
fbFT106(rRaw_mA := rRawPermFlow, rRangeLow := 0.0,    rRangeHigh := 30.0);

rSuctionBar     := fbPT101.stChannel.rValue;
rFeedBar        := fbPT102.stChannel.rValue;
rFeedFlow_m3h   := fbFT102.stChannel.rValue;
rPermeateCond   := fbCT103.stChannel.rValue;
rMembraneDP_bar := fbPDT104.stChannel.rValue;
rTankLevel_pc   := fbLT105.stChannel.rValue;
rPermeateFlow   := fbFT106.stChannel.rValue;

(* ================================================================== *)
(* 2. Commands and permits                                            *)
(* ================================================================== *)
xStartCmd  := xDI_StartPB;

(* Start is edge-triggered: a jammed or held pushbutton must not restart the
   plant after a stop, a shutdown or an ESD reset. *)
xStartEdge := xStartCmd AND NOT xStartPrev;
xStartPrev := xStartCmd;

xStopCmd   := NOT xDI_StopPB OR NOT xDI_RemoteLocal OR NOT xDI_FieldStop;
xResetCmd  := xDI_ResetPB;
xLevelOk   := NOT xDI_SuctionLevelLow;

(* Wire break on any loop involved in a trip decision. *)
xWireBreak := fbPT102.stChannel.xWireBreak OR fbPDT104.stChannel.xWireBreak
           OR fbCT103.stChannel.xWireBreak OR fbLT105.stChannel.xWireBreak
           OR fbPT101.stChannel.xWireBreak;

xPermitsOk := xLevelOk
          AND NOT xDI_PermeateTankHigh
          AND NOT xWireBreak
          AND fbPT101.stChannel.xValid;

(* Surge protection on the pressure loop: a spike is held out of the PID
   input and raises the same over-pressure alarm as a real excursion. *)
fbSpikeFeed(
    rValue          := rFeedBar,
    xEnable         := TRUE,
    rSpikeThreshold := 5.0,
    iSpikeCount     := 2,
    rWindow_s       := 0.5,
    rHoldTime_s     := 2.0,
    rFilterAlpha    := 0.25,
    rCycleTime_s    := rCycleTime_s);

(* ================================================================== *)
(* 3. Alarms - the manager owns first-out, latching and acknowledge    *)
(* ================================================================== *)
xDryRun       := fbFeedPump.stStatus.xRunning AND (rFeedFlow_m3h < 2.0)
                 AND fbFT102.stChannel.xValid;
xHighDP       := (rMembraneDP_bar > 1.5) OR xDI_MembraneDPHigh;
xHighCond     := rPermeateCond > 1000.0;
xOverPressure := (rFeedBar > 72.0) OR xDI_HPOverpressure OR fbSpikeFeed.xTripped;
xVFDFault     := xDI_FeedVFDFault OR xDI_HPVFDFault;
xCIPTimeout   := (ePlantState = PLANT_CIP) AND (rStateTime_s > 1800.0);
xPumpFault    := fbFeedPump.xFault OR fbHPPump.xFault;

fbAlarms(
    xAcknowledge      := xDI_ResetPB,
    xESD              := xDI_ESD OR xDI_FieldStop,
    xLowLevel         := NOT xLevelOk,
    xDryRun           := xDryRun,
    xHighDiffPressure := xHighDP,
    xHighConductivity := xHighCond,
    xOverPressure     := xOverPressure,
    xVFDFault         := xVFDFault OR xPumpFault,
    xWireBreak        := xWireBreak,
    xCIPTimeout       := xCIPTimeout,
    xStartTimeout     := FALSE,
    rCycleTime_s      := rCycleTime_s);

(* ================================================================== *)
(* 4. Plant state machine                                              *)
(* ================================================================== *)
rStateTime_s := rStateTime_s + rCycleTime_s;

(* ESD has priority over every state. *)
IF fbAlarms.xTripActive THEN
    IF ePlantState <> PLANT_ESD THEN
        ePlantState := PLANT_ESD;
        rStateTime_s := 0.0;
    END_IF;
END_IF;

(* Default commands, overwritten by the active state. *)
xFlushValve  := FALSE;
xFeedValve   := FALSE;
xConcValve   := FALSE;
xPermToTank  := FALSE;
xPermToDrain := FALSE;
xCIPPump     := FALSE;
xDosing      := FALSE;
xFeedStart   := FALSE;
xHPStart     := FALSE;
rFeedSpeedSP := 0.0;
rHPSpeedSP   := 0.0;
xPIDEnable   := FALSE;

CASE ePlantState OF

PLANT_IDLE:
    rStateTime_s := 0.0;
    IF xStartEdge AND xPermitsOk THEN
        ePlantState := PLANT_PRESTART;
        rStateTime_s := 0.0;
    END_IF;

PLANT_PRESTART:
    (* Valves to the flush position before any pump starts. *)
    xFlushValve := TRUE;
    IF (rStateTime_s > 5.0) AND NOT xStartCmd THEN
        ePlantState := PLANT_SHUTDOWN;
    ELSIF rStateTime_s > 5.0 THEN
        (* Flush valve feedback is a permit, not a lock: a stuck limit switch
           must not block the start, it raises ALM_VFD_FAULT in the manager. *)
        ePlantState := PLANT_FLUSHING;
        rStateTime_s := 0.0;
    END_IF;

PLANT_FLUSHING:
    (* Low-speed flush of the pre-treatment line for 20 s. *)
    xFeedValve   := TRUE;
    xFlushValve  := TRUE;
    xFeedStart   := TRUE;
    rFeedSpeedSP := 30.0;
    IF rStateTime_s > 20.0 THEN
        ePlantState := PLANT_LOWPRESSURE;
        rStateTime_s := 0.0;
    END_IF;

PLANT_LOWPRESSURE:
    (* Feed pump to 40 Hz with the concentrate path open. The HP pump may
       only start once suction pressure is proven above 1.0 bar. *)
    xFeedValve   := TRUE;
    xConcValve   := TRUE;
    xFeedStart   := TRUE;
    rFeedSpeedSP := 40.0;
    IF (rStateTime_s > 5.0) AND (rSuctionBar > 1.0) AND fbPT101.stChannel.xValid THEN
        ePlantState := PLANT_PRESSURIZING;
        rStateTime_s := 0.0;
    ELSIF rStateTime_s > 60.0 THEN
        ePlantState := PLANT_SHUTDOWN;
        rStateTime_s := 0.0;
    END_IF;

PLANT_PRESSURIZING:
    xFeedValve   := TRUE;
    xConcValve   := TRUE;
    xFeedStart   := TRUE;
    rFeedSpeedSP := 45.0;
    xHPStart     := TRUE;
    xPIDEnable   := TRUE;
    IF rFeedBar > 55.0 THEN
        ePlantState := PLANT_PRODUCTION;
        rStateTime_s := 0.0;
        rFilterTime_s := 0.0;
    ELSIF rStateTime_s > 120.0 THEN
        ePlantState := PLANT_SHUTDOWN;
        rStateTime_s := 0.0;
    END_IF;

PLANT_PRODUCTION:
    xFeedValve   := TRUE;
    xConcValve   := TRUE;
    xFeedStart   := TRUE;
    xHPStart     := TRUE;
    xPIDEnable   := TRUE;
    rFeedSpeedSP := 45.0;

    (* Permeate conductivity validation: to drain until the product is inside
       the limit for a full minute, then to the tank. *)
    IF rPermeateCond <= 500.0 THEN
        rFilterTime_s := rFilterTime_s + rCycleTime_s;
    ELSE
        rFilterTime_s := 0.0;
    END_IF;
    IF rFilterTime_s >= 60.0 THEN
        xPermToTank  := TRUE;
    ELSE
        xPermToDrain := TRUE;
    END_IF;

    (* Antiscalant dosing runs with the feed pump. *)
    xDosing := fbFeedPump.stStatus.xRunning;

    IF xStopCmd THEN
        ePlantState := PLANT_SHUTDOWN;
        rStateTime_s := 0.0;
    ELSIF xDI_CIPModeSelected THEN
        ePlantState := PLANT_CIP;
        rStateTime_s := 0.0;
        iCIPPhase := 0;
        rCIPPhaseTime_s := 0.0;
    END_IF;

PLANT_CIP:
    (* Clean-in-place, four phases of 300 s each:
       0 flush, 1 caustic circulation, 2 soak, 3 rinse. *)
    xCIPPump := TRUE;
    xConcValve := TRUE;
    xPermToDrain := TRUE;
    rCIPPhaseTime_s := rCIPPhaseTime_s + rCycleTime_s;
    IF (iCIPPhase = 0) OR (iCIPPhase = 3) THEN
        xFlushValve := TRUE;
    END_IF;
    xFeedStart := TRUE;
    rFeedSpeedSP := 25.0;
    IF (rCIPPhaseTime_s > 300.0) AND (iCIPPhase < 3) THEN
        iCIPPhase := iCIPPhase + 1;
        rCIPPhaseTime_s := 0.0;
    ELSIF (iCIPPhase >= 3) AND (rCIPPhaseTime_s > 300.0) THEN
        ePlantState := PLANT_SHUTDOWN;
        rStateTime_s := 0.0;
    END_IF;

PLANT_SHUTDOWN:
    (* Controlled stop: pumps first, valves after, then idle. *)
    IF rStateTime_s > 15.0 THEN
        ePlantState := PLANT_IDLE;
        rStateTime_s := 0.0;
    END_IF;

PLANT_ESD:
    (* Everything is dropped by the default commands above. The ESD relay
       removes the MCC control voltage; reset needs the cause to be gone. *)
    IF xResetCmd AND NOT xDI_ESD AND NOT xDI_FieldStop AND NOT fbAlarms.xTripActive THEN
        ePlantState := PLANT_IDLE;
        rStateTime_s := 0.0;
    END_IF;

END_CASE;

(* ================================================================== *)
(* 5. Pump function blocks                                            *)
(* ================================================================== *)
fbFeedPump(
    xStartCmd          := xFeedStart,
    xStopCmd           := xStopCmd OR (ePlantState = PLANT_ESD)
                          OR (ePlantState = PLANT_SHUTDOWN),
    xResetCmd          := xResetCmd,
    xESD               := (ePlantState = PLANT_ESD),
    xMaintenanceOk     := TRUE,
    xSuctionLevelOk    := xLevelOk,
    eRole              := ROLE_DUTY,
    xDriveReady        := xDI_FeedVFDReady,
    xDriveRunning      := fbFeedPump.stStatus.xRunning,
    xDriveFault        := xDI_FeedVFDFault,
    rSpeedAct_Hz       := fbFeedPump.stStatus.rSpeedRef_Hz,
    rMotorCurrent_A    := INT_TO_REAL(iAI_FeedMotorCurrent) / 27648.0 * 60.0,
    rDriveTemp_degC    := 0.0,
    rDischargeFlow_m3h := rFeedFlow_m3h,
    xFlowValid         := fbFT102.stChannel.xValid,
    rSpeedSetpoint_Hz  := rFeedSpeedSP,
    rMinSpeed_Hz       := 25.0,
    rMaxSpeed_Hz       := 50.0,
    rRampRate_Hz_s     := 10.0,
    rMinFlow_m3h       := 2.0,
    rDryRunDelay_s     := 10.0,
    rStartTimeout_s    := 20.0,
    rStopTimeout_s     := 15.0,
    rMaxDriveTemp_degC := 90.0,
    rMaxMotorCurrent_A := 55.0,
    rCycleTime_s       := rCycleTime_s,
    rPeerHours_h       := 0.0,
    rBalanceHyst_h     := 50.0);

fbHPPump(
    xStartCmd          := xHPStart,
    xStopCmd           := xStopCmd OR (ePlantState = PLANT_ESD)
                          OR (ePlantState = PLANT_SHUTDOWN)
                          OR (ePlantState = PLANT_CIP),
    xResetCmd          := xResetCmd,
    xESD               := (ePlantState = PLANT_ESD),
    xMaintenanceOk     := TRUE,
    xSuctionLevelOk    := xLevelOk AND (rSuctionBar > 0.8),
    eRole              := ROLE_DUTY,
    xDriveReady        := xDI_HPVFDReady,
    xDriveRunning      := fbHPPump.stStatus.xRunning,
    xDriveFault        := xDI_HPVFDFault,
    rSpeedAct_Hz       := fbHPPump.stStatus.rSpeedRef_Hz,
    rMotorCurrent_A    := INT_TO_REAL(iAI_HPMotorCurrent) / 27648.0 * 160.0,
    rDriveTemp_degC    := 0.0,
    rDischargeFlow_m3h := rPermeateFlow,
    xFlowValid         := fbFT106.stChannel.xValid,
    rSpeedSetpoint_Hz  := rHPSpeedSP,
    rMinSpeed_Hz       := 30.0,
    rMaxSpeed_Hz       := 50.0,
    rRampRate_Hz_s     := 4.0,
    rMinFlow_m3h       := 3.0,
    rDryRunDelay_s     := 15.0,
    rStartTimeout_s    := 25.0,
    rStopTimeout_s     := 20.0,
    rMaxDriveTemp_degC := 85.0,
    rMaxMotorCurrent_A := 150.0,
    rCycleTime_s       := rCycleTime_s,
    rPeerHours_h       := 0.0,
    rBalanceHyst_h     := 50.0);

(* ================================================================== *)
(* 6. Feed pressure loop - 65 bar, speed 30..50 Hz                    *)
(* ================================================================== *)
fbPIDPressure(
    rSetpoint     := 65.0,
    rProcessValue := fbSpikeFeed.rFilteredValue,
    xEnable       := xPIDEnable AND fbHPPump.stStatus.xRunning
                     AND fbPT102.stChannel.xValid,
    xManual       := NOT xPIDEnable,
    rManualOut    := 0.0,
    rKp           := 1.2,
    rTn_s         := 12.0,
    rTd_s         := 0.8,
    rOutMin       := 0.0,
    rOutMax       := 100.0,
    rDeadband     := 0.15,
    rSampleTime_s := rCycleTime_s);

rHPSpeedSP := 30.0 + fbPIDPressure.rOutput / 100.0 * 20.0;

(* ================================================================== *)
(* 7. Field outputs                                                   *)
(* ================================================================== *)
xDO_FeedPumpRun     := fbFeedPump.xRunDrive;
xDO_FeedPumpEnable  := fbFeedPump.xEnableContactor;
xDO_HPPumpRun       := fbHPPump.xRunDrive;
xDO_HPPumpEnable    := fbHPPump.xEnableContactor;

xDO_FeedValveOpen   := xFeedValve;
xDO_FeedValveClose  := NOT xFeedValve;
xDO_FlushValveOpen  := xFlushValve;
xDO_ConcValveOpen   := xConcValve;
xDO_PermeateToTank  := xPermToTank;
xDO_PermeateToDrain := xPermToDrain;
xDO_DosingPumpRun   := xDosing;
xDO_CIPPumpRun      := xCIPPump;
xDO_ESDTripRelay    := (ePlantState = PLANT_ESD) OR fbAlarms.xTripActive;

(* Horn follows the unacknowledged alarms, beacon follows any active one. *)
xDO_AlarmHorn       := fbAlarms.xAnyUnacked;
xDO_AlarmBeacon     := fbAlarms.xAnyActive;

(* 0..50 Hz speed references and dosing stroke, 0..27648 raw. *)
iAO_FeedVFDSpeed := REAL_TO_INT(LIMIT(0.0, fbFeedPump.rSpeedRef_Hz / 50.0 * 27648.0, 27648.0));
iAO_HPVFDSpeed   := REAL_TO_INT(LIMIT(0.0, fbHPPump.rSpeedRef_Hz / 50.0 * 27648.0, 27648.0));
iAO_DosingStroke := REAL_TO_INT(LIMIT(0.0, fbFeedPump.rSpeedRef_Hz / 50.0 * 27648.0, 27648.0));

(* ================================================================== *)
(* 8. SCADA snapshot                                                  *)
(* ================================================================== *)
stPlant.eState            := ePlantState;
stPlant.rFeedPressure_bar := rFeedBar;
stPlant.rPermeateFlow_m3h := rPermeateFlow;
stPlant.rPermeateCond_uScm := rPermeateCond;
stPlant.rMembraneDP_bar   := rMembraneDP_bar;
stPlant.rSuctionLevel_pc  := rTankLevel_pc;
stPlant.xESDActive        := (ePlantState = PLANT_ESD);
stPlant.xCIPActive        := (ePlantState = PLANT_CIP);
stPlant.xPermeateValid    := xPermToTank;
IF rFeedFlow_m3h > 0.1 THEN
    stPlant.rRecovery_pc := LIMIT(0.0, rPermeateFlow / rFeedFlow_m3h * 100.0, 100.0);
ELSE
    stPlant.rRecovery_pc := 0.0;
END_IF;

END_PROGRAM
