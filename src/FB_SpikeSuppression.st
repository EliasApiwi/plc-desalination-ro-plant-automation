(*
    FB_SpikeSuppression.st
    ------------------------------------------------------------------
    Transient (spike / surge) protection for an analog channel:

        xTripped  becomes TRUE when the absolute deviation between two
                  consecutive samples exceeds rSpikeThreshold for
                  iSpikeCount samples within rWindow_s - a single noisy
                  sample is ignored, a burst of them is a real spike
        the trip latches for rHoldTime_s (voltage surge, water hammer,
                  ESD contact bounce), then clears if the channel is calm

    The block also passes the filtered value (first-order lag) so a
    controller downstream does not see the spike itself:

        y(k) = y(k-1) + rFilterAlpha * (x(k) - y(k-1))

    A spike is *held out* of the filter: the filter keeps the last good
    sample, so one corrupted reading never moves the control loop.
*)

FUNCTION_BLOCK FB_SpikeSuppression
VAR_INPUT
    rValue           : REAL;
    xEnable          : BOOL := TRUE;
    rSpikeThreshold  : REAL := 5.0;      (* absolute deviation, eng. units *)
    iSpikeCount      : INT := 2;         (* spikes inside the window      *)
    rWindow_s        : REAL := 0.5;
    rHoldTime_s      : REAL := 2.0;
    rFilterAlpha     : REAL := 0.2;      (* 0 = hold, 1 = no filtering    *)
    rCycleTime_s     : REAL := 0.1;
END_VAR
VAR_OUTPUT
    rFilteredValue   : REAL;
    xTripped         : BOOL;
    iSpikeCountNow   : INT;
    xSpikeThisScan   : BOOL;
    rTimeToClear_s   : REAL;
END_VAR
VAR
    rPrevInput       : REAL;
    rWindowElapsed_s : REAL;
    rHoldElapsed_s   : REAL;
    xInit            : BOOL := TRUE;
    iCount           : INT;
END_VAR

IF xInit THEN
    rPrevInput      := rValue;
    rFilteredValue  := rValue;
    xInit           := FALSE;
END_IF;

xSpikeThisScan := FALSE;
rTimeToClear_s := 0.0;

IF NOT xEnable THEN
    rFilteredValue := rValue;
    rPrevInput     := rValue;
    xTripped       := FALSE;
    iSpikeCountNow := 0;
    RETURN;
END_IF;

(* Spike detection on the raw sample. *)
IF ABS(rValue - rPrevInput) > rSpikeThreshold THEN
    xSpikeThisScan := TRUE;
    iCount := iCount + 1;
END_IF;

rWindowElapsed_s := rWindowElapsed_s + rCycleTime_s;
IF rWindowElapsed_s >= rWindow_s THEN
    iSpikeCountNow   := iCount;
    iCount           := 0;
    rWindowElapsed_s := 0.0;
END_IF;

(* A burst of spikes inside the window trips the suppression latch. *)
IF (iCount >= iSpikeCount) AND (iSpikeCount >= 1) THEN
    xTripped       := TRUE;
    rHoldElapsed_s := 0.0;
END_IF;

(* The latch holds for the configured time, then clears. *)
IF xTripped THEN
    rHoldElapsed_s := rHoldElapsed_s + rCycleTime_s;
    rTimeToClear_s := MAX(0.0, rHoldTime_s - rHoldElapsed_s);
    IF rHoldElapsed_s >= rHoldTime_s THEN
        xTripped       := FALSE;
        rHoldElapsed_s := 0.0;
        iCount         := 0;
    END_IF;
END_IF;

(* Filter, holding the last good sample while a spike is present. *)
IF NOT xSpikeThisScan THEN
    rFilteredValue := rFilteredValue
                    + LIMIT(0.0, rFilterAlpha, 1.0) * (rValue - rFilteredValue);
    rPrevInput     := rValue;
END_IF;

END_FUNCTION_BLOCK
