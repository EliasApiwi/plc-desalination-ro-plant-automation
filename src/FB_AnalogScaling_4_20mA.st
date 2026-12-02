(*
    FB_AnalogScaling_4_20mA.st
    ------------------------------------------------------------------
    Scales a raw 4-20 mA loop current into engineering units and raises
    the standard diagnostics of a live-zero loop:

        rValue   = rRangeLow + (I - 4 mA) / 16 mA * (rRangeHigh - rRangeLow)

    Wire break (< 3.6 mA) invalidates the channel and forces the value to
    12.5 % below the range low, so every consumer sees a fail-low signal
    instead of a stale measurement. Over-range (> 20.5 mA) is clamped to
    the range high and flagged, which is not a fault on its own.
*)

FUNCTION_BLOCK FB_AnalogScaling_4_20mA
VAR_INPUT
    rRaw_mA       : REAL;                 (* measured loop current         *)
    rRangeLow     : REAL;                 (* engineering value at 4 mA     *)
    rRangeHigh    : REAL;                 (* engineering value at 20 mA    *)
    rWireBreak_mA : REAL := 3.6;          (* NAMUR NE43 lower fault level  *)
    rLiveZero_mA  : REAL := 3.8;          (* below this: live zero warning *)
    rOverRange_mA : REAL := 20.5;         (* NAMUR NE43 upper fault level  *)
END_VAR
VAR_OUTPUT
    stChannel     : ST_AnalogChannel;
END_VAR
VAR CONSTANT
    rZero_mA      : REAL := 4.0;
    rSpan_mA      : REAL := 16.0;
    rFullScale_pc : REAL := 100.0;
END_VAR

(* Diagnostics first: the consumers act on the flags, not on the value. *)
stChannel.rRaw_mA     := rRaw_mA;
stChannel.xWireBreak  := rRaw_mA < rWireBreak_mA;
stChannel.xOverRange  := rRaw_mA > rOverRange_mA;
stChannel.xUnderRange := (NOT stChannel.xWireBreak) AND (rRaw_mA < rLiveZero_mA);
stChannel.xValid      := NOT stChannel.xWireBreak;

(* Clamp the loop current so an over-range channel cannot push the
   engineering value past the sensor range. *)
stChannel.rPercent := LIMIT(
    0.0,
    (MAX(rRaw_mA, rZero_mA) - rZero_mA) / rSpan_mA * rFullScale_pc,
    rFullScale_pc);

stChannel.rValue := rRangeLow
                  + stChannel.rPercent / rFullScale_pc * (rRangeHigh - rRangeLow);

(* Fail-low on wire break: 12.5 % below the low range, and the flag tells
   the plant program to use the substitute value or trip. *)
IF stChannel.xWireBreak THEN
    stChannel.rPercent := -12.5;
    stChannel.rValue   := rRangeLow - 0.125 * (rRangeHigh - rRangeLow);
END_IF;

END_FUNCTION_BLOCK
