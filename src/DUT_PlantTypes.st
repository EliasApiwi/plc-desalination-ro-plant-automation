(*
    DUT_PlantTypes.st
    ------------------------------------------------------------------
    Project      : Seawater Desalination RO Pumping & Dosing Station
    Module       : Plant data types (ENUM / STRUCT)
    Standard     : IEC 61131-3 (Structured Text)
    Target       : CODESYS 3.5, Siemens TIA Portal S7-1500, OpenPLC
    Author       : Iliass Kjaja
    ------------------------------------------------------------------
    Every enumeration and structure used by the plant program is declared
    here so that function blocks stay reusable and no magic numbers appear
    in the control code.
*)

(* ------------------------------------------------------------------ *)
(* Plant operating states - one enumeration value per SFC step.        *)
(* ------------------------------------------------------------------ *)
TYPE
    E_PlantState :
    (
        PLANT_IDLE,   (* waiting for operator start            *)
        PLANT_PRESTART,  (* checks: level, chemistry, valves      *)
        PLANT_FLUSHING,  (* low-pressure pre-treatment flush      *)
        PLANT_LOWPRESSURE,  (* feed pump at low speed, LP switch     *)
        PLANT_PRESSURIZING,  (* HP pump ramps to 65 bar               *)
        PLANT_PRODUCTION,  (* permeate conductivity validated       *)
        PLANT_CIP,  (* clean-in-place chemical recirculation *)
        PLANT_SHUTDOWN,  (* controlled stop, depressurise         *)
        PLANT_ESD   (* emergency shutdown, latched           *)
    );
END_TYPE

(* ------------------------------------------------------------------ *)
(* Pump states - used by FB_VFD_PumpControl.                           *)
(* ------------------------------------------------------------------ *)
TYPE
    E_PumpState :
    (
        PUMP_IDLE,
        PUMP_STARTING,
        PUMP_RUNNING,
        PUMP_STOPPING,
        PUMP_FAULT,
        PUMP_MAINTENANCE
    );
END_TYPE

(* ------------------------------------------------------------------ *)
(* Pump duty role for the runtime balancer.                            *)
(* ------------------------------------------------------------------ *)
TYPE
    E_PumpRole : (ROLE_DUTY, ROLE_STANDBY);
END_TYPE

(* ------------------------------------------------------------------ *)
(* Alarm codes - bit order is the priority order for first-out.        *)
(* ------------------------------------------------------------------ *)
TYPE
    E_AlarmCode :
    (
        ALM_NONE,
        ALM_ESD,   (* emergency stop pushbutton / safety   *)
        ALM_LOW_LEVEL,   (* suction tank low level lockout       *)
        ALM_DRYRUN,   (* no flow at pump discharge            *)
        ALM_HIGH_DP,   (* membrane differential pressure       *)
        ALM_HIGH_COND,   (* permeate conductivity above limit    *)
        ALM_OVERPRESSURE,   (* feed pressure above 72 bar           *)
        ALM_VFD_FAULT,   (* drive fault feedback                 *)
        ALM_WIRE_BREAK,   (* 4-20 mA loop < 3.6 mA                *)
        ALM_START_TIMEOUT,   (* pump did not reach minimum speed     *)
        ALM_CIP_TIMEOUT   (* CIP recirculation not completed      *)
    );
END_TYPE

(* ------------------------------------------------------------------ *)
(* Alarm severity drives what the ESD matrix does with the alarm.      *)
(* ------------------------------------------------------------------ *)
TYPE
    E_AlarmClass : (ALM_CLASS_INFO, ALM_CLASS_WARN, ALM_CLASS_TRIP);
END_TYPE

(* ------------------------------------------------------------------ *)
(* VFD telemetry as read from the drive over the fieldbus or terminals.*)
(* ------------------------------------------------------------------ *)
TYPE
    ST_VFD_Telemetry : STRUCT
        rSpeedRef_Hz    : REAL;     (* speed reference sent to the drive   *)
        rSpeedAct_Hz    : REAL;     (* actual output frequency             *)
        rMotorCurrent_A : REAL;     (* motor current                       *)
        rMotorTorque_pc : REAL;     (* torque feedback, %                  *)
        rMotorPower_kW  : REAL;     (* shaft power                         *)
        rDriveTemp_degC : REAL;     (* heatsink temperature                *)
        xDriveReady     : BOOL;     (* drive healthy, no fault             *)
        xDriveRunning   : BOOL;     (* motor energised                     *)
        xDriveFault     : BOOL;     (* fault relay from the drive          *)
        xDriveWarning   : BOOL;
        iFaultCode      : INT;      (* manufacturer fault code             *)
    END_STRUCT;
END_TYPE

(* ------------------------------------------------------------------ *)
(* Pump status published to the HMI and to the runtime balancer.       *)
(* ------------------------------------------------------------------ *)
TYPE
    ST_PumpStatus : STRUCT
        eState          : E_PumpState;
        eRole           : E_PumpRole;
        rSpeedRef_Hz    : REAL;
        rHoursTotal_h   : REAL;     (* non-volatile, retained by the PLC   *)
        iStartCount     : INT;
        xAvailable      : BOOL;     (* no fault, not in maintenance        *)
        xRunning        : BOOL;
        xFault          : BOOL;
        eLastAlarm      : E_AlarmCode;
    END_STRUCT;
END_TYPE

(* ------------------------------------------------------------------ *)
(* Scaled analog channel with diagnostics.                             *)
(* ------------------------------------------------------------------ *)
TYPE
    ST_AnalogChannel : STRUCT
        rRaw_mA         : REAL;
        rValue          : REAL;     (* engineering units after scaling     *)
        rPercent        : REAL;     (* 0..100 % of the configured range    *)
        xValid          : BOOL;
        xWireBreak      : BOOL;     (* loop current below 3.6 mA           *)
        xOverRange      : BOOL;     (* loop current above 20.5 mA          *)
        xUnderRange     : BOOL;     (* live zero below 3.8 mA but > 3.6    *)
    END_STRUCT;
END_TYPE

(* ------------------------------------------------------------------ *)
(* One alarm record, kept in an array inside FB_AlarmManager.          *)
(* ------------------------------------------------------------------ *)
TYPE
    ST_AlarmRecord : STRUCT
        eCode           : E_AlarmCode;
        eClass          : E_AlarmClass;
        xActive         : BOOL;
        xLatched        : BOOL;
        xAcknowledged   : BOOL;
        rFirstOut_s     : REAL;     (* PLC run time of first occurrence    *)
        sMessage        : STRING;
    END_STRUCT;
END_TYPE

(* ------------------------------------------------------------------ *)
(* Complete plant snapshot for the SCADA gateway.                      *)
(* ------------------------------------------------------------------ *)
TYPE
    ST_PlantData : STRUCT
        eState          : E_PlantState;
        rFeedPressure_bar   : REAL;
        rPermeateFlow_m3h   : REAL;
        rPermeateCond_uScm  : REAL;
        rMembraneDP_bar     : REAL;
        rSuctionLevel_pc    : REAL;
        rRecovery_pc        : REAL;
        xESDActive      : BOOL;
        xCIPActive      : BOOL;
        xPermeateValid  : BOOL;
    END_STRUCT;
END_TYPE
