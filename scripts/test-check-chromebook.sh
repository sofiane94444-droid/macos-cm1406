#!/usr/bin/env bash
# Tests des règles de décision de check-chromebook.sh.
# Utilise des fichiers temporaires factices via les variables CHECK_*.
# Aucune modification du système réel.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CHECKER="$SCRIPT_DIR/check-chromebook.sh"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

failures=0

# run_case <nom> <code_attendu> <motif_attendu_dans_sortie>
run_case() {
    local name="$1" expected_code="$2" expected_text="$3"
    local output code
    output="$("$CHECKER" 2>&1)"
    code=$?
    if [ "$code" -ne "$expected_code" ]; then
        printf 'ÉCHEC [%s] : code %s, attendu %s\n' "$name" "$code" "$expected_code" >&2
        printf '%s\n' "$output" >&2
        failures=$((failures + 1))
        return
    fi
    case "$output" in
        *"$expected_text"*) printf 'OK    [%s] (code %s)\n' "$name" "$code" ;;
        *)
            printf 'ÉCHEC [%s] : sortie sans "%s"\n' "$name" "$expected_text" >&2
            printf '%s\n' "$output" >&2
            failures=$((failures + 1))
            ;;
    esac
}

empty="$TMP_DIR/empty"
: > "$empty"
missing="$TMP_DIR/absent"

# --- Cas ARM64 (ex. CM1406 / MT8189) : verdict n°2 ------------------------
printf 'Google Tarkin\000' > "$TMP_DIR/dt_model"
printf 'model name\t: ARMv8 Processor rev 3 (v8l)\nHardware\t: MT8189\n' > "$TMP_DIR/cpuinfo_arm"
printf 'CHROMEOS_RELEASE_BOARD=tarkin\n' > "$TMP_DIR/lsb_arm"

export CHECK_UNAME_M="aarch64"
export CHECK_CPUINFO="$TMP_DIR/cpuinfo_arm"
export CHECK_DT_MODEL="$TMP_DIR/dt_model"
export CHECK_LSB_RELEASE="$TMP_DIR/lsb_arm"
export CHECK_DMI_PRODUCT="$missing"
export CHECK_DMI_VENDOR="$missing"
run_case "ARM64 CM1406" 2 "macOS natif impossible"

# --- Cas x86_64 Intel : code 0, avec réserve ------------------------------
printf 'model name\t: Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz\n' > "$TMP_DIR/cpuinfo_intel"
printf 'CHROMEOS_RELEASE_BOARD=drallion\n' > "$TMP_DIR/lsb_intel"

export CHECK_UNAME_M="x86_64"
export CHECK_CPUINFO="$TMP_DIR/cpuinfo_intel"
export CHECK_LSB_RELEASE="$TMP_DIR/lsb_intel"
run_case "x86_64 Intel" 0 "NON garantie"

# --- Cas inconnu : code 3 ---------------------------------------------------
export CHECK_UNAME_M="inconnu"
export CHECK_CPUINFO="$empty"
export CHECK_DT_MODEL="$missing"
export CHECK_LSB_RELEASE="$empty"
run_case "indéterminé" 3 "indéterminée"

unset CHECK_UNAME_M CHECK_CPUINFO CHECK_DT_MODEL CHECK_LSB_RELEASE \
      CHECK_DMI_PRODUCT CHECK_DMI_VENDOR

if [ "$failures" -gt 0 ]; then
    printf '\n%d test(s) en échec.\n' "$failures" >&2
    exit 1
fi
printf '\nTous les tests passent.\n'
