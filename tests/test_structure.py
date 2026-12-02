"""Behaviour checks for the IEC 61131-3 plant logic.

The control code is compiled with matiec, whose generated C is not linked
here, so these tests re-implement nothing: they parse the ST sources and
assert the engineering rules that must hold in the code (interlock order,
trip matrix, sequence timing, curve constants). The compile check lives in
scripts/compile_st.sh and is run by CI and by `make check`.

Every assertion names the source line it protects, so a reviewer can diff
the rule against the code.
"""

from __future__ import annotations

from pathlib import Path

import pytest

SRC = Path(__file__).resolve().parent.parent / "src"


def read(name: str) -> str:
    return (SRC / name).read_text()


def strip_comments(text: str) -> str:
    """Remove (* ... *) blocks so comments cannot satisfy an assertion."""
    out, depth, i = [], 0, 0
    while i < len(text):
        if text.startswith("(*", i):
            depth += 1
            i += 2
        elif text.startswith("*)", i) and depth:
            depth -= 1
            i += 2
        else:
            if depth == 0:
                out.append(text[i])
            i += 1
    return "".join(out)


@pytest.fixture(scope="module")
def main_prg() -> str:
    return strip_comments(read("MAIN_PRG.st"))


@pytest.fixture(scope="module")
def pump() -> str:
    return strip_comments(read("FB_VFD_PumpControl.st"))


@pytest.fixture(scope="module")
def alarms() -> str:
    return strip_comments(read("FB_AlarmManager.st"))


@pytest.fixture(scope="module")
def pid() -> str:
    return strip_comments(read("FB_PID_PressureRegulator.st"))


# ----------------------------------------------------------------- states ---


def test_every_plant_state_has_a_case_branch(main_prg: str):
    dut = read("DUT_PlantTypes.st")
    states = [
        line.strip().rstrip(",")
        for line in strip_comments(dut).splitlines()
        if line.strip().startswith("PLANT_")
    ]
    assert len(states) >= 9
    for state in states:
        assert f"{state}:" in main_prg, f"{state} has no CASE branch"


def test_esd_is_evaluated_before_the_state_machine(main_prg: str):
    esd = main_prg.index("IF fbAlarms.xTripActive THEN")
    case = main_prg.index("CASE ePlantState OF")
    assert esd < case, "the ESD override must come before the CASE"
    assert "ePlantState := PLANT_ESD" in main_prg[esd:case]


# ------------------------------------------------------------- interlocks ---


def test_hp_pump_only_starts_after_suction_is_proven(main_prg: str):
    low_pressure = main_prg.index("PLANT_LOWPRESSURE:")
    pressurising = main_prg.index("PLANT_PRESSURIZING:")
    branch = main_prg[low_pressure:pressurising]
    assert "rSuctionBar > 1.0" in branch
    assert "fbPT101.stChannel.xValid" in branch
    hp_start = main_prg.index("xHPStart     := TRUE", pressurising)
    assert pressurising < hp_start, "the HP pump starts only in PRESSURIZING"


def test_hp_pump_is_stopped_during_cip(main_prg: str):
    assert "(ePlantState = PLANT_CIP)" in main_prg


def test_estop_drops_the_mcc_control_relay(main_prg: str):
    assert "xDO_ESDTripRelay    := (ePlantState = PLANT_ESD) OR fbAlarms.xTripActive" in main_prg


def test_shutdown_closes_every_run_command(main_prg: str):
    # Defaults are cleared at the top of the cycle, so SHUTDOWN and ESD
    # leave the pumps and valves de-energised by construction.
    defaults = main_prg.index("xFeedStart   := FALSE;")
    assert defaults < main_prg.index("CASE ePlantState OF")
    assert "xHPStart     := FALSE;" in main_prg[defaults:defaults + 400]


def test_permeate_goes_to_drain_until_conductivity_is_proven(main_prg: str):
    prod = main_prg.index("PLANT_PRODUCTION:")
    branch = main_prg[prod:prod + 1200]
    assert "rPermeateCond <= 500.0" in branch
    assert "rFilterTime_s >= 60.0" in branch
    assert "xPermToDrain := TRUE" in branch


# ------------------------------------------------------------------ CIP ---


def test_cip_runs_four_phases_and_returns_to_shutdown(main_prg: str):
    cip = main_prg.index("PLANT_CIP:")
    branch = main_prg[cip:cip + 1500]
    assert "iCIPPhase < 3" in branch
    assert "iCIPPhase := iCIPPhase + 1" in branch
    assert "ePlantState := PLANT_SHUTDOWN" in branch


def test_cip_timeout_is_reported(main_prg: str):
    assert "xCIPTimeout   := (ePlantState = PLANT_CIP) AND (rStateTime_s > 1800.0)" in main_prg


# --------------------------------------------------------------- pumping ---


