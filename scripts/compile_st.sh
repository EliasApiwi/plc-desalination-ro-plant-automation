#!/usr/bin/env bash
# Compile the IEC 61131-3 sources with matiec (the Beremiz/OpenPLC compiler).
#
#   ./scripts/compile_st.sh            # build into build/
#
# matiec is not packaged on every distribution. Build it once with:
#   git clone https://github.com/beremiz/matiec.git /tmp/matiec
#   cd /tmp/matiec && autoreconf -i && ./configure && make -j4
# then either put iec2c on PATH or point IEC2C at it.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
IEC2C="${IEC2C:-iec2c}"
IEC2C_LIB="${IEC2C_LIB:-$(dirname "$(command -v "$IEC2C")")/lib}"

if ! command -v "$IEC2C" >/dev/null 2>&1; then
    echo "iec2c not found - see the header of this script" >&2
    exit 127
fi

out="$root/build"
mkdir -p "$out"

# The resource block owns the located (%I/%Q) globals; POUs reach them
# through VAR_EXTERNAL, which is how matiec scopes them.
gvl="$root/src/GVL_IO.st"
start=$(grep -n "VAR_GLOBAL" "$gvl" | head -1 | cut -d: -f1)
end=$(awk -v s="$start" 'NR>=s && /END_VAR/ {print NR; exit}' "$gvl")
globals=$(sed -n "${start},${end}p" "$gvl")

project="$out/project.st"
{
    cat "$root/src/DUT_PlantTypes.st"
    echo
    cat "$root/src/FB_AnalogScaling_4_20mA.st"
    echo
    cat "$root/src/FB_PID_PressureRegulator.st"
    echo
    cat "$root/src/FB_VFD_PumpControl.st"
    echo
    cat "$root/src/FB_AlarmManager.st"
    echo
    cat "$root/src/FB_SpikeSuppression.st"
    echo
    cat "$root/src/MAIN_PRG.st"
    echo
    echo "CONFIGURATION Cfg_Desalination"
    echo "  RESOURCE Res_RO_Station ON PLC"
    printf '%s\n' "$globals"
    echo "    TASK MainTask(INTERVAL := T#100ms, PRIORITY := 0);"
    echo "    PROGRAM Plant WITH MainTask : MAIN_PRG;"
    echo "  END_RESOURCE"
    echo "END_CONFIGURATION"
} > "$project"

"$IEC2C" -O p -T "$out" -I "$IEC2C_LIB" "$project"
echo "compiled: $project"
ls "$out"/*.c >/dev/null && echo "C sources generated in $out"
