(*
    FB_AlarmManager.st
    ------------------------------------------------------------------
    Alarm annunciator for a fixed set of plant alarms.

    - first-out: the earliest alarm that appeared keeps its time stamp and
      is displayed as the root cause while later alarms follow it
    - latching: every alarm latches; it clears only after it has been
      acknowledged AND its cause has disappeared, so a condition that
      returns is seen again
    - acknowledge: one pushbutton (or HMI command) acknowledges all alarms
      at once, on the rising edge only
    - summaries: xAnyActive, xAnyUnacked, xTripActive and a count for the
      SCADA gateway

    One instance per alarm group; each instance owns its own table, so the
    plant can group alarms (pumping / membrane / chemical) without extra code.

    The time stamp is the PLC run time in seconds (REAL). No vendor time
    functions are used, which keeps the block portable and testable.
*)

FUNCTION_BLOCK FB_AlarmManager
VAR_INPUT
    xAcknowledge      : BOOL;
    xESD              : BOOL;
    xLowLevel         : BOOL;
    xDryRun           : BOOL;
    xHighDiffPressure : BOOL;
    xHighConductivity : BOOL;
    xOverPressure     : BOOL;
    xVFDFault         : BOOL;
    xWireBreak        : BOOL;
    xCIPTimeout       : BOOL;
    xStartTimeout     : BOOL;
    rCycleTime_s      : REAL := 0.1;
END_VAR
VAR_OUTPUT
    xAnyActive        : BOOL;
    xAnyUnacked       : BOOL;
    xTripActive       : BOOL;
    iActiveCount      : INT;
    eFirstOut         : E_AlarmCode;
    rFirstOut_s       : REAL;
    xAckDone          : BOOL;
END_VAR
VAR
    aAlarms           : ARRAY[1..10] OF ST_AlarmRecord;
    xAckMem           : BOOL;
    tClock_s          : REAL;
    i                 : INT;
    iFirstIdx         : INT;
END_VAR

(* PLC run-time clock in seconds: the time stamp of each alarm. *)
tClock_s := tClock_s + rCycleTime_s;

(* ------------------------------------------------------------------ *)
(* Initialise the table once.                                          *)
(* ------------------------------------------------------------------ *)
IF aAlarms[1].sMessage = '' THEN
    aAlarms[1].eCode := ALM_ESD;            aAlarms[1].eClass := ALM_CLASS_TRIP;
    aAlarms[1].sMessage := 'Emergency stop active - plant tripped';
    aAlarms[2].eCode := ALM_LOW_LEVEL;      aAlarms[2].eClass := ALM_CLASS_TRIP;
    aAlarms[2].sMessage := 'Suction tank low level - pumps locked out';
    aAlarms[3].eCode := ALM_DRYRUN;         aAlarms[3].eClass := ALM_CLASS_TRIP;
    aAlarms[3].sMessage := 'Dry run: no flow at pump discharge';
    aAlarms[4].eCode := ALM_HIGH_DP;        aAlarms[4].eClass := ALM_CLASS_TRIP;
    aAlarms[4].sMessage := 'Membrane differential pressure high';
    aAlarms[5].eCode := ALM_HIGH_COND;      aAlarms[5].eClass := ALM_CLASS_WARN;
    aAlarms[5].sMessage := 'Permeate conductivity above limit';
    aAlarms[6].eCode := ALM_OVERPRESSURE;   aAlarms[6].eClass := ALM_CLASS_TRIP;
    aAlarms[6].sMessage := 'Feed pressure above 72 bar';
    aAlarms[7].eCode := ALM_VFD_FAULT;      aAlarms[7].eClass := ALM_CLASS_TRIP;
    aAlarms[7].sMessage := 'VFD fault feedback';
    aAlarms[8].eCode := ALM_WIRE_BREAK;     aAlarms[8].eClass := ALM_CLASS_WARN;
    aAlarms[8].sMessage := '4-20 mA loop wire break';
    aAlarms[9].eCode := ALM_CIP_TIMEOUT;    aAlarms[9].eClass := ALM_CLASS_WARN;
    aAlarms[9].sMessage := 'CIP recirculation not completed';
    aAlarms[10].eCode := ALM_START_TIMEOUT; aAlarms[10].eClass := ALM_CLASS_TRIP;
    aAlarms[10].sMessage := 'Pump did not reach minimum speed';
