#!/usr/bin/env bash
# Tests de install-debian-usb.sh.
# Cas simulés ARM64/tarkin via variables CHECK_* et tarball factice.
# AUCUN cas ne doit atteindre l'écriture réelle : les refus testés
# (mauvais périphérique, flags, confirmation, prérequis) interviennent
# obligatoirement avant tout dd/cgpt/mkfs sur une cible.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
INSTALLER="$REPO_ROOT/install-debian-usb.sh"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

failures=0

# run_case <nom> <code_attendu> <motif> [stdin] [args...]
run_case() {
    local name="$1" expected_code="$2" expected_text="$3" stdin_data="${4:-}"
    shift 4 || true
    local output code
    if [ -n "$stdin_data" ]; then
        output="$(printf '%s\n%s\n' "$stdin_data" "$stdin_data" | "$INSTALLER" "$@" 2>&1)"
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

# --- Faux rootfs Debian ----------------------------------------------------
ROOTFS="$TMP_DIR/rootfs"
mkdir -p "$ROOTFS/etc" "$ROOTFS/usr/lib/systemd" "$ROOTFS/home/debian"
printf 'PRETTY_NAME="Debian GNU/Linux 13 (trixie)"\nID=debian\n' > "$ROOTFS/etc/os-release"
printf 'debian:x:1000:1000:Debian:/home/debian:/bin/bash\n' > "$ROOTFS/etc/passwd"
: > "$ROOTFS/usr/lib/systemd/systemd"
tar -C "$ROOTFS" -czf "$TMP_DIR/debian-rootfs.tar.gz" . 2>/dev/null || {
    printf 'Création du tarball de test impossible.\n' >&2
    exit 1
}

# --- Mocks machine tarkin ----------------------------------------------------
printf 'Google Tarkin\000' > "$TMP_DIR/dt_model"
printf '/dev/mmcblk0\n' > "$TMP_DIR/rootdev"
printf 'devsw_boot=1\ndev_boot_usb=1\ndev_boot_external=0\ndev_boot_signed_only=0\n' > "$TMP_DIR/crossystem_ready"
printf 'devsw_boot=1\ndev_boot_usb=0\ndev_boot_external=0\ndev_boot_signed_only=1\n' > "$TMP_DIR/crossystem_notready"
printf 'sda usb 1 29753827392 CleUSB\nmmcblk0 mmc 0 62549877504 eMMCinterne\n' > "$TMP_DIR/usb_list"

export CHECK_UNAME_M="aarch64"
export CHECK_DT_MODEL_FILE="$TMP_DIR/dt_model"
export CHECK_BOARD_VALUE="tarkin"
export CHECK_EUID_VALUE="0"
export CHECK_ROOTDEV_FILE="$TMP_DIR/rootdev"
export CHECK_USB_LIST_FILE="$TMP_DIR/usb_list"
export CHECK_CROSSYSTEM_FILE="$TMP_DIR/crossystem_ready"

# Dry-run complet simulé : plan affiché, rien écrit.
run_case "ARM dry-run valide" 0 "DRY-RUN" "" --dry-run \
    --rootfs-tarball "$TMP_DIR/debian-rootfs.tar.gz" --write-usb /dev/sda

# Cible = disque interne : refus net avant écriture.
run_case "Cible interne refusée" 6 "interne" "" --write-usb /dev/mmcblk0 \
    --rootfs-tarball "$TMP_DIR/debian-rootfs.tar.gz"

# Rootfs manquant : refus avant écriture.
run_case "Rootfs manquant" 5 "rootfs" "" --write-usb /dev/sda

# Flags USB non réglés (sans --set-boot-flags) : refus avant confirmation.
export CHECK_CROSSYSTEM_FILE="$TMP_DIR/crossystem_notready"
run_case "Flags non prêts" 3 "dev_boot_usb=1" "" --write-usb /dev/sda \
    --rootfs-tarball "$TMP_DIR/debian-rootfs.tar.gz"
export CHECK_CROSSYSTEM_FILE="$TMP_DIR/crossystem_ready"

# Confirmation fausse : annulation avant outils/écriture.
run_case "Confirmation fausse" 4 "Annulé" "NON" --write-usb /dev/sda \
    --rootfs-tarball "$TMP_DIR/debian-rootfs.tar.gz"

# Aide.
run_case "Aide" 0 "Usage" "" --help

unset CHECK_UNAME_M CHECK_DT_MODEL_FILE CHECK_BOARD_VALUE CHECK_EUID_VALUE \
      CHECK_ROOTDEV_FILE CHECK_USB_LIST_FILE CHECK_CROSSYSTEM_FILE

# Machine non cible (cas réel hors CM1406) : code 2, plan seulement.
run_case "Hors CM1406" 2 "Plan (dry-run" "" --dry-run

if [ "$failures" -gt 0 ]; then
    printf '\n%d test(s) en échec.\n' "$failures" >&2
    exit 1
fi
printf '\nTous les tests install-debian-usb.sh passent (aucune écriture simulée réelle).\n'
