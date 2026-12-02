# PLC Tag & Hardware I/O Schedule

**Project:** Seawater Desalination RO Pumping & Chemical Dosing Station
**Document:** `docs/IO_List.md` — Rev B
**Controller:** Siemens S7-1516-3 PN/DP (fallback: OpenPLC Runtime on a Raspberry Pi 4 with the same tag names)
**Author:** Iliass Kjaja

All tag names below are the exact identifiers declared in `src/GVL_IO.st` and referenced
through `VAR_EXTERNAL` in `src/MAIN_PRG.st`. The address column uses IEC 61131-3 direct
representation; `%IX0.0` is byte 0, bit 0 of the input process image. CODESYS and TIA Portal
resolve the same names through their own device trees, so the program body never changes
when the target controller changes.

---

## 1. Hardware configuration

| Slot | Module | Order number | Channels used | Purpose |
|------|--------|--------------|---------------|---------|
| 1 | CPU S7-1516-3 PN/DP | 6ES7 516-3AN02-0AB0 | — | Program, PROFINET to VFDs and HMI |
| 2 | DI 16 × 24 V DC, basic | 6ES7 521-1BH10-0AA0 | 16 | Field switches, pushbuttons, VFD status |
| 3 | DI 16 × 24 V DC, basic | 6ES7 521-1BH10-0AA0 | 4 | CIP selector, remote/local, valve feedback |
| 4 | DQ 16 × relay, 2 A | 6ES7 522-1HH01-0AA0 | 15 | Valve solenoids, contactor coils, horn |
| 5 | AI 8 × 0/4…20 mA, HF | 6ES7 531-7NF10-0AB0 | 8 | Pressure, flow, conductivity |
| 6 | AI 8 × 0/4…20 mA, HF | 6ES7 531-7NF10-0AB0 | 3 | Tank level, ΔP, motor currents |
| 7 | AQ 4 × 0/4…20 mA | 6ES7 532-5HD00-0AB0 | 3 | VFD speed references, dosing stroke |
| 8 | PM 190W 120/230 V AC | 6ES7 507-0RA00-0AB0 | — | 24 V DC system supply (10 A) |

Analog modules are configured for the **0…20 mA** measuring range so that a wire break
reads near zero instead of being clamped at 4 mA by the module itself. Loop diagnostics
are then done in software by `FB_AnalogScaling_4_20mA`, which is the only place the
NAMUR NE43 thresholds appear.

Spare capacity: 4 DI (slot 3), 1 DO (slot 4), 5 AI, 1 AO. One spare DO is reserved for the
future antiscalant tank low-level alarm beacon.

---

## 2. Digital inputs — 24 V DC, sink/source selectable

`NC` = normally closed contact. The PLC reads **TRUE = healthy** for every NC device,
which is the fail-safe convention: a broken wire looks like a trip, never like a permit.

