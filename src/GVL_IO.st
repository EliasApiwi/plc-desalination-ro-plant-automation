(*
    GVL_IO.st
    ------------------------------------------------------------------
    Hardware tag map. Addresses follow the IEC 61131-3 location prefixes
    used by Siemens S7-1500 and OpenPLC (%I / %Q, %IW / %QW). CODESYS maps
    the same names to its own device tree, so the program body never needs
    changing when the controller changes.

    Analog cards are configured 0..20 mA, raw 0..27648 (S7 scaling).
    4 mA therefore reads 5529, 20 mA reads 27648.
*)

VAR_GLOBAL
    (* ---------------- Digital inputs, 24 V DC ---------------- *)
    xDI_ESD                AT %IX0.0 : BOOL;   (* emergency stop, NC     *)
    xDI_FieldStop          AT %IX0.1 : BOOL;   (* field stop, NC         *)
    xDI_StartPB            AT %IX0.2 : BOOL;   (* start, NO              *)
    xDI_StopPB             AT %IX0.3 : BOOL;   (* stop, NC               *)
    xDI_ResetPB            AT %IX0.4 : BOOL;   (* reset / acknowledge    *)
    xDI_SuctionLevelHigh   AT %IX0.5 : BOOL;   (* tank full enough       *)
    xDI_SuctionLevelLow    AT %IX0.6 : BOOL;   (* low level lockout      *)
    xDI_PermeateTankHigh   AT %IX0.7 : BOOL;   (* product tank full      *)
    xDI_FeedFlowSwitch     AT %IX1.0 : BOOL;   (* flow at feed pump      *)
    xDI_PermeateFlowSwitch AT %IX1.1 : BOOL;   (* permeate flow          *)
    xDI_HPOverpressure     AT %IX1.2 : BOOL;   (* 72 bar pressure switch *)
    xDI_MembraneDPHigh     AT %IX1.3 : BOOL;   (* DP switch on skid      *)
    xDI_FeedVFDReady       AT %IX1.4 : BOOL;
    xDI_FeedVFDFault       AT %IX1.5 : BOOL;
    xDI_HPVFDReady         AT %IX1.6 : BOOL;
    xDI_HPVFDFault     AT %IX1.7 : BOOL;
    xDI_CIPModeSelected    AT %IX2.0 : BOOL;
    xDI_RemoteLocal        AT %IX2.1 : BOOL;   (* 0 = local, 1 = remote  *)
    xDI_FeedValveOpenFB    AT %IX2.2 : BOOL;
    xDI_ConcValveOpenFB    AT %IX2.3 : BOOL;

    (* ---------------- Digital outputs, relay 24 V DC ---------------- *)
    xDO_FeedPumpRun        AT %QX0.0 : BOOL;   (* VFD digital input      *)
    xDO_FeedPumpEnable     AT %QX0.1 : BOOL;   (* input contactor        *)
    xDO_HPPumpRun          AT %QX0.2 : BOOL;
    xDO_HPPumpEnable       AT %QX0.3 : BOOL;
    xDO_FeedValveOpen      AT %QX0.4 : BOOL;
    xDO_FeedValveClose     AT %QX0.5 : BOOL;
    xDO_FlushValveOpen     AT %QX0.6 : BOOL;
    xDO_ConcValveOpen      AT %QX0.7 : BOOL;
    xDO_PermeateToTank     AT %QX1.0 : BOOL;
    xDO_PermeateToDrain    AT %QX1.1 : BOOL;
    xDO_DosingPumpRun      AT %QX1.2 : BOOL;
    xDO_CIPPumpRun         AT %QX1.3 : BOOL;
    xDO_AlarmHorn          AT %QX1.4 : BOOL;
    xDO_AlarmBeacon        AT %QX1.5 : BOOL;
    xDO_ESDTripRelay       AT %QX1.6 : BOOL;   (* drops the MCC coil     *)

    (* ---------------- Analog inputs, 4..20 mA ---------------- *)
    iAI_SuctionPressure    AT %IW0  : INT;     (* 0..4 bar               *)
    iAI_FeedPressure       AT %IW2  : INT;     (* 0..80 bar              *)
    iAI_PermeatePressure   AT %IW4  : INT;     (* 0..20 bar              *)
    iAI_FeedFlow           AT %IW6  : INT;     (* 0..40 m3/h             *)
    iAI_PermeateFlow       AT %IW8  : INT;     (* 0..30 m3/h             *)
    iAI_FeedConductivity   AT %IW10 : INT;     (* 0..50000 uS/cm         *)
    iAI_PermeateCond       AT %IW12 : INT;     (* 0..2000 uS/cm          *)
    iAI_TankLevel          AT %IW14 : INT;     (* 0..100 %               *)
    iAI_MembraneDP         AT %IW16 : INT;     (* 0..5 bar               *)
    iAI_FeedMotorCurrent   AT %IW18 : INT;     (* 0..60 A                *)
    iAI_HPMotorCurrent     AT %IW20 : INT;     (* 0..160 A               *)

    (* ---------------- Analog outputs, 4..20 mA ---------------- *)
    iAO_FeedVFDSpeed       AT %QW0  : INT;     (* 0..50 Hz               *)
    iAO_HPVFDSpeed         AT %QW2  : INT;     (* renamed below          *)
    iAO_DosingStroke       AT %QW4  : INT;     (* 0..100 %               *)

    (* ---------------- SCADA snapshot ---------------- *)
    stPlant                : ST_PlantData;
END_VAR
