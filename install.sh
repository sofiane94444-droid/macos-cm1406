#!/usr/bin/env bash
# install.sh — point d'entrée Debian/Crostini pour le projet macos-cm1406.
#
# CE SCRIPT NE FLASH PAS macOS. C'est volontaire et indispensable :
# il est techniquement impossible d'« adapter » macOS au CM1406
# (MediaTek Kompanio 540 / MT8189, ARM64, Mali-G57) avec un script,
# un ZIP ou apt. macOS exige le matériel Apple (chaîne de démarrage
# signée, device tree Apple, pilotes CPU/GPU/réseau/audio Apple).
# Un script qui prétendrait le contraire effacerait des données,
# risquerait de bloquer la machine, ou installerait une image
# macOS non officielle sans aucun pilote pour ce matériel.
#
# Ce que fait réellement ce script :
#   1. détecte l'architecture, le modèle et le nom de carte ;
#   2. liste les périphériques USB amovibles visibles (lecture seule) ;
#   3. affiche un verdict clair et les alternatives possibles ;
#   4. en option (--install-tools), installe quelques outils Linux
#      de base dans Debian/Crostini via apt — rien à voir avec macOS.
#   5. --flash-macos est explicitement REFUSÉ (voir ci-dessous) ;
#      --remote-mac décrit la seule méthode fonctionnelle pour
#      utiliser macOS : le lancer sur un vrai Mac, à distance.
#
# Il ne télécharge donc aucun macOS, ne formate rien, n'écrit sur
# aucune clé USB et ne redémarre pas la machine.
#
# Bon usage depuis Debian/Crostini (après extraction du ZIP) :
#   unzip macos-cm1406.zip
#   cd macos-cm1406
#   chmod +x install.sh
#   ./install.sh                  # diagnostic, sans sudo
#   ./install.sh --install-tools  # optionnel : outils Linux via apt
#
# Attention : « sudo apt install.sh » ne lance PAS ce script.
# apt installe des paquets .deb depuis les dépôts ; un script .sh
# se lance avec ./install.sh.
#
# Codes de sortie :
#   0 = diagnostic x86_64 terminé, ou outils Linux installés/dry-run OK
#   2 = ARM détecté ou --flash-macos : macOS natif impossible (aucun flash)
#   3 = architecture indéterminée : ne rien tenter
#   4 = confirmation requise non donnée (--install-tools annulé)
#   5 = option invalide ou prérequis manquant (Debian/sudo/apt)
#
# Surcharge pour les tests (ne pas utiliser en diagnostic réel) :
#   CHECK_UNAME_M, CHECK_CPUINFO, CHECK_DT_MODEL, CHECK_LSB_RELEASE,
#   CHECK_DMI_PRODUCT, CHECK_DMI_VENDOR, CHECK_OS_RELEASE,
#   CHECK_USB_LIST_FILE, CHECK_APT_DRY_RUN

set -u

MODE="check"

UNAME_M="${CHECK_UNAME_M:-$(uname -m 2>/dev/null || echo inconnu)}"
CPUINFO_FILE="${CHECK_CPUINFO:-/proc/cpuinfo}"
DT_MODEL_FILE="${CHECK_DT_MODEL:-/sys/firmware/devicetree/base/model}"
LSB_RELEASE_FILE="${CHECK_LSB_RELEASE:-/etc/lsb-release}"
DMI_PRODUCT_FILE="${CHECK_DMI_PRODUCT:-/sys/devices/virtual/dmi/id/product_name}"
DMI_VENDOR_FILE="${CHECK_DMI_VENDOR:-/sys/devices/virtual/dmi/id/sys_vendor}"
OS_RELEASE_FILE="${CHECK_OS_RELEASE:-/etc/os-release}"
USB_LIST_FILE="${CHECK_USB_LIST_FILE:-}"