END_IF;

(* ------------------------------------------------------------------ *)
(* Update the cause of every record.                                   *)
(* ------------------------------------------------------------------ *)
aAlarms[1].xActive  := xESD;
aAlarms[2].xActive  := xLowLevel;
aAlarms[3].xActive  := xDryRun;
aAlarms[4].xActive  := xHighDiffPressure;
aAlarms[5].xActive  := xHighConductivity;
aAlarms[6].xActive  := xOverPressure;
aAlarms[7].xActive  := xVFDFault;
aAlarms[8].xActive  := xWireBreak;
aAlarms[9].xActive  := xCIPTimeout;
aAlarms[10].xActive := xStartTimeout;

(* New alarms latch and take a time stamp. *)
FOR i := 1 TO 10 DO
    IF aAlarms[i].xActive AND NOT aAlarms[i].xLatched THEN
        aAlarms[i].xLatched      := TRUE;
        aAlarms[i].xAcknowledged := FALSE;
        aAlarms[i].rFirstOut_s   := tClock_s;
    END_IF;
END_FOR;

(* ------------------------------------------------------------------ *)
(* Acknowledge on the rising edge.                                     *)
(* ------------------------------------------------------------------ *)
IF xAcknowledge AND NOT xAckMem THEN
    FOR i := 1 TO 10 DO
        IF aAlarms[i].xLatched THEN
            aAlarms[i].xAcknowledged := TRUE;
        END_IF;
    END_FOR;
    xAckDone := TRUE;
ELSE
    xAckDone := FALSE;
END_IF;
xAckMem := xAcknowledge;

(* ------------------------------------------------------------------ *)
(* Clear acknowledged alarms whose cause has gone.                      *)
(* ------------------------------------------------------------------ *)
FOR i := 1 TO 10 DO
    IF aAlarms[i].xLatched AND aAlarms[i].xAcknowledged AND NOT aAlarms[i].xActive THEN
        aAlarms[i].xLatched      := FALSE;
        aAlarms[i].xAcknowledged := FALSE;
        aAlarms[i].rFirstOut_s   := 0.0;
    END_IF;
END_FOR;

(* ------------------------------------------------------------------ *)
(* Summaries and first-out.                                            *)
(* ------------------------------------------------------------------ *)
xAnyActive   := FALSE;
xAnyUnacked  := FALSE;
xTripActive  := FALSE;
iActiveCount := 0;

FOR i := 1 TO 10 DO
    IF aAlarms[i].xActive THEN
        xAnyActive   := TRUE;
        iActiveCount := iActiveCount + 1;
        IF aAlarms[i].eClass = ALM_CLASS_TRIP THEN
            xTripActive := TRUE;
        END_IF;
    END_IF;
    IF aAlarms[i].xLatched AND NOT aAlarms[i].xAcknowledged THEN
        xAnyUnacked := TRUE;
    END_IF;
END_FOR;

(* First-out: the latched alarm with the smallest time stamp. *)
eFirstOut   := ALM_NONE;
rFirstOut_s := 0.0;
iFirstIdx   := 0;
FOR i := 1 TO 10 DO
    IF aAlarms[i].xLatched THEN
        IF (iFirstIdx = 0) OR (aAlarms[i].rFirstOut_s < aAlarms[iFirstIdx].rFirstOut_s) THEN
            iFirstIdx := i;
        END_IF;
    END_IF;
END_FOR;

IF iFirstIdx > 0 THEN
    eFirstOut   := aAlarms[iFirstIdx].eCode;
    rFirstOut_s := aAlarms[iFirstIdx].rFirstOut_s;
END_IF;

END_FUNCTION_BLOCK
