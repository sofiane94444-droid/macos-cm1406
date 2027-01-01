# Debian ARM64 sur clé USB, démarré en mode développeur (CM1406)

C’est la méthode **locale** qui peut fonctionner sur ce modèle : écrire
un rootfs Debian ARM64 sur une clé USB, puis la démarrer comme disque
externe depuis le mode développeur ChromeOS (`Ctrl+U`). Ce n’est pas
macOS — c’est du Linux, avec le noyau d’origine de la machine.

> **Statut honnête : expérimental.** Le principe ci-dessous (noyau
> ChromeOS stock re-signé + rootfs Linux sur la partition 2) est celui
> des projets Linux pour carte `tarkin`, qui annoncent des démarrages
> réussis sur CM1406. L’adaptation Debian de ce dépôt n’a pas été
> exécutée sur un CM1406 physique dans notre environnement : le
> démarrage doit être confirmé sur votre machine. Ne promettrez jamais
> « ça marche » sans ce test — et ne touchez pas un Chromebook prêté
> par un établissement sans autorisation.

## Pourquoi une image Debian générique ne suffit pas

Une ISO/image Debian ARM64 classique suppose un démarrage UEFI/ACPI ou
un chargeur générique. Le CM1406 démarre avec coreboot + depthcharge,
qui attend un **noyau ChromeOS au format vboot**, accompagné de l’arbre
de périphériques `google,tarkin`. La méthode consiste donc à réutiliser
le noyau stock de la machine, dont l’initramfs interne sait monter la
partition racine suivante (`root=PARTUUID=%U/PARTNROFF=1`).

## Vue d’ensemble

```text
CM1406 (mode développeur)
  ├─ disque interne : ChromeOS inchangé (lecture seule du script)
  └─ clé USB (effacée, ≥ 8 Gio)
       ├─ p1 : noyau ChromeOS stock, re-signé clés développeur
       │       (futility --repack --flags 0, cmdline PARTNROFF=1)
       └─ p2 : rootfs Debian ARM64 (+ modules/firmwares stock)
Démarrage : clé branchée → écran « OS verification is OFF » → Ctrl+U
Retour ChromeOS : retirer la clé, ou Ctrl+D au démarrage.
```

## Étape A — Préparer le rootfs Debian (dans Crostini)

Crostini ne peut ni écrire la clé en bloc, ni régler les flags
firmware : il sert uniquement à fabriquer le tarball Debian ARM64,
de façon native (le CM1406 est ARM64, pas besoin de QEMU).

Dans le terminal Linux (Crostini) :

```bash
sudo apt update && sudo apt install -y mmdebstrap
rm -rf ~/debian-rootfs && mkdir ~/debian-rootfs

sudo mmdebstrap --arch=arm64 \
  --include='systemd,openssh-server,network-manager,wpasupplicant,sudo,curl,htop,firmware-mediatek' \
  trixie ~/debian-rootfs \
  'deb http://deb.debian.org/debian trixie main contrib non-free-firmware'

# Utilisateur de connexion (le script refuse un rootfs sans utilisateur)
sudo chroot ~/debian-rootfs useradd -m -G sudo,netdev -s /bin/bash debian
sudo chroot ~/debian-rootfs passwd debian

sudo tar -C ~/debian-rootfs -cJf ~/debian-rootfs.tar.xz .
cp ~/debian-rootfs.tar.xz /mnt/chromeos/MyFiles/Downloads/
```

Le script valide ce tarball avant toute écriture : `ID=debian` dans
`/etc/os-release`, init systemd présent, et au moins un utilisateur
UID ≥ 1000 avec un vrai shell.

## Étape B — Flags de boot USB (shell développeur ChromeOS)

Ouvrir `crosh` (`Ctrl+Alt+T`), taper `shell`, puis :

```bash
sudo crossystem dev_boot_usb=1 dev_boot_signed_only=0
crossystem dev_boot_usb dev_boot_external dev_boot_signed_only devsw_boot
```

Attendu : `dev_boot_usb=1` (ou `dev_boot_external=1`) et
`dev_boot_signed_only=0`, `devsw_boot=1`. Le script vérifie ces flags
en lecture et refuse d’écrire tant qu’ils ne sont pas prêts, sauf si
vous passez explicitement `--set-boot-flags`. Il n’active jamais le
mode développeur à votre place : rappelez-vous que l’activer efface les
données locales et exige une sauvegarde préalable.

## Étape C — Écrire la clé (sur le CM1406, shell développeur)

Extraire ce dépôt (ZIP) dans `~/Downloads`, brancher la clé USB, ouvrir
le shell développeur (`shell` dans crosh, ou VT2 `Ctrl+Alt+Refresh`
puis connexion `chronos`), puis :