read_clean() {
    local file="$1" value=""
    if [ -r "$file" ]; then
        value="$(tr -d '\000' < "$file" 2>/dev/null | head -n 1 | tr -s ' \t' ' ' | sed 's/^ //; s/ $//')"
    fi
    if [ -z "$value" ]; then printf 'inconnu'; else printf '%s' "$value"; fi
}

cpuinfo_field() {
    local field="$1" value=""
    if [ -r "$CPUINFO_FILE" ]; then
        value="$(grep -m 1 "^${field}[[:space:]]*:" "$CPUINFO_FILE" 2>/dev/null | cut -d: -f2- | tr -s ' \t' ' ' | sed 's/^ //; s/ $//')"
    fi
    if [ -z "$value" ]; then printf 'inconnu'; else printf '%s' "$value"; fi
}

chromeos_board() {
    local board=""
    if [ -r "$LSB_RELEASE_FILE" ]; then
        board="$(grep -m 1 '^CHROMEOS_RELEASE_BOARD=' "$LSB_RELEASE_FILE" 2>/dev/null | cut -d= -f2-)"
    fi
    if [ -z "$board" ] && command -v crossystem >/dev/null 2>&1; then
        board="$(crossystem board 2>/dev/null || true)"
    fi
    if [ -z "$board" ]; then printf 'inconnu'; else printf '%s' "$board"; fi
}

os_id() {
    local id=""
    if [ -r "$OS_RELEASE_FILE" ]; then
        id="$(grep -m 1 '^ID=' "$OS_RELEASE_FILE" 2>/dev/null | cut -d= -f2- | tr -d '"')"
    fi
    if [ -z "$id" ]; then printf 'inconnu'; else printf '%s' "$id"; fi
}

detect_usb() {
    # Lecture seule : simple inventaire, aucune écriture sur les clés.
    if [ -n "$USB_LIST_FILE" ] && [ -r "$USB_LIST_FILE" ]; then
        cat "$USB_LIST_FILE"
        return 0
    fi
    if command -v lsblk >/dev/null 2>&1; then
        local out=""
        out="$(lsblk -nr -o NAME,TRAN,RM,SIZE,MODEL,MOUNTPOINTS 2>/dev/null | awk '$2 == "usb" || $3 == 1')"
        if [ -n "$out" ]; then
            printf '%s\n' "$out"
        else
            printf 'Aucun périphérique USB amovible détecté.\n'
            printf 'Astuce Crostini : partagez la clé à Linux via ChromeOS (Fichiers > Ma clé > Partager avec Linux).\n'
        fi
        return 0
    fi
    printf 'lsblk absent : détection USB impossible dans cet environnement.\n'
    return 0
}

run_privileged() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif command -v sudo >/dev/null 2>&1; then
        sudo "$@"
    else
        printf 'ERREUR : sudo absent et script non lancé en root.\n' >&2
        return 5
    fi
}

print_usage() {
    cat <<'EOF'
Usage :
  ./install.sh                  Diagnostic CM1406/Debian (défaut, sans sudo)
  ./install.sh --check          Idem : détection + verdict, aucun flash
  ./install.sh --install-tools  Optionnel : installe des outils Linux
                                de base dans Debian/Crostini via apt
  ./install.sh --remote-mac     Utiliser macOS sur un vrai Mac, à distance
  ./install.sh --flash-macos    REFUSÉ : explique pourquoi aucun flash
                                ne peut démarrer macOS sur ce modèle
  ./install.sh --help           Affiche cette aide

Ce script ne flash pas macOS, ne formate aucune clé USB et ne
redémarre pas la machine : macOS natif est impossible sur un
Chromebook ARM64 (CM1406 Kompanio 540/MT8189, Mali-G57).

Rappel : « sudo apt install.sh » est incorrect. apt installe
des paquets .deb ; un script se lance par ./install.sh.
EOF
}

