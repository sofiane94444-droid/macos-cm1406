#!/usr/bin/env bash
# install-debian-usb.sh — Debian ARM64 bootable depuis une clé USB sur
# ASUS Chromebook CM1406 (google,tarkin, MediaTek MT8189).
#
# MÉTHODE (la seule qui peut démarrer sur ce modèle) :
#   Une image Debian ARM64 générique ne démarre PAS sur un CM1406 :
#   le firmware d'origine (coreboot/depthcharge) n'est pas un UEFI
#   générique et attend un noyau ChromeOS. La méthode utilisée par
#   les projets Linux pour cette carte consiste à :
#     1. lire le noyau ChromeOS STOCK depuis la partition KERN active
#        de la machine (il contient déjà le bon arbre de périphériques
#        MT8189/tarkin et l'initramfs ChromeOS) ;
#     2. le re-signer avec les clés développeur vboot (futility),
#        en réglant la ligne de commande sur
#        root=PARTUUID=%U/PARTNROFF=1 (racine = partition suivante) ;
#     3. écrire ce noyau sur la partition 1 d'une clé USB (GPT cgpt,
#        type « kernel », priorité 15) ;
#     4. écrire un rootfs Debian ARM64 sur la partition 2, en y
#        recopiant les modules noyau et firmwares ChromeOS lus sur
#        la machine en cours ;
#     5. démarrer avec Ctrl+U en mode développeur, clé branchée.
#   Le stockage interne n'est JAMAIS écrit : il est seulement lu.
#
# EXPÉRIMENTAL : cette adaptation Debian n'a pas été exécutée sur un
# CM1406 physique dans l'environnement de développement de ce dépôt.
# Le principe « noyau stock re-signé + rootfs Linux sur USB » est
# celui des projets Linux Tarkin existants, qui annoncent des boots
# réussis sur CM1406 ; le démarrage Debian précis reste à confirmer
# sur votre machine. Voir docs/debian-usb.md.
#
# SÉCURITÉ :
#   - par défaut : DRY-RUN (aucune écriture, aucun périphérique touché)
#   - l'écriture exige : root, une carte tarkin/aarch64 détectée, un
#     rootfs Debian valide (--rootfs-tarball), des flags de boot USB
#     déjà réglés (ou --set-boot-flags explicite), un périphérique
#     cible explicitement nommé ET vérifié USB amovible (TRAN=usb,
#     RM=1, distinct du disque interne), et une double confirmation
#     tapée au clavier (chemin complet + « ERASE <périphérique> »).
#   - macOS n'est jamais écrit par ce script.
#
# Usage (dans le shell développeur ChromeOS, VT2, machine éteinte
# ou allumée, clé USB branchée) :
#   sudo ./install-debian-usb.sh --dry-run \
#       --rootfs-tarball ~/Downloads/debian-rootfs.tar.xz \
#       --write-usb /dev/sdX
#   sudo ./install-debian-usb.sh --write-usb /dev/sdX \
#       --rootfs-tarball ~/Downloads/debian-rootfs.tar.xz
#
# Codes de sortie :
#   0 = dry-run/préflight OK, ou écriture+verify réussis
#   2 = machine non fournie (pas aarch64/tarkin) dans ce contexte
#   3 = flags crossystem de boot USB non réglés
#   4 = confirmation tapée incorrecte/non donnée
#   5 = usage, prérequis ou rootfs invalide
#   6 = périphérique cible refusé (interne, non USB, trop petit...)
#   7 = échec pendant l'écriture ou la vérification
#
# Surcharge pour les tests (ne pas utiliser en vrai diagnostic) :
#   CHECK_UNAME_M, CHECK_DT_MODEL_FILE, CHECK_BOARD_VALUE,
#   CHECK_EUID_VALUE, CHECK_ROOTDEV_FILE, CHECK_CROSSYSTEM_FILE,
#   CHECK_USB_LIST_FILE

set -u

MODE="dry"
TARGET=""
ROOTFS_TAR=""
SET_FLAGS=0
EXPLICIT_DRY=0