```bash
cd ~/Downloads/macos-cm1406          # adapter le nom du dossier extrait

# 1) Préflight complet, AUCUNE écriture :
sudo ./install-debian-usb.sh --dry-run \
    --rootfs-tarball ~/Downloads/debian-rootfs.tar.xz \
    --write-usb /dev/sdX

# 2) Écriture réelle (remplacer /dev/sdX par VOTRE clé, vérifiée dans lsblk) :
sudo ./install-debian-usb.sh --write-usb /dev/sdX \
    --rootfs-tarball ~/Downloads/debian-rootfs.tar.xz
```

Le script va alors, dans l’ordre :

1. vérifier root, l’architecture `aarch64`, la carte `tarkin`, le
   rootfs Debian et les flags USB ;
2. vérifier la cible : transport **USB**, amovible, ≥ 8 Gio, différente
   du disque interne (`rootdev`) — sinon refus (code `6`) ;
3. vous demander de taper le chemin complet de la clé, puis
   `ERASE /dev/sdX` — toute autre réponse annule (code `4`) ;
4. vérifier les outils (`cgpt`, `futility`, `mkfs.ext4`, clés dev vboot) ;
5. lire le noyau stock depuis la partition KERN active (lecture seule),
   le re-signer (`futility vbutil_kernel --repack --flags 0`,
   cmdline `root=PARTUUID=%U/PARTNROFF=1`), le vérifier ;
6. assembler le rootfs Debian en recopiant modules du noyau stock et
   firmwares ChromeOS (lecture seule), puis créer l’image ext4 ;
7. écrire le GPT sur la clé (p1 kernel priorité 15, p2 racine), écrire
   noyau et rootfs, **relire p1 et comparer le SHA-256** + re-vérifier
   avec `futility --verify`.

Le disque interne n’est jamais écrit. La clé, elle, est entièrement
effacée : utilisez une clé dédiée/sacrificielle.

## Étape D — Démarrer Debian depuis la clé

1. Laisser la clé branchée, éteindre puis rallumer le CM1406.
2. À l’écran « OS verification is OFF », tapoter **`Ctrl+U`**
   (ou choisir « Boot from external disk ») jusqu’au démarrage externe.
3. Se connecter avec l’utilisateur créé à l’étape A, sur la console
   (`tty1`), ou en SSH une fois le réseau configuré :
   `nmcli device wifi list`, `nmcli device wifi connect <SSID> password <motdepasse>`.

Pour revenir à ChromeOS : retirer la clé et démarrer normalement
(`Ctrl+D` si l’invite le propose). Pour restaurer les flags par défaut :

```bash
sudo crossystem dev_boot_signed_only=1 dev_boot_usb=0
```

(après redémarrage ; ne le faites que si vous abandonnez le boot USB).

## Dépannage

| Symptôme | Piste |
|---|---|
| ChromeOS démarre malgré `Ctrl+U` | Flags non réglés (`crossystem dev_boot_usb dev_boot_signed_only`), clé dans un port/hub capricieux, ou clé non détectée : refaire le `--dry-run` et vérifier `lsblk` |
| Écran noir après `Ctrl+U` | Le noyau a démarré mais la console Debian ne s’affiche pas (pilote d’affichage non chargé) : essayer SSH si le réseau est configuré ; rebrancher la clé sur ChromeOS en mode développeur et monter p2 pour lire les logs (`/var/log`) |
| « invalid kernel » / retour recovery | Noyau re-signé refusé : vérifier `dev_boot_signed_only=0` et que la relecture SHA-256 du script était OK |
| Debian démarre mais pas de Wi-Fi | Firmwares/modules : vérifier que les copies depuis ChromeOS ont bien eu lieu (messages du script), puis `nmcli device status` |
| Clé refusée « interne » | C’est voulu : cible mal choisie. Relisez `lsblk -o NAME,TRAN,RM,SIZE,MODEL` — seule une ligne `usb`/`1` est acceptée |

## Tests (sans matériel)

```bash
bash scripts/test-debian-usb.sh
```

Les tests simulent une machine tarkin et vérifient les refus (cible
interne, flags, confirmation, tarball) **avant** toute écriture. Ils ne
remplacent pas un essai sur CM1406 physique.

## Sources techniques

- Projet Linux Tarkin (USB boot, noyau stock, `Ctrl+U`, refus du disque
  interne) : <https://github.com/codebutnotnerd/boot-arch-linux-on-CM1406-asus-without-using-ssh>
- Flags `crossystem` et boot externe ChromeOS :
  <https://enter-dragon.github.io/docs/chromebook/depthcharge>
- `futility vbutil_kernel --repack` (re-signature noyau, `--flags 0`) :
  documentation vboot du projet Chromium (`futility`).
