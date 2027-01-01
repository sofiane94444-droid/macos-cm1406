#!/usr/bin/env bash
# Tests de install.sh (racine du dépôt).
# Utilise des fichiers temporaires factices via les variables CHECK_*.
# Aucun apt réel n'est exécuté : le mode outils est testé en DRY-RUN.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
INSTALLER="$REPO_ROOT/install.sh"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

failures=0

# run_case <nom> <code_attendu> <motif_attendu> [entrée_stdin] [args...]
run_case() {
    local name="$1" expected_code="$2" expected_text="$3" stdin_data="${4:-}"
    shift 4 || true
    local output code
    if [ -n "$stdin_data" ]; then
        output="$(printf '%s\n' "$stdin_data" | "$INSTALLER" "$@" 2>&1)"
        code=$?
    else
        output="$("$INSTALLER" "$@" </dev/null 2>&1)"
        code=$?
    fi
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

empty="$TMP_DIR/empty"; : > "$empty"
missing="$TMP_DIR/absent"
printf 'Google Tarkin\000' > "$TMP_DIR/dt_model"
printf 'model name\t: ARMv8 Processor rev 3 (v8l)\nHardware\t: MT8189\n' > "$TMP_DIR/cpuinfo_arm"
printf 'CHROMEOS_RELEASE_BOARD=tarkin\n' > "$TMP_DIR/lsb_arm"
printf 'NAME TRAN RM SIZE MODEL\nsdb usb 1 29.5G TestUSB\n' > "$TMP_DIR/usb_list"
printf 'ID=debian\nPRETTY_NAME="Debian GNU/Linux 12"\n' > "$TMP_DIR/os_debian"

export CHECK_CPUINFO="$TMP_DIR/cpuinfo_arm"
export CHECK_DT_MODEL="$TMP_DIR/dt_model"
export CHECK_LSB_RELEASE="$TMP_DIR/lsb_arm"
export CHECK_DMI_PRODUCT="$missing"
export CHECK_DMI_VENDOR="$missing"
export CHECK_OS_RELEASE="$TMP_DIR/os_debian"
export CHECK_USB_LIST_FILE="$TMP_DIR/usb_list"

# ARM64 CM1406, mode diagnostic : blocage net, détection USB affichée.
export CHECK_UNAME_M="aarch64"
run_case "ARM64 diagnostic sans flash" 2 "AUCUN flash" "" --check
run_case "ARM64 détection USB" 2 "sdb" "" --check

# Flash macOS demandé explicitement : refus net, code 2, rien n'est écrit.
run_case "Flash macOS refusé" 2 "REFUS" "" --flash-macos

# Méthode distante sur ARM : autorisée, ne modifie rien, code 0.
run_case "ARM64 accès Mac distant" 0 "vrai Mac" "" --remote-mac

# ARM64 + outils Linux en DRY-RUN : apt simulé seulement, sur confirmation.
export CHECK_APT_DRY_RUN=1
run_case "ARM64 outils Linux dry-run" 0 "[DRY-RUN]" "INSTALLER" --install-tools

# Confirmation refusée : rien ne doit être installé.
run_case "Confirmation refusée" 4 "Annulé" "non" --install-tools
unset CHECK_APT_DRY_RUN

# Aide et option invalide.
run_case "Aide" 0 "Usage" "" --help
run_case "Option invalide" 5 "Option invalide" "" --option-inexistante

unset CHECK_UNAME_M CHECK_CPUINFO CHECK_DT_MODEL CHECK_LSB_RELEASE \
      CHECK_DMI_PRODUCT CHECK_DMI_VENDOR CHECK_OS_RELEASE CHECK_USB_LIST_FILE

if [ "$failures" -gt 0 ]; then
    printf '\n%d test(s) en échec.\n' "$failures" >&2
    exit 1
fi
printf '\nTous les tests install.sh passent.\n'