UNAME_M="${CHECK_UNAME_M:-$(uname -m 2>/dev/null || echo inconnu)}"
DT_MODEL_FILE="${CHECK_DT_MODEL_FILE:-/sys/firmware/devicetree/base/model}"
LSB_RELEASE_FILE="${CHECK_LSB_RELEASE:-/etc/lsb-release}"
ROOTDEV_FILE="${CHECK_ROOTDEV_FILE:-}"
CROSSYSTEM_FILE="${CHECK_CROSSYSTEM_FILE:-}"
USB_LIST_FILE="${CHECK_USB_LIST_FILE:-}"
EUID_VALUE="${CHECK_EUID_VALUE:-${EUID:-$(id -u 2>/dev/null || echo inconnu)}}"
WORKDIR=""

cleanup_workdir() {
    if [ -n "$WORKDIR" ] && [ -d "$WORKDIR" ]; then
        rm -rf "$WORKDIR"
    fi
}
trap cleanup_workdir EXIT

print_usage() {
    cat <<'EOF'
Usage :
  sudo ./install-debian-usb.sh --dry-run \
      --rootfs-tarball debian-rootfs.tar.xz --write-usb /dev/sdX

  sudo ./install-debian-usb.sh --write-usb /dev/sdX \
      --rootfs-tarball debian-rootfs.tar.xz [--set-boot-flags]

Options :
  --dry-run            Préflight + plan détaillé, AUCUNE écriture (défaut)
  --write-usb DEV      Écrire Debian sur cette clé USB (ex. /dev/sda)
  --rootfs-tarball F   Rootfs Debian ARM64 (.tar/.tar.xz/.tar.gz) validé
  --set-boot-flags     Réglage explicite : crossystem dev_boot_usb=1
                       dev_boot_signed_only=0 (demandé à part, jamais
                       silencieux)
  --help               Cette aide

Méthode : noyau ChromeOS stock de la machine, re-signé (futility,
cmdline root=PARTUUID=%U/PARTNROFF=1), partition 1 GPT « kernel » ;
rootfs Debian ARM64 + modules/firmwares stock sur la partition 2.
Démarrage : mode développeur, clé branchée, Ctrl+U.
Stockage interne : lecture seule uniquement, jamais écrit.
Expérimental : voir docs/debian-usb.md.
EOF
}

read_clean() {
    local file="$1" value=""
    if [ -r "$file" ]; then
        value="$(tr -d '\000' < "$file" 2>/dev/null | head -n 1 | tr -s ' \t' ' ' | sed 's/^ //; s/ $//')"
    fi
    if [ -z "$value" ]; then printf 'inconnu'; else printf '%s' "$value"; fi
}

chromeos_board() {
    local board=""
    if [ -n "${CHECK_BOARD_VALUE:-}" ]; then
        printf '%s' "$CHECK_BOARD_VALUE"
        return 0
    fi
    if [ -r "$LSB_RELEASE_FILE" ]; then
        board="$(grep -m 1 '^CHROMEOS_RELEASE_BOARD=' "$LSB_RELEASE_FILE" 2>/dev/null | cut -d= -f2-)"
    fi
    if [ -z "$board" ] && command -v crossystem >/dev/null 2>&1; then
        board="$(crossystem board 2>/dev/null || true)"
    fi
    if [ -z "$board" ]; then printf 'inconnu'; else printf '%s' "$board"; fi
}

is_tarkin() {
    local model_lower board_lower
    model_lower="$(printf '%s' "$DT_MODEL" | tr '[:upper:]' '[:lower:]')"
    board_lower="$(printf '%s' "$BOARD" | tr '[:upper:]' '[:lower:]')"
    case "$model_lower" in *tarkin*) return 0 ;; esac
    case "$board_lower" in *tarkin*) return 0 ;; esac
    return 1
}

is_aarch64() {
    case "$UNAME_M" in aarch64 | arm64) return 0 ;; esac
    return 1
}

rootdev_value() {
    local value=""
    if [ -n "$ROOTDEV_FILE" ] && [ -r "$ROOTDEV_FILE" ]; then
        value="$(head -n 1 "$ROOTDEV_FILE" | tr -d ' \r\n')"
    elif command -v rootdev >/dev/null 2>&1; then
        value="$(rootdev -d 2>/dev/null || true)"
    fi
    if [ -z "$value" ]; then printf 'inconnu'; else printf '%s' "$value"; fi
}