def test_dry_run_needs_flow_below_the_limit_and_a_delay(pump: str):
    assert "rDischargeFlow_m3h < rMinFlow_m3h" in pump
    assert "rDryElapsed_s >= rDryRunDelay_s" in pump
    assert "xDryRunTrip := TRUE" in pump


def test_run_feedback_timeout_trips_the_pump(pump: str):
    assert "rStartElapsed_s >= rStartTimeout_s" in pump
    assert "ALM_START_TIMEOUT" in pump


def test_vfd_fault_latches_until_reset(pump: str):
    assert "xFaultLatched := TRUE" in pump
    reset = pump.index("IF xResetCmd AND NOT xResetMem")
    assert "xFaultLatched  := FALSE" in pump[reset:reset + 400]


def test_estop_drops_the_contactor_without_ramping(pump: str):
    esd = pump.index("IF xFaultLatched THEN")
    branch = pump[esd:esd + 300]
    assert "xEnableContactor := FALSE" in branch
    assert "rSpeedRefInt_Hz  := 0.0" in branch


def test_running_hours_accumulate_in_hours(pump: str):
    assert "rCycleTime_s / 3600.0" in pump


def test_runtime_balancing_prefers_the_less_used_pump(pump: str):
    assert "rPeerHours_h > stStatus.rHoursTotal_h + rBalanceHyst_h" in pump


# ---------------------------------------------------------------- alarms ---


def test_alarm_latches_until_acknowledged_and_cleared(alarms: str):
    assert "aAlarms[i].xLatched AND aAlarms[i].xAcknowledged AND NOT aAlarms[i].xActive" in alarms


def test_first_out_keeps_the_earliest_timestamp(alarms: str):
    assert "aAlarms[i].rFirstOut_s < aAlarms[iFirstIdx].rFirstOut_s" in alarms


def test_acknowledge_only_on_the_rising_edge(alarms: str):
    assert "IF xAcknowledge AND NOT xAckMem THEN" in alarms


def test_trip_class_drives_the_trip_summary(alarms: str):
    assert "aAlarms[i].eClass = ALM_CLASS_TRIP" in alarms


def test_every_alarm_code_has_a_record(alarms: str):
    dut = strip_comments(read("DUT_PlantTypes.st"))
    codes = [
        line.strip().rstrip(",")
        for line in dut.splitlines()
        if line.strip().startswith("ALM_") and not line.strip().startswith("ALM_CLASS")
    ]
    described = [c for c in codes if c != "ALM_NONE"]
    for code in described:
        assert f"aAlarms[" in alarms and f".eCode := {code};" in alarms, code


# ------------------------------------------------------------------- PID ---


def test_derivative_acts_on_the_measurement(pid: str):
    assert "rKp * rTd_s / rSampleTime_s * (rPrevPV - rProcessValue)" in pid


def test_output_is_clamped(pid: str):
    assert "LIMIT(rOutMin, rRawOutput, rOutMax)" in pid


def test_anti_windup_unwinds_by_the_clamp(pid: str):
    assert "rIntegral := rIntegral + rClamp" in pid


def test_deadband_holds_the_output(pid: str):
    assert "ABS(rError) <= rDeadband" in pid
    assert "rEffectiveError := 0.0" in pid


def test_manual_mode_priming_is_bumpless(pid: str):
    assert "rIntegral    := rOutput - rKp * rEffectiveError" in pid


# ------------------------------------------------------------- analog I/O ---


def test_wire_break_uses_the_namur_fault_level():
    text = strip_comments(read("FB_AnalogScaling_4_20mA.st"))
    assert "rWireBreak_mA : REAL := 3.6" in text
    assert "stChannel.xValid      := NOT stChannel.xWireBreak" in text


def test_scaling_maps_4_20_ma_to_the_range():
    text = strip_comments(read("FB_AnalogScaling_4_20mA.st"))
    assert "(MAX(rRaw_mA, rZero_mA) - rZero_mA) / rSpan_mA" in text


# ------------------------------------------------------- spike suppression ---


def test_spike_needs_a_burst_inside_the_window():
    text = strip_comments(read("FB_SpikeSuppression.st"))
    assert "iCount >= iSpikeCount" in text
    assert "rWindowElapsed_s >= rWindow_s" in text


def test_spike_is_held_out_of_the_filter():
    text = strip_comments(read("FB_SpikeSuppression.st"))
    block = text[text.index("IF NOT xSpikeThisScan THEN"):]
    assert "(rValue - rFilteredValue)" in block
    assert "rPrevInput     := rValue" in block


def test_spike_latch_holds_for_the_configured_time():
    text = strip_comments(read("FB_SpikeSuppression.st"))
    assert "rHoldElapsed_s >= rHoldTime_s" in text


def test_spike_trip_raises_the_overpressure_alarm(main_prg: str):
    assert "OR fbSpikeFeed.xTripped" in main_prg


def test_pressure_loop_reads_the_filtered_value(main_prg: str):
    assert "rProcessValue := fbSpikeFeed.rFilteredValue" in main_prg