| Tag | Address | Type | Device | Contact | Fail-safe state | Description |
|-----|---------|------|--------|---------|-----------------|-------------|
| `xDI_ESD` | `%IX0.0` | BOOL | S-101 emergency stop, latching mushroom | NC | TRUE = healthy; FALSE trips | Category 3 stop, hard-wired to the safety relay **and** read by the PLC |
| `xDI_FieldStop` | `%IX0.1` | BOOL | S-102 field stop pushbutton | NC | TRUE = healthy; FALSE stops | Stops the sequence via `xStopCmd`, no ESD latch |
| `xDI_StartPB` | `%IX0.2` | BOOL | S-103 start pushbutton, illuminated | NO | FALSE = idle | Rising edge starts `PLANT_PRESTART` from `PLANT_IDLE` |
| `xDI_StopPB` | `%IX0.3` | BOOL | S-104 stop pushbutton | NC | TRUE = healthy; FALSE stops | `xStopCmd` includes `NOT xDI_StopPB` |
| `xDI_ResetPB` | `%IX0.4` | BOOL | S-105 reset / acknowledge | NO | FALSE = no action | Rising edge acknowledges alarms; also clears ESD once the cause is gone |
| `xDI_SuctionLevelHigh` | `%IX0.5` | BOOL | LS-105 suction tank high-high | NO | FALSE = no trip | Reserved for future seawater intake control |
| `xDI_SuctionLevelLow` | `%IX0.6` | BOOL | LS-106 suction tank low-low float | NC | TRUE = level OK | FALSE raises `ALM_LOW_LEVEL`, a trip |
| `xDI_PermeateTankHigh` | `%IX0.7` | BOOL | LS-107 product tank high float | NC | TRUE = tank has room | FALSE blocks the start permit and diverts permeate to drain |
| `xDI_FeedFlowSwitch` | `%IX1.0` | BOOL | FSL-102 feed line flow switch | NO | FALSE = no flow | Cross-check for the 4–20 mA flow transmitter |
| `xDI_PermeateFlowSwitch` | `%IX1.1` | BOOL | FSL-106 permeate flow switch | NO | FALSE = no flow | Cross-check for FT-106 |
| `xDI_HPOverpressure` | `%IX1.2` | BOOL | PS-108 mechanical pressure switch, 72 bar | NC | TRUE = pressure OK | FALSE raises `ALM_OVERPRESSURE`, a trip |
| `xDI_MembraneDPHigh` | `%IX1.3` | BOOL | PDS-104 differential pressure switch | NC | TRUE = ΔP OK | FALSE raises `ALM_HIGH_DP`, a trip |
| `xDI_FeedVFDReady` | `%IX1.4` | BOOL | VFD-101 status relay, ready | NO | FALSE = not ready | Permit for the feed pump start |
| `xDI_FeedVFDFault` | `%IX1.5` | BOOL | VFD-101 status relay, fault | NO | FALSE = no fault | TRUE raises `ALM_VFD_FAULT` |
| `xDI_HPVFDReady` | `%IX1.6` | BOOL | VFD-102 status relay, ready | NO | FALSE = not ready | Permit for the HP pump start |
| `xDI_HPVFDFault` | `%IX1.7` | BOOL | VFD-102 status relay, fault | NO | FALSE = no fault | TRUE raises `ALM_VFD_FAULT` |
| `xDI_CIPModeSelected` | `%IX2.0` | BOOL | S-110 CIP selector, key switch | NO | FALSE = production mode | Starts `PLANT_CIP` from `PLANT_PRODUCTION` only |
| `xDI_RemoteLocal` | `%IX2.1` | BOOL | S-111 local/remote selector | — | 1 = remote (PLC commands) | 0 forces `xStopCmd`, so the field panel keeps priority |
| `xDI_FeedValveOpenFB` | `%IX2.2` | BOOL | XV-101 limit switch, open | NO | FALSE = not proven open | Diagnostic only, does not block the sequence |
| `xDI_ConcValveOpenFB` | `%IX2.3` | BOOL | XV-102 limit switch, open | NO | FALSE = not proven open | Diagnostic only |

---

## 3. Digital outputs — relay, 24 V DC coils

Every output is **de-energise-to-safe**: a PLC stop, a blown fuse or an ESD drops the
relay and the field device goes to the state in the last column.

| Tag | Address | Type | Load | Rated current | Behaviour on PLC stop / ESD |
|-----|---------|------|------|---------------|-----------------------------|
| `xDO_FeedPumpRun` | `%QX0.0` | BOOL | VFD-101 digital input DI1 (run) | 7 mA @ 24 V | De-energised: feed pump ramps to 0 Hz |
| `xDO_FeedPumpEnable` | `%QX0.1` | BOOL | K-101 input contactor coil | 0.35 A | De-energised: contactor drops |
| `xDO_HPPumpRun` | `%QX0.2` | BOOL | VFD-102 digital input DI1 (run) | 7 mA | De-energised: HP pump ramps to 0 Hz |
| `xDO_HPPumpEnable` | `%QX0.3` | BOOL | K-102 input contactor coil | 0.35 A | De-energised: contactor drops |
| `xDO_FeedValveOpen` | `%QX0.4` | BOOL | XV-101 solenoid, open | 0.2 A | De-energised: valve springs closed |
| `xDO_FeedValveClose` | `%QX0.5` | BOOL | XV-101 solenoid, close | 0.2 A | Energised whenever `xFeedValve` is FALSE — the valve is driven closed, not left floating |
| `xDO_FlushValveOpen` | `%QX0.6` | BOOL | XV-103 flush solenoid | 0.2 A | De-energised: flush line closed |
| `xDO_ConcValveOpen` | `%QX0.7` | BOOL | XV-102 concentrate solenoid | 0.2 A | De-energised: concentrate line closed |
| `xDO_PermeateToTank` | `%QX1.0` | BOOL | XV-104 product solenoid | 0.2 A | De-energised: product isolated |
| `xDO_PermeateToDrain` | `%QX1.1` | BOOL | XV-105 drain solenoid | 0.2 A | De-energised: drain closed; both permeate valves shut |
| `xDO_DosingPumpRun` | `%QX1.2` | BOOL | P-103 antiscalant dosing pump | 0.15 A | De-energised: dosing stops, no chemical overfeed |
| `xDO_CIPPumpRun` | `%QX1.3` | BOOL | P-104 CIP circulation pump | 0.4 A | De-energised: CIP pump stops |
| `xDO_AlarmHorn` | `%QX1.4` | BOOL | H-101 horn, 24 V DC | 0.1 A | De-energised: silent |
| `xDO_AlarmBeacon` | `%QX1.5` | BOOL | H-102 beacon, 24 V DC | 0.1 A | De-energised: dark |
| `xDO_ESDTripRelay` | `%QX1.6` | BOOL | K-103 ESD relay, drops the MCC control bus | 0.12 A | **Fail-safe inverted:** energised during normal operation, de-energised on trip. A wire break or a PLC power loss also drops the MCC |