flag_value() {
    local key="$1" value=""
    if [ -n "$CROSSYSTEM_FILE" ] && [ -r "$CROSSYSTEM_FILE" ]; then
        value="$(grep -m 1 "^${key}=" "$CROSSYSTEM_FILE" 2>/dev/null | cut -d= -f2- | tr -d ' \r')"
    elif command -v crossystem >/dev/null 2>&1; then
        value="$(crossystem "$key" 2>/dev/null | head -n 1 | tr -d ' \r')"
    fi
    if [ -z "$value" ]; then printf 'inconnu'; else printf '%s' "$value"; fi
}

flags_ready() {
    local usb ext signed
    usb="$(flag_value dev_boot_usb)"
    ext="$(flag_value dev_boot_external)"
    signed="$(flag_value dev_boot_signed_only)"
    if { [ "$usb" = "1" ] || [ "$ext" = "1" ]; } && [ "$signed" = "0" ]; then
        return 0
    fi
    return 1
}

print_flags_help() {
    cat <<'EOF'
Flags de boot USB non prêts. À régler manuellement dans le shell
développeur ChromeOS (crosh -> shell, ou VT2), puis relancer :
  sudo crossystem dev_boot_usb=1 dev_boot_signed_only=0
  crossystem dev_boot_usb dev_boot_external dev_boot_signed_only devsw_boot
Attendu : dev_boot_usb=1 (ou dev_boot_external=1) et
dev_boot_signed_only=0. Le mode développeur doit déjà être actif
(devsw_boot=1) : ce script ne l'active jamais à votre place.
Pour que le script règle ces deux flags après confirmation, utilisez
explicitement --set-boot-flags.
EOF
}

# --- Validation du rootfs Debian -------------------------------------------
# $1 = chemin du tarball. Retourne 0 si Debian ARM64 plausible.
validate_rootfs_tarball() {
    local tarball="$1" listing os_member passwd_member os_id has_user
    if [ ! -r "$tarball" ]; then
        printf 'ERREUR : rootfs illisible : %s\n' "$tarball" >&2
        return 5
    fi
    if ! command -v tar >/dev/null 2>&1; then
        printf 'ERREUR : tar absent sur cette machine.\n' >&2
        return 5
    fi
    listing="$(tar -tf "$tarball" 2>/dev/null)" || {
        printf 'ERREUR : impossible de lister le tarball (format/corrompu) : %s\n' "$tarball" >&2
        return 5
    }
    os_member="$(printf '%s\n' "$listing" | grep -E '(^|/)etc/os-release$' | head -n 1)"
    if [ -z "$os_member" ]; then
        printf 'ERREUR : etc/os-release absent du rootfs (rootfs Debian incomplet).\n' >&2
        return 5
    fi
    os_id="$(tar -xOf "$tarball" "$os_member" 2>/dev/null | grep -m 1 '^ID=' | cut -d= -f2- | tr -d '"\r')"
    if [ "$os_id" != "debian" ]; then
        printf 'ERREUR : rootfs détecté « %s », Debian attendu (ID=debian).\n' "${os_id:-inconnu}" >&2
        return 5
    fi
    if ! printf '%s\n' "$listing" | grep -Eq '(^|/)usr/lib/systemd/systemd$|(^|/)(sbin|usr/sbin)/init$'; then
        printf 'ERREUR : init systemd introuvable dans le rootfs.\n' >&2
        return 5
    fi
    passwd_member="$(printf '%s\n' "$listing" | grep -E '(^|/)etc/passwd$' | head -n 1)"
    has_user=""
    if [ -n "$passwd_member" ]; then
        has_user="$(tar -xOf "$tarball" "$passwd_member" 2>/dev/null | awk -F: '$3 >= 1000 && $7 !~ /(nologin|false)$/ {print $1; exit}')"
    fi
    if [ -z "$has_user" ]; then
        printf 'ERREUR : aucun utilisateur UID>=1000 avec shell dans etc/passwd.\n' >&2
        printf 'Créez un utilisateur dans le rootfs (voir docs/debian-usb.md).\n' >&2
        return 5
    fi
    printf 'Rootfs OK : Debian, init présent, utilisateur « %s » trouvé.\n' "$has_user"
    return 0
}

