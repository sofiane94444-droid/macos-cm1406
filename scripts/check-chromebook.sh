#!/usr/bin/env bash
# check-chromebook.sh — diagnostic LECTURE SEULE de compatibilité macOS.
#
# Il inspecte l'architecture CPU, le modèle d'arbre de périphériques
# (device tree), le nom de carte ChromeOS et /proc/cpuinfo, puis affiche
# un verdict. Il ne télécharge rien, n'écrit rien, ne flashe rien et ne
# modifie pas le système.
#
# Codes de sortie :
#   0 = x86_64 détecté (une piste Hackintosh Intel reste à vérifier
#       carte par carte ; ce n'est PAS une garantie de compatibilité)
#   2 = ARM détecté -> macOS natif impossible sur cette machine
#   3 = indéterminé -> ne rien tenter à partir de cette seule sortie
#
# Surcharge pour les tests (ne devrait pas être utilisée en diagnostic réel) :
#   CHECK_UNAME_M, CHECK_CPUINFO, CHECK_DT_MODEL, CHECK_LSB_RELEASE,
#   CHECK_DMI_PRODUCT, CHECK_DMI_VENDOR

set -u

UNAME_M="${CHECK_UNAME_M:-$(uname -m 2>/dev/null || echo inconnu)}"
CPUINFO_FILE="${CHECK_CPUINFO:-/proc/cpuinfo}"
DT_MODEL_FILE="${CHECK_DT_MODEL:-/sys/firmware/devicetree/base/model}"
LSB_RELEASE_FILE="${CHECK_LSB_RELEASE:-/etc/lsb-release}"
DMI_PRODUCT_FILE="${CHECK_DMI_PRODUCT:-/sys/devices/virtual/dmi/id/product_name}"
DMI_VENDOR_FILE="${CHECK_DMI_VENDOR:-/sys/devices/virtual/dmi/id/sys_vendor}"

read_clean() {
    # Lit un fichier mono-ligne, retire les NUL des fichiers device-tree
    # et les espaces superflus. Affiche "inconnu" si absent/illisible.
    local file="$1"
    local value=""
    if [ -r "$file" ]; then
        value="$(tr -d '\000' < "$file" 2>/dev/null | head -n 1 | tr -s ' \t' ' ' | sed 's/^ //; s/ $//')"
    fi
    if [ -z "$value" ]; then
        printf 'inconnu'
    else
        printf '%s' "$value"
    fi
}

cpuinfo_field() {
    # $1 = nom exact du champ dans /proc/cpuinfo (avant ':')
    local field="$1"
    local value=""
    if [ -r "$CPUINFO_FILE" ]; then
        value="$(grep -m 1 "^${field}[[:space:]]*:" "$CPUINFO_FILE" 2>/dev/null | cut -d: -f2- | tr -s ' \t' ' ' | sed 's/^ //; s/ $//')"
    fi
    if [ -z "$value" ]; then
        printf 'inconnu'
    else
        printf '%s' "$value"
    fi
}

chromeos_board() {
    # CHROMEOS_RELEASE_BOARD dans /etc/lsb-release (ChromeOS), sinon
    # la commande crossystem si elle existe.
    local board=""
    if [ -r "$LSB_RELEASE_FILE" ]; then
        board="$(grep -m 1 '^CHROMEOS_RELEASE_BOARD=' "$LSB_RELEASE_FILE" 2>/dev/null | cut -d= -f2-)"
    fi
    if [ -z "$board" ] && command -v crossystem >/dev/null 2>&1; then
        board="$(crossystem board 2>/dev/null || true)"
    fi
    if [ -z "$board" ]; then
        printf 'inconnu'
    else
        printf '%s' "$board"
    fi
}

dt_model="$(read_clean "$DT_MODEL_FILE")"
dmi_product="$(read_clean "$DMI_PRODUCT_FILE")"
dmi_vendor="$(read_clean "$DMI_VENDOR_FILE")"
board="$(chromeos_board)"
cpu_model_name="$(cpuinfo_field 'model name')"
cpu_hardware="$(cpuinfo_field 'Hardware')"
cpu_model="$(cpuinfo_field 'model')"

printf '=== Diagnostic Chromebook (lecture seule) ===\n'
printf 'Architecture (uname -m)      : %s\n' "$UNAME_M"
printf 'Modèle device-tree           : %s\n' "$dt_model"
printf 'Produit DMI                  : %s\n' "$dmi_product"
printf 'Fournisseur DMI              : %s\n' "$dmi_vendor"
printf 'Nom de carte ChromeOS (board): %s\n' "$board"
printf 'CPU (model name)             : %s\n' "$cpu_model_name"
printf 'CPU (Hardware)               : %s\n' "$cpu_hardware"
printf 'CPU (model)                  : %s\n' "$cpu_model"
printf '\n'

# --- Verdict -------------------------------------------------------------
case "$UNAME_M" in
    aarch64 | arm64 | armv* | arm*)
        cat <<'EOF'
VERDICT : ❌ macOS natif impossible sur cette machine.
  - Architecture ARM détectée. Le CM1406 (MediaTek Kompanio 540/MT8189)
    et les Chromebook ARM64 génériques n'ont ni firmware UEFI x86
    (MrChromebox = Intel/AMD x86_64 uniquement), ni chargeur Apple,
    ni pilotes macOS pour leur SoC/GPU.
  - Ne flashez pas d'image macOS (balenaEtcher ou autre) : la
    combinaison "Esc + F3" ouvre la recovery ChromeOS, pas un menu
    de boot UEFI.
  - Alternatives : Mac réel à distance, ou Linux via Crostini.
    Voir docs/alternatives.md.
EOF
        exit 2
        ;;
    x86_64 | amd64)
        # Une piste Intel Hackintosh exige en plus un processeur Intel
        # pris en charge et un nom de carte présent sur la liste
        # MrChromebox ; ce script ne peut pas le garantir seul.
        if printf '%s' "$cpu_model_name" | grep -qi 'Intel'; then
            cat <<'EOF'
VERDICT : ⚠️  x86_64 Intel détecté — éligibilité macOS NON garantie.
  - Une piste Hackintosh n'existe que pour certains Chromebook Intel
    dont le nom de carte (board) figure sur la liste MrChromebox avec
    firmware UEFI Full ROM, et seulement pour du macOS Intel/OpenCore.
  - Vérifiez le nom de carte ci-dessus dans la documentation
    MrChromebox avant tout projet, sauvegardez le firmware d'origine,
    et sachez que le flash complet comporte un risque de brick.
  - Ce diagnostic ne télécharge ni ne prépare aucun média.
EOF
        else
            cat <<'EOF'
VERDICT : ⚠️  x86_64 détecté, mais processeur Intel non confirmé.
  - L'éligibilité Hackintosh exige un Chromebook Intel précis (board)
    pris en charge par MrChromebox ; un simple x86_64 ne suffit pas.
  - Ne rien tenter sans vérification du board et sauvegarde complète.
EOF
        fi
        exit 0
        ;;
    *)
        cat <<'EOF'
VERDICT : ❓ Architecture indéterminée.
  - Relancez ce script dans l'environnement le plus "nu" possible
    (shell ChromeOS en mode développeur, ou terminal Crostini), ou
    relevez le nom de carte (board/HWID) à l'écran de Recovery Mode.
  - En cas de doute : ne flashez rien.
EOF
        exit 3
        ;;
esac
