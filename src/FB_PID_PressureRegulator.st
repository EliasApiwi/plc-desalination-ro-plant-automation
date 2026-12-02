(*
    FB_PID_PressureRegulator.st
    ------------------------------------------------------------------
    Positional PID with derivative-on-measurement, back-calculation
    anti-windup and bumpless manual/automatic transfer.

        e(k)       = SP - PV
        P(k)       = Kp * e(k)
        I(k)       = I(k-1) + Kp * Ts/Tn * e(k)
        D(k)       = Kp * Td/Ts * (PV(k-1) - PV(k))      (no setpoint kick)
        y_raw      = P + I + D
        y          = LIMIT(rOutMin, y_raw, rOutMax)
        I(k)       = I(k) + (y - y_raw)                  (anti-windup)

    The integral term absorbs the clamping difference so that the controller
    leaves saturation without a delay. In manual mode the output follows
    rManualOut and the integral is pre-loaded so the transfer back to
    automatic is bumpless.
*)

FUNCTION_BLOCK FB_PID_PressureRegulator
VAR_INPUT
    rSetpoint     : REAL;                 (* engineering units             *)
    rProcessValue : REAL;
    xEnable       : BOOL;                 (* FALSE freezes the controller  *)
    xManual       : BOOL;                 (* manual mode                   *)
    rManualOut    : REAL;                 (* output used while in manual   *)
    rKp           : REAL := 1.0;          (* proportional gain             *)
    rTn_s         : REAL := 10.0;         (* integral time, s              *)
    rTd_s         : REAL := 0.0;          (* derivative time, s            *)
    rOutMin       : REAL := 0.0;
    rOutMax       : REAL := 100.0;        (* output in % of pump speed     *)
    rDeadband     : REAL := 0.0;          (* SP error ignored inside it    *)
    rSampleTime_s : REAL := 0.1;          (* must match the task cycle     *)
END_VAR
VAR_OUTPUT
    rOutput       : REAL;                 (* clamped controller output     *)
    xSaturatedHi  : BOOL;
    xSaturatedLo  : BOOL;
    rError        : REAL;
END_VAR
VAR
    rIntegral     : REAL;                 (* integral term, already * Kp   *)
    rEffectiveError : REAL;               (* error after the deadband      *)
    rPrevPV       : REAL;
    rDerivative   : REAL;
    xFirstScan    : BOOL := TRUE;
    rRawOutput    : REAL;
    rClamp        : REAL;
END_VAR

(* ---------------------------------------------------------------- *)
(* First scan: capture the process value so the derivative does not *)
(* produce a kick on start-up.                                      *)
(* ---------------------------------------------------------------- *)
IF xFirstScan THEN
    rPrevPV := rProcessValue;
    xFirstScan := FALSE;
END_IF;

rError := rSetpoint - rProcessValue;

(* Deadband: inside the band the controller holds its output, so a noisy
   pressure transmitter does not make the VFD hunt around the setpoint. *)
rEffectiveError := rError;
IF (rDeadband > 0.0) AND (ABS(rError) <= rDeadband) THEN
    rEffectiveError := 0.0;
END_IF;

(* ---------------------------------------------------------------- *)
(* Manual mode: follow the operator and prime the integrator.       *)
(* ---------------------------------------------------------------- *)
IF xManual THEN
    rOutput      := LIMIT(rOutMin, rManualOut, rOutMax);
    rIntegral    := rOutput - rKp * rEffectiveError;
    rPrevPV      := rProcessValue;
    xSaturatedHi := FALSE;
    xSaturatedLo := FALSE;
    RETURN;
END_IF;

IF NOT xEnable THEN
    (* Frozen: hold the output, keep tracking the PV for a clean restart. *)
    rPrevPV := rProcessValue;
    RETURN;
END_IF;

(* ---------------------------------------------------------------- *)
(* Derivative on measurement: a setpoint step must not kick the     *)
(* valve or the VFD.                                                *)
(* ---------------------------------------------------------------- *)
IF rSampleTime_s > 0.0 THEN
    rDerivative := rKp * rTd_s / rSampleTime_s * (rPrevPV - rProcessValue);
ELSE
    rDerivative := 0.0;
END_IF;

rRawOutput := rKp * rEffectiveError + rIntegral + rDerivative;
rOutput    := LIMIT(rOutMin, rRawOutput, rOutMax);

(* ---------------------------------------------------------------- *)
(* Anti-windup by back-calculation: the integral only grows while   *)
(* the controller is not clamped against its own direction.         *)
(* ---------------------------------------------------------------- *)
rClamp := rOutput - rRawOutput;
IF (rClamp = 0.0)
   OR ((rClamp < 0.0) AND (rEffectiveError < 0.0))
   OR ((rClamp > 0.0) AND (rEffectiveError > 0.0)) THEN
    IF rTn_s > 0.0 THEN
        rIntegral := rIntegral + rKp * rSampleTime_s / rTn_s * rEffectiveError;
    END_IF;
ELSE
    (* Saturating: unwind the integrator by the clamping difference. *)
    rIntegral := rIntegral + rClamp;
END_IF;

xSaturatedHi := rOutput >= rOutMax;
xSaturatedLo := rOutput <= rOutMin;
rPrevPV      := rProcessValue;

END_FUNCTION_BLOCK