print_flash_refusal() {
    cat >&2 <<'EOF'
REFUS : le flash macOS n'est pas implémenté, volontairement.
  - Flasher la clé USB ne suffit pas : le firmware depthcharge du
    CM1406 attend un noyau Linux (re-signé en mode développeur) avec
    l'arbre de périphériques MT8189. Il ne sait pas démarrer un noyau
    XNU Apple ni son device tree Apple.
  - Il n'existe aucun pilote macOS/Metal pour le GPU Mali-G57, ni
    pour le Wi-Fi, l'audio ou le tactile de cette machine.
  - Résultat prévisible d'un flash : clé effacée, message d'erreur
    au démarrage, et risque grave si le mauvais périphérique est
    choisi (stockage interne eMMC au lieu de la clé USB).
  - Aucune autre méthode locale ne contourne cela : OpenCore exige
    un Chromebook Intel x86_64 ; Snapintosh exige un Snapdragon
    X2 Elite précis + un Mac hôte ; les VM macOS ARM de recherche
    exigent un serveur ARM validé, pas un CM1406 sous Crostini.
  - Seule méthode fonctionnelle pour utiliser macOS depuis cette
    machine : ./install.sh --remote-mac
Aucun périphérique n'a été modifié.
EOF
}

print_remote_mac() {
    cat <<'EOF'

=== Autre méthode pour lancer macOS : à distance, sur un vrai Mac ===
Principe : macOS tourne sur un Mac Apple Silicon ; le CM1406 ne sert
que d'écran, de clavier et de navigateur/terminal distant.
  1. Sur le Mac : Réglages > Général > Partage, activer le partage
     d'écran et/ou la connexion à distance (SSH), mot de passe fort.
  2. Placer le Mac et le CM1406 sur le même réseau privé, ou les
     relier par un VPN personnel (ex. Tailscale). N'exposez jamais
     VNC/SSH directement sur Internet.
  3. Depuis le CM1406 : Chrome Remote Desktop, Jump Desktop, un
     client VNC, ou SSH — macOS s'affiche alors sur son écran.
  4. La fluidité vient du GPU/SoC du Mac : c'est la seule façon
     d'obtenir un macOS accéléré, car le Mali-G57 n'a pas de Metal.
Aucun paramètre réseau n'a été modifié par ce script.
EOF
}

install_linux_tools() {
    local distro=""
    distro="$(os_id)"
    printf '\n=== Mode --install-tools (Linux uniquement, pas macOS) ===\n'
    if [ "$distro" != "debian" ]; then
        printf 'ERREUR : ce mode exige Debian (détecté : %s).\n' "$distro" >&2
        printf 'Sur ChromeOS, utilisez le terminal Linux intégré (Crostini).\n' >&2
        return 5
    fi

    local packages=(git curl htop openssh-client)
    printf 'Paquets Linux qui seraient installés : %s\n' "${packages[*]}"
    printf 'Cela ne concerne que Debian/Crostini.\n'
    printf 'Cela ne remplace ni ChromeOS, ni ne prépare macOS.\n'
    printf 'Tapez INSTALLER pour continuer : '
    local answer=""
    read -r answer || answer=""
    if [ "$answer" != "INSTALLER" ]; then
        printf '\nAnnulé : confirmation non donnée. Aucune installation effectuée.\n'
        return 4
    fi

    if [ "${CHECK_APT_DRY_RUN:-}" = "1" ]; then
        printf '[DRY-RUN] sudo apt-get update && sudo apt-get install -y --no-install-recommends %s\n' "${packages[*]}"
        printf '[DRY-RUN] Aucune commande apt réelle exécutée.\n'
        return 0
    fi

    run_privileged apt-get update || return 5
    run_privileged apt-get install -y --no-install-recommends "${packages[@]}" || return 5
    printf 'Outils Linux installés dans Debian. macOS, lui, reste impossible sur ce modèle.\n'
    return 0
}

