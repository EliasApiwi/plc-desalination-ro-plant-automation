[![CI](https://github.com/iliasskjaja/plc-desalination-ro-plant-automation/actions/workflows/ci.yml/badge.svg)](https://github.com/iliasskjaja/plc-desalination-ro-plant-automation/actions/workflows/ci.yml)

# Seawater Desalination RO Plant — PLC Pumping & Dosing Automation

IEC 61131-3 **Structured Text** control package for the high-pressure pumping and
chemical-dosing skid of a seawater reverse-osmosis (RO) desalination plant. The code
targets CODESYS 3.5, Siemens TIA Portal (S7-1500) and OpenPLC, and is written so that
the same sources compile unchanged on all three.

| | |
|---|---|
| **Author** | Iliass Kjaja — ENSA Agadir, Electrical Engineering |
| **Standard** | IEC 61131-3:2013 (ST), PLCopen naming (`FB_`, `FC_`, `DUT_`) |
| **Controller** | S7-1516-3 PN/DP, 100 ms cyclic task (`MainTask`) |
| **Skid** | Feed pump P-101A/B, HP pump P-201A/B, antiscalant dosing P-103 |
| **Capacity** | 25 m³/h permeate, 45 % recovery, 65 bar membrane feed |
| **Verification** | `make check` compiles every POU with `matiec`; 35 source-rule tests |

---

## 1. Scope and plant description

The station takes filtered seawater from the suction tank TK-101, raises it to 65 bar with
two VFD-driven pumps in series, and passes it through two RO pressure vessels in parallel.
Product permeate goes to TK-102 once conductivity is proven; until then it goes to drain.
Concentrate is discharged to the outfall. Antiscalant is dosed into the feed line in
proportion to feed-pump speed.

```
Seawater intake ──► TK-101 ──► P-101A/B ──► cartridge filters ──► P-201A/B ──► RO vessels
                     │  level            feed 4–20 mA        65 bar        │        │
                     │                                                        │        └─► permeate ──► CT-103 ──► TK-102 / drain
                     └─ XV-103 flush                                        concentrate ──► XV-102 ──► outfall
```

Everything the PLC owns is on this skid: pump commands and speed references, the six
motorised valves, the dosing pump, the alarm horn/beacon, and the ESD relay that removes
the MCC control voltage. The membrane itself has no actuators — it is protected by trips.

### Design data used by the code

| Quantity | Value | Where |
|----------|-------|-------|
| Membrane feed pressure setpoint | **65 bar** | `src/MAIN_PRG.st` PID setpoint |
| Feed pressure trip | **72 bar** | `xOverPressure`, `FB_AlarmManager` |
| Feed flow, dry-run limit | **2.0 m³/h** for 10 s | `FB_VFD_PumpControl` |
| Membrane ΔP trip | **1.5 bar** (switch at 1.2 bar) | `xHighDP` |
| Permeate conductivity — alarm | **1 000 µS/cm** | `xHighCond` |
| Permeate conductivity — product valve | **≤ 500 µS/cm for 60 s** | `PLANT_PRODUCTION` |
| CIP phases | 4 × 300 s (flush, caustic, soak, rinse) | `PLANT_CIP` |
| CIP timeout | 1 800 s (watchdog backstop; a normal clean finishes at 4 × 300 s) | `xCIPTimeout` |
| Task cycle | 100 ms | `rCycleTime_s` |

Assumed where the brief was silent: 25 m³/h permeate, seawater at 42 000 µS/cm and 18 °C,
membrane array 2 × 6 vessels with 6 elements each, and a 65 bar setpoint with a 72 bar
mechanical relief setting.

---

## 2. Repository layout

```
.
├── src/
│   ├── DUT_PlantTypes.st            enums and structs (states, telemetry, alarms)
│   ├── FB_AnalogScaling_4_20mA.st   4–20 mA scaling + NAMUR NE43 diagnostics
│   ├── FB_PID_PressureRegulator.st  positional PID, anti-windup, bumpless A/M
│   ├── FB_VFD_PumpControl.st        one VFD pump: ramps, trips, hours, balancing
│   ├── FB_AlarmManager.st           first-out latching annunciator
│   ├── FB_SpikeSuppression.st       transient rejection for the pressure loop
│   ├── GVL_IO.st                    hardware tag map (49 located tags)
│   └── MAIN_PRG.st                  OB1: sequence, interlocks, IO mapping
├── docs/
│   └── IO_List.md                   tag & hardware I/O schedule, ESD matrix
├── scripts/
│   └── compile_st.sh                builds all POUs into one file, runs matiec
├── tests/
│   ├── test_structure.py            32 engineering-rule assertions on the sources
│   └── test_start_edge.py           3 assertions on the edge-triggered start
├── Makefile                         `make check` = compile + pytest
└── README.md
```

---

## 3. P&ID

```mermaid
flowchart LR
    SEA(["Seawater intake"]) -->|"manual gate"| TK["TK-101<br/>suction tank<br/>LT-105 0–100 %"]
    TK -->|"suction"| FP["P-101A / P-101B<br/>feed pump<br/>VFD-101 · 30–50 Hz"]
    FP -->|"4–20 mA"| FT["FT-102<br/>feed flow<br/>0–40 m³/h"]
    FT --> CF["Cartridge<br/>filters 5 µm"]
    CF -->|"PT-101 0–4 bar"| HP["P-201A / P-201B<br/>HP pump<br/>VFD-102 · 30–50 Hz"]
    HP -->|"PT-102 0–80 bar"| HDR["Feed header<br/>65 bar"]
    DOS["P-103<br/>antiscalant<br/>dosing"] -.->|"injection"| HDR
    HDR --> V1["RO vessel 1<br/>6 × 8-inch elements"]
    HDR --> V2["RO vessel 2<br/>6 × 8-inch elements"]
    V1 -->|"PDT-104 ΔP 0–5 bar"| CONC
    V2 -->|"PDT-104 ΔP 0–5 bar"| CONC
    CONC["Concentrate<br/>header"] --> XV2["XV-102<br/>concentrate valve"] --> OUT(["Outfall"])
    V1 -->|"permeate"| CT["CT-103<br/>0–2 000 µS/cm"]
    V2 -->|"permeate"| CT
    CT --> XV4["XV-104<br/>to tank"]
    CT --> XV5["XV-105<br/>to drain"]
    XV4 --> TK2["TK-102<br/>product tank<br/>LS-107 high"]
    XV5 --> DR(["Drain"])
    XV1["XV-101<br/>feed valve"] -.-> FP
    XV3["XV-103<br/>flush valve"] -.-> CF
    CIP["CIP skid<br/>P-104 + heater"] -.->|"clean-in-place"| V1
    CIP -.-> V2
```

Instrument tags used above are the same ones in `docs/IO_List.md`; `XV-101` is the feed
isolation valve, `XV-102` concentrate, `XV-103` flush, `XV-104`/`XV-105` the permeate
diverter pair, and `PDT-104` the differential-pressure transmitter across the vessels.

---

## 4. GRAFCET / SFC

Nine steps, one active at a time. Transitions are the conditions in `src/MAIN_PRG.st`;
the numbers in brackets are the state-time guards.

```mermaid
stateDiagram-v2
    [*] --> PLANT_IDLE
    PLANT_IDLE --> PLANT_PRESTART: StartPB AND permits OK<br/>(level, tank, no wire break)
    PLANT_PRESTART --> PLANT_FLUSHING: t > 5 s AND StartPB held
    PLANT_PRESTART --> PLANT_SHUTDOWN: t > 5 s AND StartPB released
    PLANT_FLUSHING --> PLANT_LOWPRESSURE: t > 20 s
    PLANT_LOWPRESSURE --> PLANT_PRESSURIZING: t > 5 s AND PT-101 > 1.0 bar AND valid
    PLANT_LOWPRESSURE --> PLANT_SHUTDOWN: t > 60 s (suction never proven)
    PLANT_PRESSURIZING --> PLANT_PRODUCTION: PT-102 > 55 bar
    PLANT_PRESSURIZING --> PLANT_SHUTDOWN: t > 120 s (65 bar not reached)
    PLANT_PRODUCTION --> PLANT_PRODUCTION: CT-103 ≤ 500 µS/cm for 60 s → tank
    PLANT_PRODUCTION --> PLANT_SHUTDOWN: StopPB OR field stop OR local mode
    PLANT_PRODUCTION --> PLANT_CIP: CIP selector ON
    PLANT_CIP --> PLANT_SHUTDOWN: 4 phases × 300 s complete
    PLANT_SHUTDOWN --> PLANT_IDLE: t > 15 s
    PLANT_IDLE --> PLANT_ESD: any TRIP alarm
    PLANT_PRESTART --> PLANT_ESD: any TRIP alarm
    PLANT_FLUSHING --> PLANT_ESD: any TRIP alarm
    PLANT_LOWPRESSURE --> PLANT_ESD: any TRIP alarm
    PLANT_PRESSURIZING --> PLANT_ESD: any TRIP alarm
    PLANT_PRODUCTION --> PLANT_ESD: any TRIP alarm
    PLANT_CIP --> PLANT_ESD: any TRIP alarm
    PLANT_SHUTDOWN --> PLANT_ESD: any TRIP alarm
    PLANT_ESD --> PLANT_IDLE: ResetPB AND cause gone AND no trip latched
```

`PLANT_ESD` is reached from **every** step, and the check sits above the `CASE` in OB1,
so no state can outvote a trip. In `PLANT_ESD` the default command block has already
cleared the pump run bits, the speed references, the valve solenoids and the dosing
command; the ESD relay K-103 is de-energised at the same scan.

### Step actions

| Step | Pumps | Valves | Other | Exit condition |
|------|-------|--------|-------|----------------|
| `PLANT_IDLE` | stopped | all closed | horn/beacon per alarms | start PB + permits |
| `PLANT_PRESTART` | stopped | XV-103 open | permit check, 5 s settle | 5 s, start still held |
| `PLANT_FLUSHING` | P-101 at 30 Hz | XV-101, XV-103 open | low-pressure flush of the cartridge filters | 20 s |
| `PLANT_LOWPRESSURE` | P-101 at 40 Hz | XV-101, XV-102 open | prove PT-101 > 1.0 bar before the HP pump may run | suction proven or 60 s |
| `PLANT_PRESSURIZING` | P-101 45 Hz, P-201 ramping under PID | XV-101, XV-102 open | PID enabled at 65 bar setpoint | PT-102 > 55 bar or 120 s |
| `PLANT_PRODUCTION` | both running, PID in auto | XV-101, XV-102 open; XV-104 or XV-105 | dosing runs with P-101; conductivity validation 60 s | stop, CIP selector, trip |
| `PLANT_CIP` | P-101 at 25 Hz, P-104 running | XV-103, XV-102, XV-105 | four 300 s phases, HP pump locked out | 4 phases done or 1 800 s |
| `PLANT_SHUTDOWN` | ramping down | all closing | 15 s controlled depressurisation | 15 s |
| `PLANT_ESD` | contactors dropped | all closed | ESD relay off, alarms latched | reset with cause gone |

---

## 5. Control narrative

**Start.** The operator presses Start on the local panel with the selector in Remote. The
PLC checks the permits — suction level not low, product tank not full, no 4–20 mA wire
break, PT-101 valid — and only then leaves Idle. Start is edge-triggered through
`xStartEdge`, so a stuck or held pushbutton cannot restart the plant after a stop.

**Flush.** 20 s at 30 Hz with the flush valve open displaces stagnant water from the
cartridge filters and the dead legs before the membranes see pressure.

**Low pressure.** The feed pump runs at 40 Hz with the concentrate path open. The HP pump
is held off until PT-101 proves more than 1.0 bar for 5 s: running a high-pressure pump
dry destroys the mechanical seal in seconds, and the suction transmitter is the only
device that can see a closed suction valve before the flow switch does.

**Pressurisation.** The HP pump ramps from 30 Hz at 4 Hz/s under PID control. The feed
pump is fixed at 45 Hz. Production is declared when PT-102 passes 55 bar; if 65 bar is
not reached within 120 s the plant goes to a controlled shutdown rather than sitting at
part pressure with a dead-headed pump.

**Production.** The PID holds 65 bar by trimming HP speed between 30 and 50 Hz. Permeate
goes to drain until CT-103 has been below 500 µS/cm continuously for 60 s — this is the
flush-out of the initial high-salinity slug — and then to the product tank. If
conductivity rises above 500 µS/cm the timer resets and the diverter returns to drain;
above 1 000 µS/cm the annunciator raises `ALM_HIGH_COND` as a warning while production
continues. Antiscalant dosing is enabled with the feed pump and its stroke follows feed
speed, so the dose stays proportional when the plant turndowns.

**CIP.** With the CIP selector on and the plant in production, the sequence stops the HP
pump, opens the CIP path and runs four 300 s phases: flush, caustic circulation, soak and
rinse. The HP pump is explicitly held off for the whole of `PLANT_CIP`, and permeate goes
to drain so no chemical reaches TK-102. A CIP that has not finished in 1 800 s raises
`ALM_CIP_TIMEOUT` and abandons the clean.

**Stop.** A stop command closes the sequence: pumps ramp down, valves close after the
pumps, and Idle is reached 15 s later. Losing Remote/Local, the field stop or the ESD
contact produces the same stop path, and a trip alarm jumps straight to `PLANT_ESD`.

**ESD.** Any trip-class alarm latches `PLANT_ESD`. The block clears every run command in
the same scan, de-energises the ESD relay, and refuses a restart until Reset is pressed
**and** the cause is gone **and** no trip is latched. Reset is edge-triggered, so holding
the button does not mask a returning fault.

---

## 6. Control mathematics

### 6.1 4–20 mA scaling

```
mA   = raw / 27648 × 20
EU   = EU_low + (mA − 4) / 16 × (EU_high − EU_low)
```

with `raw ∈ [0, 27648]` from the S7 analog card. The live zero (4 mA ⇒ raw 5 529) is what
makes wire-break detection possible: a dead loop reads ~0 mA, which is a *lower* current
than any valid measurement. `FB_AnalogScaling_4_20mA` therefore flags
`xWireBreak` below 3.6 mA (NAMUR NE43) and clamps the value to 12.5 % below the range low
so a consumer that ignores the flag still fails in the safe direction.

```
PT-102 example, 65 bar on a 0–80 bar span:
mA  = 4 + 65 / 80 × 16            = 17.00 mA
raw = 17.00 / 20 × 27648          = 23 500
```

### 6.2 PID pressure regulator

Positional form, derivative on measurement (no setpoint kick), back-calculation
anti-windup:

```
e(k)  = SP − PV                        (zeroed inside the deadband)
P(k)  = Kp · e(k)
I(k)  = I(k−1) + Kp · Ts / Tn · e(k)
D(k)  = Kp · Td / Ts · (PV(k−1) − PV(k))
y_raw = P + I + D
y     = LIMIT(0, y_raw, 100)
I(k)  = I(k) + (y − y_raw)             ← unwinds by exactly the clamp
```

In manual the output follows `rManualOut` and the integral is pre-loaded with
`I = y − Kp · e`, so switching back to auto starts from the current output — bumpless in
both directions. With `Ts = 0.1 s`, `Kp = 1.2`, `Tn = 12 s`, `Td = 0.8 s` and a 0.15 bar
deadband, the loop is deliberately slow: a 700 m³/h seawater RO train has a long hydraulic
time constant and fast pressure loops fatigue the membrane interconnectors.

### 6.3 VFD speed and affinity laws

```
speed_ref_Hz = 30 + PID_output / 100 × 20        (30…50 Hz mapped to 0…100 %)
raw_AO       = speed_ref_Hz / 50 × 27648
Q ∝ n,   H ∝ n²,   P ∝ n³
```

The cubic law is why turndown saves energy: at 40 Hz the HP pump absorbs
`(40/50)³ = 51 %` of its 50 Hz power. It is also why the HP pump minimum is 30 Hz — below
that the stage cannot hold 65 bar and the check valve chatters.

### 6.4 Recovery and specific energy

```
Recovery      = Q_permeate / Q_feed × 100 %          (published in stPlant.rRecovery_pc)
Specific energy = P_motor / Q_permeate   [kWh/m³]
```

At 25 m³/h permeate and 45 % recovery the feed is 55.6 m³/h; with 65 bar and 78 % pump
efficiency the HP shaft power is `Q·H·ρ·g / η ≈ 55.6/3600 × 65e5 × 1025 / 0.78 ≈ 132 kW`,
about **5.3 kWh/m³** before energy-recovery devices.

### 6.5 Transient (spike) rejection

Water hammer and VFD switching produce single-sample pressure spikes that would trip the
over-pressure alarm or kick the PID. `FB_SpikeSuppression` counts samples whose
sample-to-sample deviation exceeds 5 bar; two such samples inside 0.5 s latch a spike for
2 s. While latched the filter holds its last good value, so the PID never sees the spike,
and the latch raises `ALM_OVERPRESSURE` so the event is still recorded. The filter itself
is a first-order lag:

```
y(k) = y(k−1) + α · (x(k) − y(k−1)),   α = 0.25 at 100 ms  (τ ≈ 0.3 s)
```

---

## 7. Function blocks

| Block | Responsibility | Key outputs |
|-------|----------------|-------------|
| `FB_AnalogScaling_4_20mA` | raw → mA → EU, NE43 wire break / over-range, fail-low substitute | `stChannel.xValid`, `xWireBreak`, `rValue` |
| `FB_PID_PressureRegulator` | positional PID, derivative on PV, back-calculation, deadband, bumpless A/M | `rOutput`, `xSaturatedHi/Lo` |
| `FB_VFD_PumpControl` | start/stop ramps, run-feedback timeout, dry run, over-current, over-temperature, ESD drop, running hours, duty/standby balancing | `xRunDrive`, `rSpeedRef_Hz`, `stStatus` |
| `FB_AlarmManager` | 10-record table, latch, rising-edge ack, first-out, trip summary | `eFirstOut`, `rFirstOut_s`, `xTripActive` |
| `FB_SpikeSuppression` | spike burst detection with hold, first-order filter that ignores spikes | `xTripped`, `rFilteredValue` |

All timers are `REAL` second counters advanced by `rCycleTime_s` rather than vendor
timer instances, so the blocks run identically in a 10 ms OB1, a 100 ms task and the
OpenPLC 100 ms runtime — and they can be unit-tested without a PLC.

### Duty/standby balancing

`FB_VFD_PumpControl` accumulates `rHoursTotal_h += rCycleTime_s / 3600` while running and
sets `xDutyPreferred` when its peer has more than 50 h more runtime. Both pumps are wired
with `ROLE_DUTY` in this skid because the standby pump is changed over by the MCC; the
output is published to the HMI so the operator can see which unit is due.

---

## 8. Safety interlock and 24 V DC wiring

```
   24 V DC PSU (10 A)
        │
        ├──────────────┬─────────────────────────────┐
        │              │                             │
   ┌────▼────┐   ┌─────▼──────┐                ┌─────▼─────┐
   │ S-101   │   │ S-104      │                │ S-105     │
   │ E-STOP  │   │ STOP (NC)  │                │ RESET (NO)│
   │ (NC)    │   └─────┬──────┘                └─────┬─────┘
   └────┬────┘         │                             │
        │              │                             │
   ┌────▼──────────────▼─────────────────────────────▼─────┐
   │  Safety relay K-201  (dual channel, monitored reset)  │
   │  S11/S12 ── E-stop NC ── S21/S22 ── loop back         │
   └────┬───────────────────────────────┬──────────────────┘
        │                               │
        │ 13/14                         │ 23/24
   ┌────▼─────────┐                ┌────▼──────────────┐
   │ K-101 / K-102│                │ K-103 ESD relay   │
   │ MCC control  │                │ drops MCC bus     │
   │ voltage      │                │ on trip / power   │
   └──────────────┘                └───────────────────┘
        │
        └──► PLC DI  %IX0.0 (xDI_ESD) — annunciation only

   Analog loop, 2-wire transmitter:
   +24 V ──► transmitter (+) ──► signal ──► AI+ ──┐
                        │                          ├── 250 Ω ──► 0…20 mA input
                        └──────────── return ──────┘
   screen bonded to PE at the panel end only.
```

ASCII version of the same interface, for the terminal:

```
 +24V ──[S-101 NC]──[S-104 NC]──┬──[K-201 S11]──[K-201 S21]── 0V
                                │
                                └── %IX0.0  xDI_ESD

 +24V ──[S-105 NO]── %IX0.4  xDI_ResetPB
 +24V ──[LS-106 NC]─ %IX0.6  xDI_SuctionLevelLow
 +24V ──[PS-108 NC]─ %IX1.2  xDI_HPOverpressure

 %QX0.1 ──[K-101 coil]── 0V        (feed contactor)
 %QX0.3 ──[K-102 coil]── 0V        (HP contactor)
 %QX1.6 ──[K-103 coil]── 0V        (ESD relay, energised = healthy)
 %QX0.4 ──[XV-101 open solenoid]── 0V
 %QX0.5 ──[XV-101 close solenoid]── 0V

 %IW2  ◄── PT-102 (4…20 mA, 0…80 bar)
 %QW2  ──► VFD-102 analog input (0…50 Hz)
```

The safety function is hard-wired through K-201 to the MCC; the PLC reads the same
contacts only for annunciation and sequencing. That separation keeps the safety integrity
of the stop independent of the standard CPU and of this program.

Fail-safe rules applied in `src/GVL_IO.st` and the wiring:

- All stop/trip devices are **normally closed** — a broken wire trips.
- Valve solenoids are **energise-to-open** — loss of power closes them.
- The ESD relay K-103 is **energise-to-run**, wired through an NC contact of K-201.
- VFDs are configured to **stop on loss of the 4–20 mA reference**, so a broken AO wire
  stops the pump rather than running it at an undefined speed.
- Outputs default to FALSE in the OB1 default command block before the `CASE`, so every
  state explicitly re-asserts what it needs.

---

## 9. Alarms

| Code | Message | Class | Cause | Clears when |
|------|---------|-------|-------|-------------|
| `ALM_ESD` | Emergency stop active — plant tripped | TRIP | S-101 or field stop | ack + reset pressed + cause gone |
| `ALM_LOW_LEVEL` | Suction tank low level — pumps locked out | TRIP | LS-106 | level restored + ack |
| `ALM_DRYRUN` | Dry run: no flow at pump discharge | TRIP | running with FT-102 < 2 m³/h for 10 s | ack, flow restored |
| `ALM_HIGH_DP` | Membrane differential pressure high | TRIP | PDT-104 > 1.5 bar or PDS-104 | ack, ΔP back in range |
| `ALM_HIGH_COND` | Permeate conductivity above limit | WARN | CT-103 > 1 000 µS/cm | ack, conductivity normal |
| `ALM_OVERPRESSURE` | Feed pressure above 72 bar | TRIP | PT-102 > 72 bar, PS-108, spike latch | ack, pressure normal |
| `ALM_VFD_FAULT` | VFD fault feedback | TRIP | drive fault relay, over-current, over-temp | ack + drive reset |
| `ALM_WIRE_BREAK` | 4–20 mA loop wire break | WARN | any critical loop < 3.6 mA | ack, loop healthy |
| `ALM_CIP_TIMEOUT` | CIP recirculation not completed | WARN | CIP > 1 800 s | ack |
| `ALM_START_TIMEOUT` | Pump did not reach minimum speed | TRIP | run feedback missing after 20/25 s | ack + reset |

First-out: each record keeps its own timestamp (`rFirstOut_s`, PLC run-time seconds) and
`eFirstOut` reports the earliest active alarm — the root cause, not the flood that
followed it. Alarm records are initialised once, from a table in `FB_AlarmManager`, so
the message text and class live in one place.

---

## 10. Tuning

| Loop | Parameter | Value | Reason |
|------|-----------|-------|--------|
| Feed pressure | `Kp` | 1.2 %/bar | ~23 bar of proportional band over 30–50 Hz |
| | `Tn` | 12 s | slower than the pump ramp so the two do not fight |
| | `Td` | 0.8 s | damps the water-hammer ring at ~1 Hz |
| | deadband | 0.15 bar | stops the drive hunting on transmitter noise |
| | output limits | 0 / 100 % | maps to 30 / 50 Hz |
| Spike filter | threshold / count / window | 5 bar / 2 / 0.5 s | ignores a single bad sample, catches a burst |
| | hold | 2 s | covers the pressure transient after a valve move |
| | α | 0.25 | τ ≈ 0.3 s at 100 ms |
| Pump ramps | feed / HP | 10 / 4 Hz·s⁻¹ | HP slower: the membrane sees the ramp |
| Dry run | flow / delay | 2.0 m³/h / 10 s | below the seal's minimum wetting flow |
| Runtime balance | hysteresis | 50 h | avoids swapping on every stop |

---

## 11. Build, test and simulate

### 11.1 Host-side checks (no PLC needed)

```bash
make check          # compile every POU with matiec, then run the rule tests
make test           # pytest only
make compile        # ST → C via matiec (builds matiec if it is missing)
```

`compile_st.sh` looks for `iec2c` in `$IEC2C`, on `PATH`, and in `/tmp/matiec*`. If none
is found it clones and builds matiec into `.tools/matiec` (needs `git`, `autoconf`,
`automake` and a C++ compiler, about 25 s on four cores); set `IEC2C_NO_BOOTSTRAP=1` to
fail instead of building.

`make check` runs `scripts/compile_st.sh`, which concatenates the DUTs, the five function
blocks and `MAIN_PRG`, appends a `CONFIGURATION` with the `GVL_IO` globals and a 100 ms
`MainTask`, and compiles the result with `matiec`. A clean run produces the C sources in
`build/` and the located-tag table in `build/LOCATED_VARIABLES.h`.

The 35 tests across `tests/test_structure.py` and `tests/test_start_edge.py` do not
re-implement the control logic. They
parse the sources and assert the engineering rules a reviewer would check by hand: ESD is
evaluated before the state machine, the HP pump cannot start without proven suction, the
ESD drops the MCC relay, permeate stays on drain until conductivity is proven, every
alarm code has a record, the PID derivative acts on the measurement, and the spike filter
holds its last good sample. Each assertion names the source line it protects.

### 11.2 CODESYS 3.5

1. **File → New Project → Standard project**, device *CODESYS Control Win V3* (or your
   S7-1500 via the TIA import).
2. In the device tree, right-click **Application → Add Object → POU** for each file, or
   simply drag the `.st` files from `src/` onto the Application node; CODESYS creates the
   POUs with the right type from the `FUNCTION_BLOCK` / `PROGRAM` header.
3. Add a **Global Variable List** named `GVL_IO` and paste the contents of
   `src/GVL_IO.st`. Keep the `AT %IX…` addresses — CODESYS maps them to the configured
   I/O modules.
4. **MAIN_PRG** is already the program of the *PLC_PRG* task; set the task interval to
   **100 ms** to match `rCycleTime_s`.
5. **Build → Generate code**, then **Online → Simulation** to run without hardware.
   Force `xDI_StartPB` TRUE for one scan to step through the sequence; watch `ePlantState`
   in the watch window.

### 11.3 OpenPLC Editor / Runtime

1. **File → New** and choose the *OpenPLC Runtime v3* target.
2. Create the POUs in this order — `DUT_PlantTypes`, then the five `FB_` files, then
   `MAIN_PRG` — by pasting each file into a new POU of the matching type. OpenPLC compiles
   in declaration order, so the DUTs must exist before the FBs.
3. Create a *Global Variable List* `GVL_IO` with the located tags from `src/GVL_IO.st`
   (`%IX`, `%QX`, `%IW`, `%QW` addresses are accepted as-is).
4. Set the task cycle to **100 ms** and compile. OpenPLC generates the same C through
   matiec, so a source that compiles with `make compile` compiles here.
5. **Simulation**: start the runtime, then use the OpenPLC web interface to force inputs
   (`%IX0.2` start, `%IX0.6` level) and watch `%QX` outputs and `ePlantState`.

> OpenPLC's matiec build rejects `:= 0` initialisers inside `TYPE … ( … )` enumerations,
> so the enums in this project carry no explicit values — the first member is 0 by
> position. The same files load unchanged in CODESYS, which accepts both forms.

### 11.4 TIA Portal (S7-1500)

Create the FBs and FCs as **Function Block (ST)**, the DUTs as **PLC data types**, and the
tag map as a **tag table** with the absolute addresses from `docs/IO_List.md`. The
`VAR_EXTERNAL` block in `MAIN_PRG` is not needed in TIA (globals resolve directly) but is
harmless — TIA ignores it once the tag table exists. Set OB1's cycle to 100 ms or call
`MAIN_PRG` from a 100 ms cyclic OB.

---

## 12. Engineering decisions and assumptions

- **65 bar, not 60.** Seawater at 18 °C needs roughly 55–60 bar osmotic pressure plus
  losses; 65 bar gives margin for fouling without exceeding the 72 bar vessel rating.
- **Two pumps in series, one duty each.** Feed (P-101) and HP (P-201) are separate
  services; the "A/B" pairs are mechanical standby changed over at the MCC.
- **Conductivity gate at 500 µS/cm for 60 s.** The first permeate after a start carries
  the high-salinity flush; 60 s of continuous quality is the shortest window that avoids
  dumping a slug into TK-102 on a noisy transmitter.
- **CIP locked away from production.** The HP pump is explicitly stopped in `PLANT_CIP`
  and permeate is forced to drain, so a mis-set selector cannot send caustic to the tank.
- **No vendor timers.** `REAL` counters keep the blocks portable across CODESYS, TIA and
  OpenPLC and make them testable on a laptop.
- **Assumed**: 25 m³/h permeate, 45 % recovery, 42 000 µS/cm feed, 2 × 6 vessels, 100 ms
  task, 24 V DC control with 230 V AC MCC, S7-1516 as the reference CPU.

---

## 13. References

1. IEC 61131-3:2013 — *Programmable controllers, Part 3: Programming languages*.
2. PLCopen — *Coding Guidelines for IEC 61131-3* (naming and structure rules).
3. IEC 61508 / ISO 13849-1 — functional safety of the E-stop loop (K-201, K-103).
4. NAMUR NE43 — *Standardisation of the signal level for the failure information of
   digital transmitters* (3.6 / 20.5 mA thresholds).
5. IEC 60534 / ISA-75 — control valve sizing and fail-safe position.
6. Hydranautics / DOW — *RO membrane technical manual* (flux, ΔP and CIP limits).

## License

MIT, see [LICENSE](LICENSE). Author: Iliass Kjaja, electrical engineering and automation student. This is a simulation and teaching project, not a certified engineering tool.