# --- Validation du périphérique cible --------------------------------------
# Affiche « TRAN RM SIZE_BYTES » ou rien. Lecture seule.
target_info() {
    local device="$1" base
    base="$(basename "$device")"
    if [ -n "$USB_LIST_FILE" ] && [ -r "$USB_LIST_FILE" ]; then
        awk -v b="$base" '$1 == b {print $2, $3, $4; found=1} END {exit !found}' "$USB_LIST_FILE" 2>/dev/null
        return $?
    fi
    if command -v lsblk >/dev/null 2>&1; then
        local tran rm size
        tran="$(lsblk -dn -o TRAN "$device" 2>/dev/null | head -n 1)"
        rm="$(lsblk -dn -o RM "$device" 2>/dev/null | head -n 1)"
        size="$(lsblk -bdn -o SIZE "$device" 2>/dev/null | head -n 1)"
        if [ -n "$tran" ] || [ -n "$size" ]; then
            printf '%s %s %s\n' "$tran" "$rm" "$size"
            return 0
        fi
    fi
    return 1
}

validate_target() {
    local device="$1" info tran rm size rootdev
    rootdev="$(rootdev_value)"
    case "$device" in
        /dev/*) ;;
        *)
            printf 'ERREUR : cible invalide « %s » (chemin /dev/... attendu, pas une partition).\n' "$device" >&2
            return 6
            ;;
    esac
    case "$device" in
        *[0-9]p[0-9]* | /dev/*[0-9])
            # Refuse les partitions (/dev/sda1, /dev/mmcblk0p2...) ainsi
            # que les disques mmc/nvme génériques ambigus : on vise un
            # disque USB entier de type /dev/sdX.
            if [ -z "$USB_LIST_FILE" ]; then
                printf 'ERREUR : « %s » ressemble à une partition ; donnez le disque USB entier (ex. /dev/sda).\n' "$device" >&2
                return 6
            fi
            ;;
    esac
    if [ -z "$USB_LIST_FILE" ] && [ ! -b "$device" ]; then
        printf 'ERREUR : périphérique bloc introuvable : %s\n' "$device" >&2
        return 6
    fi
    if [ "$device" = "$rootdev" ]; then
        printf 'ERREUR : « %s » est le disque interne de la machine (rootdev). Refus absolu.\n' "$device" >&2
        return 6
    fi
    info="$(target_info "$device")" || {
        printf 'ERREUR : impossible d identifier « %s » (lsblk). Branchez la clé et réessayez.\n' "$device" >&2
        return 6
    }
    tran="$(printf '%s' "$info" | awk '{print $1}')"
    rm="$(printf '%s' "$info" | awk '{print $2}')"
    size="$(printf '%s' "$info" | awk '{print $3}' | tr -dc '0-9')"
    printf 'Cible : %s — transport=%s amovible=%s taille=%s octets\n' "$device" "${tran:-inconnu}" "${rm:-inconnu}" "${size:-inconnu}"
    if [ "$tran" != "usb" ] || [ "$rm" != "1" ]; then
        printf 'ERREUR : cible refusée — stockage interne ou non USB amovible (transport=%s, amovible=%s).\n' "${tran:-inconnu}" "${rm:-inconnu}" >&2
        printf 'Le disque interne eMMC (/dev/mmc*), NVMe et SATA ne sont JAMAIS une cible valide ici.\n' >&2
        return 6
    fi
    case "$size" in
        '' | *[!0-9]*)
            printf 'ERREUR : taille de la cible illisible.\n' >&2
            return 6
            ;;
    esac
    if [ "$size" -lt 8589934592 ]; then
        printf 'ERREUR : clé trop petite (%s octets) ; 8 Gio minimum requis.\n' "$size" >&2
        return 6
    fi
    if [ -z "$USB_LIST_FILE" ] && command -v lsblk >/dev/null 2>&1; then
        local mounts
        mounts="$(lsblk -nr -o MOUNTPOINTS "$device" 2>/dev/null | tr -d '[:space:]')"
        if [ -n "$mounts" ]; then
            printf 'ERREUR : partitions de la clé encore montées (%s). Démontez-les (gestionnaire de fichiers) puis réessayez.\n' "$mounts" >&2
            return 6
        fi
    fi
    return 0
}

partition_dev() {
    # /dev/sda -> /dev/sda2 ; /dev/mmcblk0 -> /dev/mmcblk0p2
    local disk="$1" num="$2" base
    base="$(basename "$disk")"
    case "$base" in
        *[0-9]) printf '%sp%s' "$disk" "$num" ;;
        *) printf '%s%s' "$disk" "$num" ;;
    esac
}

print_plan() {
    cat <<EOF
=== Plan (dry-run : rien n'est exécuté) ===
Machine cible réelle : aarch64, carte tarkin (google,tarkin).
1. Lire le noyau ChromeOS stock sur la partition KERN active du
   disque interne (lecture seule, via rootdev/cgpt).
2. Re-signer : futility vbutil_kernel --repack <blob> \\
       --keyblock /usr/share/vboot/devkeys/kernel.keyblock \\
       --signprivate /usr/share/vboot/devkeys/kernel_data_key.vbprivk \\
       --config <cmdline> --flags 0
   avec cmdline = root=PARTUUID=%U/PARTNROFF=1
   puis futility vbutil_kernel --verify <nouveau-blob> (<= 64 Mio).
3. Préparer un rootfs Debian ARM64 (tarball fourni/mis à jour avec
   modules du noyau stock + firmwares ChromeOS copiés en lecture
   seule depuis la machine, hostname, fstab, getty@tty1).
4. mkfs.ext4 -d <rootfs> <image-rootfs> — aucune écriture directe
   avant que l'image soit prête et re-vérifiable.
5. GPT sur la clé (cgpt) : p1 kernel KERN-A (secteur 8192, 131072
   secteurs, priorité 15), p2 root DEBIAN (reste de la clé).
6. Écrire le noyau sur p1, l'image rootfs sur p2 (dd, fsync),
   relire p1 : sha256 identique + futility --verify OK.
7. Démarrage : clé branchée, mode développeur, écran « OS
   verification is OFF », taper Ctrl+U (ou « Boot from external
   disk »). Sans la clé, Ctrl+D démarre ChromeOS normalement.
EOF
    if [ -n "$TARGET" ]; then
        printf 'Périphérique visé par ce plan : %s\n' "$TARGET"
    fi
    if [ -n "$ROOTFS_TAR" ]; then
        printf 'Rootfs visé par ce plan        : %s\n' "$ROOTFS_TAR"
    fi
}

confirm_target() {
    local device="$1" answer=""
    printf '\nATTENTION : tout le contenu de %s sera EFFACÉ.\n' "$device"
    printf 'Le disque interne (%s) ne sera pas touché.\n' "$(rootdev_value)"
    printf 'Tapez le chemin complet du périphérique cible pour continuer : '
    read -r answer || answer=""
    if [ "$answer" != "$device" ]; then
        printf '\nAnnulé : confirmation incorrecte. Aucune modification effectuée.\n'
        return 4
    fi
    printf 'Tapez ERASE %s pour confirmer l effacement : ' "$device"
    read -r answer || answer=""
    if [ "$answer" != "ERASE $device" ]; then
        printf '\nAnnulé : confirmation incorrecte. Aucune modification effectuée.\n'
        return 4
    fi
    return 0
}

# --- Écriture réelle (jamais atteinte en dry-run ni dans les tests) --------
checked_tools() {
    local missing="" tool
    for tool in cgpt futility mkfs.ext4 tar python3 sha256sum dd sync lsblk stat du; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            missing="$missing $tool"
        fi
    done
    if [ ! -r /usr/share/vboot/devkeys/kernel.keyblock ]; then
        missing="$missing kernel.keyblock(/usr/share/vboot/devkeys)"
    fi
    if [ ! -r /usr/share/vboot/devkeys/kernel_data_key.vbprivk ]; then
        missing="$missing kernel_data_key.vbprivk(/usr/share/vboot/devkeys)"
    fi
    if [ -n "$missing" ]; then
        printf 'ERREUR : outils/cles manquants avant écriture :%s\n' "$missing" >&2
        return 5
    fi
    return 0
}

choose_kernel_partition() {
    # $1 = disque interne. Affiche le numéro (1 ou 3) de la partition
    # KERN-* ayant la priorité cgpt la plus élevée.
    local disk="$1" best=1 best_prio=-1 n label prio
    for n in 1 3; do
        label="$(cgpt show -i "$n" -l "$disk" 2>/dev/null || true)"
        case "$label" in
            KERN-A | KERN-B)
                prio="$(cgpt show -i "$n" -P "$disk" 2>/dev/null || echo 0)"
                case "$prio" in '' | *[!0-9-]*) prio=0 ;; esac
                if [ "$prio" -gt "$best_prio" ]; then
                    best_prio="$prio"
                    best="$n"
                fi
                ;;
        esac
    done
    printf '%s' "$best"
}

write_debian_usb() {
    local device="$1" tarball="$2"
    local internal kpart kdev stock_blob new_blob cmdline_file staging rootfs_dir rootfs_img
    local ksize rootfs_bytes img_bytes blocks total_sectors p2_size p1_dev p2_dev
    local hash_new hash_readback

    internal="$(rootdev_value)"
    if [ "$internal" = "inconnu" ]; then
        printf 'ERREUR : disque interne indéterminé (rootdev). Abandon avant écriture.\n' >&2
        return 7
    fi
    WORKDIR="$(mktemp -d /var/tmp/debian-usb.XXXXXX 2>/dev/null || mktemp -d)"
    if [ -z "$WORKDIR" ] || [ ! -d "$WORKDIR" ]; then
        printf 'ERREUR : dossier de travail temporaire impossible à créer.\n' >&2
        return 7
    fi
    printf 'Dossier de travail : %s (supprimé à la fin)\n' "$WORKDIR"

    kpart="$(choose_kernel_partition "$internal")"
    kdev="$(partition_dev "$internal" "$kpart")"
    printf 'Disque interne (lecture seule) : %s — noyau actif : %s\n' "$internal" "$kdev"
    stock_blob="$WORKDIR/stock-kernel.blob"
    dd if="$kdev" of="$stock_blob" bs=4M conv=sync,noerror 2>/dev/null || {
        printf 'ÉCHEC : lecture du noyau stock depuis %s.\n' "$kdev" >&2
        return 7
    }

    cmdline_file="$WORKDIR/cmdline.txt"
    printf 'root=PARTUUID=%%U/PARTNROFF=1\n' > "$cmdline_file"
    new_blob="$WORKDIR/debian-kernel.blob"
    futility vbutil_kernel --repack "$new_blob" \
        --keyblock /usr/share/vboot/devkeys/kernel.keyblock \
        --signprivate /usr/share/vboot/devkeys/kernel_data_key.vbprivk \
        --config "$cmdline_file" --flags 0 "$stock_blob" || {
        printf 'ÉCHEC : futility --repack du noyau stock.\n' >&2
        return 7
    }
    futility vbutil_kernel --verify "$new_blob" >/dev/null 2>&1 || {
        printf 'ÉCHEC : le noyau re-signé ne passe pas futility --verify.\n' >&2
        return 7
    }
    ksize="$(wc -c < "$new_blob" | tr -d ' ')"
    if [ "$ksize" -gt 67108864 ]; then
        printf 'ÉCHEC : noyau re-signé trop gros pour p1 (%s octets > 64 Mio).\n' "$ksize" >&2
        return 7
    fi
    printf 'Noyau stock re-signé et vérifié (%s octets).\n' "$ksize"

    staging="$WORKDIR/rootfs"
    mkdir -p "$staging" || return 7
    tar -xf "$tarball" -C "$staging" || {
        printf 'ÉCHEC : extraction du rootfs Debian.\n' >&2
        return 7
    }
    local krel
    krel="$(uname -r)"
    if [ -d "/lib/modules/$krel" ]; then
        mkdir -p "$staging/lib/modules/$krel"
        cp -a "/lib/modules/$krel/." "$staging/lib/modules/$krel/" || return 7
        printf 'Modules du noyau stock recopiés (%s).\n' "$krel"
    else
        printf 'AVERTISSEMENT : /lib/modules/%s absent sur la machine — vérifiez le rootfs.\n' "$krel" >&2
    fi
    if [ -d /lib/firmware ]; then
        mkdir -p "$staging/lib/firmware"
        cp -a /lib/firmware/. "$staging/lib/firmware/" 2>/dev/null || true
        printf 'Firmwares ChromeOS recopiés.\n'
    fi
    printf 'debian-cm1406\n' > "$staging/etc/hostname"
    {
        printf '# Racine montée par le noyau (root=PARTUUID=%%U/PARTNROFF=1)\n'
        printf 'proc /proc proc defaults 0 0\n'
        printf 'sysfs /sys sysfs defaults 0 0\n'
        printf 'devpts /dev/pts devpts mode=0620,gid=5 0 0\n'
    } > "$staging/etc/fstab"
    if [ -e "$staging/lib/systemd/system/getty@tty1.service" ]; then
        mkdir -p "$staging/etc/systemd/system/getty.target.wants"
        ln -sf /lib/systemd/system/getty@tty1.service \
            "$staging/etc/systemd/system/getty.target.wants/getty@tty1.service"
    fi

    rootfs_dir="$staging"
    rootfs_bytes="$(du -sb "$rootfs_dir" | cut -f1)"
    img_bytes=$((rootfs_bytes + rootfs_bytes / 5 + 64 * 1024 * 1024))
    blocks=$(( (img_bytes + 1023) / 1024 ))
    rootfs_img="$WORKDIR/debian-rootfs.img"
    mkfs.ext4 -q -L CM1406_DEBIAN -d "$rootfs_dir" "$rootfs_img" "$blocks" || {
        printf 'ÉCHEC : création de l image rootfs ext4.\n' >&2
        return 7
    }

    local info size_bytes
    info="$(target_info "$device")"
    size_bytes="$(printf '%s' "$info" | awk '{print $3}' | tr -dc '0-9')"
    total_sectors=$((size_bytes / 512))
    p2_size=$((total_sectors - 139264 - 34))
    if [ "$p2_size" -le 0 ] || [ "$img_bytes" -gt $((p2_size * 512)) ]; then
        printf 'ÉCHEC : image rootfs trop grande pour la clé.\n' >&2
        return 7
    fi

    printf 'Écriture de %s (GPT cgpt, p1 kernel, p2 rootfs Debian)...\n' "$device"
    cgpt create "$device" || return 7
    cgpt add -i 1 -t kernel -b 8192 -s 131072 -l KERN-A -P 15 "$device" || return 7
    cgpt add -i 2 -t root -b 139264 -s "$p2_size" -l DEBIAN "$device" || return 7
    sync
    command -v partprobe >/dev/null 2>&1 && partprobe "$device" 2>/dev/null || true
    sleep 1
    p1_dev="$(partition_dev "$device" 1)"
    p2_dev="$(partition_dev "$device" 2)"
    dd if="$new_blob" of="$p1_dev" bs=4M conv=fsync 2>/dev/null || {
        printf 'ÉCHEC : écriture du noyau sur %s.\n' "$p1_dev" >&2
        return 7
    }
    dd if="$rootfs_img" of="$p2_dev" bs=4M conv=fsync 2>/dev/null || {
        printf 'ÉCHEC : écriture du rootfs sur %s.\n' "$p2_dev" >&2
        return 7
    }
    sync

    hash_new="$(sha256sum "$new_blob" | cut -d' ' -f1)"
    dd if="$p1_dev" of="$WORKDIR/readback.blob" bs=4M count=17 conv=sync,noerror 2>/dev/null || return 7
    # Compare uniquement les octets réellement écrits (p1 tronquée à la
    # taille du blob par dd count ci-dessus peut contenir du surplus :
    # on compare donc le hash du blob relu à la taille exacte).
    head -c "$ksize" "$WORKDIR/readback.blob" > "$WORKDIR/readback-trimmed.blob" || return 7
    hash_readback="$(sha256sum "$WORKDIR/readback-trimmed.blob" | cut -d' ' -f1)"
    if [ "$hash_new" != "$hash_readback" ]; then
        printf 'ÉCHEC : relecture p1 différente du noyau écrit (hash).\n' >&2
        return 7
    fi
    futility vbutil_kernel --verify "$WORKDIR/readback-trimmed.blob" >/dev/null 2>&1 || {
        printf 'ÉCHEC : noyau relu sur la clé non vérifiable.\n' >&2
        return 7
    }
    printf 'Vérification OK : noyau relu identique (sha256) et futility --verify OK.\n'
    cgpt show "$device" 2>/dev/null || true
    printf '\nTerminée. Démarrage : clé branchée, mode développeur,\n'
    printf 'écran « OS verification is OFF » -> taper Ctrl+U.\n'
    printf 'Sans la clé (ou Ctrl+D) : ChromeOS démarre normalement.\n'
    return 0
}

# --- Analyse des arguments ---------------------------------------------------
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) MODE="dry"; EXPLICIT_DRY=1; shift ;;
        --write-usb)
            [ $# -ge 2 ] || { printf 'ERREUR : --write-usb exige un périphérique.\n' >&2; exit 5; }
            MODE="write"; TARGET="$2"; shift 2 ;;
        --rootfs-tarball)
            [ $# -ge 2 ] || { printf 'ERREUR : --rootfs-tarball exige un fichier.\n' >&2; exit 5; }
            ROOTFS_TAR="$2"; shift 2 ;;
        --set-boot-flags) SET_FLAGS=1; shift ;;
        --help | -h) print_usage; exit 0 ;;
        *)
            printf 'Option invalide : %s\n\n' "$1" >&2
            print_usage >&2
            exit 5 ;;
    esac
done

if [ "$EXPLICIT_DRY" -eq 1 ]; then MODE="dry"; fi

DT_MODEL="$(read_clean "$DT_MODEL_FILE")"
BOARD="$(chromeos_board)"
ROOTDEV_VALUE="$(rootdev_value)"

printf '=== install-debian-usb.sh — Debian USB pour CM1406 (tarkin) ===\n'
printf 'Mode : %s (aucune écriture en dry-run)\n' "$MODE"
printf 'Architecture (uname -m)      : %s\n' "$UNAME_M"
printf 'Modèle device-tree           : %s\n' "$DT_MODEL"
printf 'Nom de carte ChromeOS (board): %s\n' "$BOARD"
printf 'Disque interne (rootdev)     : %s\n' "$ROOTDEV_VALUE"
printf 'Flags boot USB               : dev_boot_usb=%s dev_boot_external=%s dev_boot_signed_only=%s\n' \
    "$(flag_value dev_boot_usb)" "$(flag_value dev_boot_external)" "$(flag_value dev_boot_signed_only)"
printf '\n'

if ! is_aarch64 || ! is_tarkin; then
    printf 'VERDICT : écriture sur machine impossible ici — pas de CM1406 tarkin aarch64 détecté (ou information illisible).\n'
    printf 'Ce script doit tourner SUR le CM1406, dans le shell développeur ChromeOS (VT2), pas dans Crostini ni sur un PC x86.\n'
    printf 'Sur un autre poste, servez-vous uniquement à préparer le rootfs Debian (voir docs/debian-usb.md).\n'
    print_plan
    exit 2
fi

# Machine cible détectée.
if [ -n "$ROOTFS_TAR" ]; then
    validate_rootfs_tarball "$ROOTFS_TAR" || exit $?
fi
if [ -n "$TARGET" ]; then
    validate_target "$TARGET" || exit $?
fi

if [ "$MODE" = "dry" ]; then
    print_plan
    printf '\nDRY-RUN terminé : AUCUN périphérique modifié.\n'
    printf 'Pour écrire réellement : relancez avec --write-usb <clé> --rootfs-tarball <fichier> en root.\n'
    exit 0
fi

# --- Mode écriture : barrières avant toute modification ---------------------
if [ -z "$TARGET" ]; then
    printf 'ERREUR : --write-usb <périphérique> manquant. Aucune modification effectuée.\n' >&2
    exit 5
fi
if [ -z "$ROOTFS_TAR" ]; then
    printf 'ERREUR : --rootfs-tarball <fichier> manquant (préparez-le, voir docs/debian-usb.md). Aucune modification effectuée.\n' >&2
    exit 5
fi
if [ "$EUID_VALUE" != "0" ]; then
    printf 'ERREUR : écriture refusée hors root (EUID=%s). Dans le shell développeur ChromeOS : sudo ./install-debian-usb.sh ...\n' "$EUID_VALUE" >&2
    exit 5
fi
validate_rootfs_tarball "$ROOTFS_TAR" || exit $?
validate_target "$TARGET" || exit $?

if ! flags_ready && [ "$SET_FLAGS" -ne 1 ]; then
    print_flags_help
    printf 'Écriture refusée avant confirmation : flags non prêts. Aucune modification effectuée.\n' >&2
    exit 3
fi

confirm_target "$TARGET" || exit $?

checked_tools || exit $?

if [ "$SET_FLAGS" -eq 1 ] && ! flags_ready; then
    printf 'Réglage explicite des flags : crossystem dev_boot_usb=1 dev_boot_signed_only=0\n'
    crossystem dev_boot_usb=1 dev_boot_signed_only=0 || {
        printf 'ÉCHEC : crossystem a refusé les flags. Abandon avant écriture.\n' >&2
        exit 3
    }
    if ! flags_ready; then
        printf 'ÉCHEC : flags toujours non prêts après réglage. Abandon avant écriture.\n' >&2
        print_flags_help >&2
        exit 3
    fi
fi

write_debian_usb "$TARGET" "$ROOTFS_TAR"
exit $?