# --- Analyse des arguments --------------------------------------------------
for arg in "$@"; do
    case "$arg" in
        --check) MODE="check" ;;
        --install-tools) MODE="tools" ;;
        --remote-mac) MODE="remote" ;;
        --flash-macos | --flash) print_flash_refusal; exit 2 ;;
        --help | -h) print_usage; exit 0 ;;
        *)
            printf 'Option invalide : %s\n\n' "$arg" >&2
            print_usage >&2
            exit 5
            ;;
    esac
done

# --- Détection --------------------------------------------------------------
dt_model="$(read_clean "$DT_MODEL_FILE")"
dmi_product="$(read_clean "$DMI_PRODUCT_FILE")"
dmi_vendor="$(read_clean "$DMI_VENDOR_FILE")"
board="$(chromeos_board)"
cpu_model_name="$(cpuinfo_field 'model name')"
cpu_hardware="$(cpuinfo_field 'Hardware')"

printf '=== install.sh — diagnostic CM1406 / Debian ===\n'
printf 'AUCUN flash macOS : voir le verdict ci-dessous.\n\n'
printf 'Architecture (uname -m)      : %s\n' "$UNAME_M"
printf 'Modèle device-tree           : %s\n' "$dt_model"
printf 'Produit DMI                  : %s\n' "$dmi_product"
printf 'Fournisseur DMI              : %s\n' "$dmi_vendor"
printf 'Nom de carte ChromeOS (board): %s\n' "$board"
printf 'CPU (model name)             : %s\n' "$cpu_model_name"
printf 'CPU (Hardware)               : %s\n' "$cpu_hardware"
printf 'Distribution détectée        : %s\n' "$(os_id)"
printf '\n=== Clés USB amovibles visibles (détection seulement) ===\n'
detect_usb
printf '\n'

# --- Verdict macOS ----------------------------------------------------------
is_arm=0
is_x86=0
case "$UNAME_M" in
    aarch64 | arm64 | armv* | arm*)
        is_arm=1
        cat <<'EOF'
VERDICT : ❌ macOS natif impossible sur cette machine.
  - « Adapter macOS aux composants » ne se fait pas par un script :
    Apple écrit macOS uniquement pour ses puces, avec sa chaîne de
    démarrage signée, son device tree et ses pilotes (CPU, GPU/Metal,
    Wi-Fi, audio...). Il n'existe aucun pilote macOS pour le SoC
    MediaTek Kompanio 540/MT8189 ni pour le GPU Mali-G57 de ce CM1406.
  - Sans accélération GPU Metal, même un boot hypothétique serait
    inutilisable. La « fluidité maximale » macOS est donc hors de
    portée sur ce matériel.
  - AUCUN flash n'a été effectué, aucune clé n'a été effacée,
    la machine n'a pas été redémarrée.
  - Alternatives : vrai Mac à distance, ou Linux/Debian via Crostini.
    Voir docs/alternatives.md et docs/install-debian.md.
EOF
        ;;
    x86_64 | amd64)
        is_x86=1
        cat <<'EOF'
VERDICT : ⚠️  x86_64 détecté — macOS NON garanti et NON flashé ici.
  - Une éventuelle piste Hackintosh exigerait un Chromebook Intel
    précis, un nom de carte supporté par MrChromebox et OpenCore.
  - Ce script ne prépare aucun média macOS dans tous les cas.
EOF
        ;;
    *)
        cat <<'EOF'
VERDICT : ❓ Architecture indéterminée.
  - Relancez dans le shell ChromeOS (mode développeur) ou le terminal
    Crostini, ou relevez le nom de carte en Recovery Mode.
  - En cas de doute : ne flashez rien.
EOF
        ;;
esac

# --- Suite éventuelle : accès distant à un vrai Mac ------------------------
if [ "$MODE" = "remote" ]; then
    print_remote_mac
    exit 0
fi

# --- Suite éventuelle : outils Linux ---------------------------------------
if [ "$MODE" = "tools" ]; then
    install_linux_tools
    exit $?
fi

if [ "$is_arm" -eq 1 ]; then
    exit 2
fi
if [ "$is_x86" -eq 1 ]; then
    exit 0
fi
exit 3