> The ESD relay is the one exception to the "TRUE = energised = safe" rule. It is wired
> through a normally-closed contact of K-103, so the plant is safe when the coil has no
> power — which is also the state during a PLC power failure.

---

## 4. Analog inputs — 4…20 mA, 2-wire transmitters

Raw value is the S7 integer 0…27648 for 0…20 mA, so 4 mA reads **5529** and 20 mA reads
**27648**. `FB_AnalogScaling_4_20mA` converts raw → mA → engineering units and raises the
NAMUR NE43 diagnostics.

| Tag | Address | Range (EU) | Transmitter | Process | Fail-low action |
|-----|---------|------------|-------------|---------|-----------------|
| `iAI_SuctionPressure` | `%IW0` | 0…4 bar | PT-101 | Suction header | Wire break blocks the start permit and the HP pump start |
| `iAI_FeedPressure` | `%IW2` | 0…80 bar | PT-102 | RO feed, before the vessels | Wire break raises `ALM_WIRE_BREAK` and blocks the start |
| `iAI_PermeatePressure` | `%IW4` | 0…20 bar | PT-103 | Permeate header | Display only |
| `iAI_FeedFlow` | `%IW6` | 0…40 m³/h | FT-102 | Feed to the membranes | Wire break disables the dry-run trip (the flow switch stays in service) |
| `iAI_PermeateFlow` | `%IW8` | 0…30 m³/h | FT-106 | Product flow | Display and recovery calculation |
| `iAI_FeedConductivity` | `%IW10` | 0…50 000 µS/cm | CT-102 | Raw seawater | Display |
| `iAI_PermeateCond` | `%IW12` | 0…2 000 µS/cm | CT-103 | Product quality | Wire break raises `ALM_WIRE_BREAK` and holds permeate on drain |
| `iAI_TankLevel` | `%IW14` | 0…100 % | LT-105 | Suction tank | Wire break blocks the start permit |
| `iAI_MembraneDP` | `%IW16` | 0…5 bar | PDT-104 | Across the pressure vessels | Wire break raises `ALM_WIRE_BREAK` |
| `iAI_FeedMotorCurrent` | `%IW18` | 0…60 A | CT-101 / transducer | Feed motor | Over-current trip in the pump FB |
| `iAI_HPMotorCurrent` | `%IW20` | 0…160 A | CT-102 / transducer | HP motor | Over-current trip in the pump FB |

### Scaling law

```
mA       = raw / 27648 * 20
EU       = EU_low + (mA - 4) / 16 * (EU_high - EU_low)
raw(4 mA) = 5529        raw(20 mA) = 27648
```

Worked example, PT-102 at 65 bar on a 0…80 bar span:

```
mA = 4 + 65 / 80 * 16 = 17.00 mA
raw = 17.00 / 20 * 27648 = 23 500
```

### Loop diagnostics (NAMUR NE43)

| Condition | Threshold | `stChannel` flag | Action |
|-----------|-----------|------------------|--------|
| Wire break / transmitter dead | < 3.6 mA | `xWireBreak`, `xValid` = FALSE | Alarm; `rPercent` forced to −12.5 %, so `rValue` sits 12.5 % of span below the range low |
| Under-range / live zero | 3.6…3.8 mA | `xUnderRange`, `xValid` = TRUE | Warning only |
| Normal | 3.8…20.5 mA | `xValid` = TRUE | — |
| Over-range | > 20.5 mA | `xOverRange`, `xValid` = TRUE | Warning; `rPercent` clamped to 100 %, so the value stops at the span top |

---

## 5. Analog outputs — 4…20 mA

| Tag | Address | Load | Range | Consumer | Fail-safe state |
|-----|---------|------|-------|----------|-----------------|
| `iAO_FeedVFDSpeed` | `%QW0` | 500 Ω max | 0…50 Hz ⇒ 0…27648 | VFD-101 speed reference | 0 raw on stop |
| `iAO_HPVFDSpeed` | `%QW2` | 500 Ω max | 0…50 Hz ⇒ 0…27648 | VFD-102 speed reference | 0 raw on stop |
| `iAO_DosingStroke` | `%QW4` | 500 Ω max | tracks feed speed, 0…50 Hz ⇒ 0…27648 | P-103 stroke actuator | 0 raw on stop |

