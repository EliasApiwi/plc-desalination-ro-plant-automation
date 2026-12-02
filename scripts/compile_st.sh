#!/usr/bin/env bash
# Compile the IEC 61131-3 sources with matiec (the Beremiz/OpenPLC compiler).
#
#   ./scripts/compile_st.sh            # build into build/
#
# The script looks for iec2c in $IEC2C, on PATH, then in the usual local
# build locations. If it is missing it builds matiec once into .tools/, which
# needs git, autoconf, automake and a C++ compiler (about a minute). Set
# IEC2C_NO_BOOTSTRAP=1 to refuse that and fail instead.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tool_cache="$root/.tools/matiec"

find_iec2c() {
    local candidate
    for candidate in "${IEC2C:-}" iec2c \
                     "$tool_cache/iec2c" /tmp/matiec/iec2c /tmp/matiec2/iec2c; do
        if [ -n "$candidate" ] && command -v "$candidate" >/dev/null 2>&1; then
            command -v "$candidate"
            return 0
        fi
    done
    return 1
}

bootstrap_matiec() {
    [ "${IEC2C_NO_BOOTSTRAP:-0}" = "1" ] && return 1
    echo "iec2c not found; building matiec into $tool_cache" >&2
    mkdir -p "$(dirname "$tool_cache")"
    if [ ! -d "$tool_cache/.git" ]; then
        git clone --depth 1 https://github.com/beremiz/matiec.git "$tool_cache" >&2 || return 1
    fi
    ( cd "$tool_cache" \
      && autoreconf -i >/dev/null 2>&1 \
      && ./configure >/dev/null 2>&1 \
      && make -j"$(nproc 2>/dev/null || echo 2)" >/dev/null 2>&1 ) || return 1
    [ -x "$tool_cache/iec2c" ]
}

if ! IEC2C_BIN="$(find_iec2c)"; then
    if ! bootstrap_matiec; then
        echo "iec2c not found and could not be built - see the header of this script" >&2
        exit 127
    fi
    IEC2C_BIN="$tool_cache/iec2c"
fi
IEC2C="$IEC2C_BIN"
IEC2C_LIB="${IEC2C_LIB:-$(dirname "$IEC2C")/lib}"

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