The VFDs are configured so that **loss of the 4…20 mA reference stops the drive** (reference
loss detection, `LOSS` = stop). A broken AO wire therefore stops the pump instead of running
it at an undefined speed. The 0 raw value corresponds to 0 Hz, which the drive treats as
"stop" rather than "run at minimum".

---

## 6. ESD interlock matrix

Every row is a trip: it latches `PLANT_ESD`, drops `xDO_ESDTripRelay` and requires a reset
with the cause gone.

| Cause | Source tag | Alarm code | Class | Plant response |
|-------|------------|------------|-------|----------------|
| Emergency stop pressed | `xDI_ESD` | `ALM_ESD` | TRIP | Both VFDs stop, contactors drop, MCC control bus removed |
| Suction tank low-low | `xDI_SuctionLevelLow` | `ALM_LOW_LEVEL` | TRIP | Pumps locked out, no restart until the float resets |
| Dry run | `xDryRun` (running + flow < 2 m³/h) | `ALM_DRYRUN` | TRIP | Feed pump stops after 10 s of no flow |
| Membrane ΔP high | `xHighDP` (> 1.5 bar or PDS-104) | `ALM_HIGH_DP` | TRIP | Plant stops, CIP recommended |
| Feed over-pressure | `xOverPressure` (> 72 bar, PS-108, spike FB) | `ALM_OVERPRESSURE` | TRIP | HP pump stops, feed valve closes |
| VFD fault | `xVFDFault` / `xPumpFault` | `ALM_VFD_FAULT` | TRIP | Affected pump stops, sequencing stops |
| Permeate conductivity high | `xHighCond` (> 1 000 µS/cm) | `ALM_HIGH_COND` | WARN | Permeate held on drain, production continues |
| 4–20 mA wire break | `xWireBreak` | `ALM_WIRE_BREAK` | WARN | Start permit withdrawn, running plant continues on the flow switch |
| CIP timeout | `xCIPTimeout` (1 800 s) | `ALM_CIP_TIMEOUT` | WARN | CIP abandoned, plant goes to shutdown |
| Pump start timeout | `ALM_START_TIMEOUT` from the pump FB (20 s feed / 25 s HP) | `ALM_START_TIMEOUT` | TRIP | Sequencing stops, pump locked out until reset |

The safety function itself (emergency stop) is **hard-wired through safety relay K-201 to
the MCC**. The PLC reads the same contacts for annunciation and sequencing only; it is not
part of the safety loop, which keeps the SIL/PL claim independent of the standard CPU.

---

## 7. Terminal strip and wiring convention

| Terminal block | Contents | Wire | Ferrules |
|----------------|----------|------|----------|
| X1:1…X1:20 | 24 V DC digital inputs, +24 V common | 0.75 mm², LIYCY 2×0.75 | Tag printed on both ends |
| X2:1…X2:16 | Relay digital outputs, 24 V DC | 0.75 mm², LIYCY 2×0.75 | — |
| X3:1…X3:24 | Analog loops, shielded twisted pair | 0.5 mm², shielded, screen to PE at the panel end only | Loop number + `+` / `−` |
| X4:1…X4:8 | 4…20 mA outputs to the VFDs | 0.5 mm² shielded | — |
| X5:1…X5:8 | 230 V AC control and MCC interface | 1.5 mm², H07V-K | — |

Rules applied throughout:

1. NC contacts on all stop and trip devices, so a broken wire trips.
2. Analog screens bonded at the panel end only, to avoid earth loops in a salt-air environment.
3. 24 V DC and 230 V AC in separate ducts with 100 mm minimum separation.
4. Every field device carries the tag from this table on a stainless engraved label.
5. Analog loops are numbered after the instrument (`PT-102` → loop `102`), matching the
   terminal and the cable schedule.

---

## 8. Address map cross-check

The build writes every located tag into `build/LOCATED_VARIABLES.h`. After a build,
`make verify` (or `./scripts/compile_st.sh`) confirms the map:

```
grep -c 'AT %' src/GVL_IO.st        # 49 located tags
wc -l < build/LOCATED_VARIABLES.h   # 49
```

49 located tags = 20 DI + 15 DO + 11 AI + 3 AO. `stPlant` is a non-located snapshot
structure published to the SCADA gateway and has no address of its own.
