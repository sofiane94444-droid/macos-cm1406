# macOS sur ASUS Chromebook CM1406 — verdict : impossible en natif

> **❌ Ne flashez rien sur le CM1406 dans l’espoir d’y installer macOS.**
> Les étapes « télécharger macOS ARM → flasher avec balenaEtcher → démarrer
> sur la clé USB avec `Esc` + `F3` » ne peuvent pas fonctionner sur ce
> matériel, ni sur un Chromebook ARM64 générique. Ce dépôt explique
> pourquoi, corrige chaque étape, et propose des alternatives réalistes —
> sans aucune modification du Chromebook.

## Le matériel concerné

L’ASUS Chromebook CM14 (CM1406) est un Chromebook **ARM64** :

- processeur **MediaTek Kompanio 540 (MT8189)** : 2 × Cortex-A78 + 6 × Cortex-A55 ;
- GPU **ARM Mali-G57 MC2** ;
- 4 ou 8 Go de RAM LPDDR5X soudée, stockage **eMMC** (64–256 Go) ;
- Wi-Fi 6E/7 + Bluetooth 5.4.

C’est ce que documente la fiche technique ASUS du CM1406
([source](https://www.asus.com/laptops/for-home/chromebook/asus-chromebook-cm14-cm1406/techspec/)),
corroborée par les tests du modèle (MT8189 / Kompanio 540, Mali-G57).

Conséquence immédiate : pas de processeur Intel/AMD x86_64, pas de firmware
UEFI x86 remplaçable, pas de NVMe standard — et donc **aucune des voies
connues vers macOS** (Hackintosh Intel/OpenCore ou restauration Apple
Silicon) ne s’applique.

## Pourquoi les étapes proposées échouent (résumé)

| # | Étape proposée | Réalité sur CM1406 / Chromebook ARM64 |
|---|---|---|
| 1 | « Mode développeur + UEFI activé » | Le mode développeur ChromeOS désactive la vérification au démarrage, mais **n’active aucun UEFI**. Sur ARM, le firmware d’origine est coreboot + payload *depthcharge* (chargeur Linux/ChromeOS, pilote par l’arbre de périphériques), pas un firmware UEFI générique. |
| 2 | « Télécharger macOS ARM (Monterey/Ventura…) » | Apple ne publie **aucune image ARM générique** installable sur du matériel tiers. Les images Apple Silicon (IPSW) sont signées, liées à des modèles de Mac précis, et se restaurent en mode DFU depuis un autre Mac via Apple Configurator sur un Mac *cible*. Les installeurs Monterey/Ventura Intel ne tournent que sur Mac Intel (ou Hackintosh x86). |
| 3 | « Flasher avec balenaEtcher » | Une clé d’installation macOS n’est pas une image disque brute : elle se fabrique **sur macOS** (`createinstallmedia`) avec une disposition de partitions et un chargeur attendus par le firmware d’un Mac. Écrire un `.dmg`/`.iso` octet par octet ne produit pas un média bootable par depthcharge, et macOS ne sait de toute façon pas démarrer sur ce matériel. |
| 4 | « `Esc` + `F3` pour le menu de démarrage » | `Esc` + Refresh (`F3`) + Power, c’est le **Recovery Mode ChromeOS**, pas un menu de boot UEFI. En mode développeur, le démarrage USB se fait par `Ctrl+U` (si `dev_boot_usb=1`) et n’accepte que des noyaux Linux compatibles avec l’arbre de périphériques de la machine — jamais un noyau XNU macOS. |
| 5 | « Installer les pilotes Wi-Fi, son… » | Il n’existe **aucun pilote macOS** pour le SoC MT8189, le Mali-G57, l’audio, le tactile ni le Wi-Fi de cette machine. macOS ne charge pas de pilotes Linux, et Apple ne fournit de drivers que pour son propre matériel. |
| — | Idem « depuis Debian ARM64 » | L’OS hôte ne change rien à la chaîne de démarrage. Si Debian tourne via Crostini, c’est un conteneur/VM *dans* ChromeOS ; s’il tourne en bare-metal expérimental, c’est un noyau Linux + DTB de la carte, pas une rampe de lancement macOS. |

Le détail point par point est dans
[`docs/pourquoi-les-etapes-proposees-echouent.md`](docs/pourquoi-les-etapes-proposees-echouent.md).

### Et Snapintosh (2026) ?

En fin d’année 2026, un projet de recherche expérimental (*Snapintosh*) a
montré macOS 27 démarrant sur **un seul** modèle Snapdragon X2 Elite
(ASUS Zenbook A16), avec un Mac hôte connecté en permanence, sans audio,
sans Bluetooth, sans veille, et sans installateur. C’est une preuve de
concept hyperviseur EL2, pas un portage vers les SoC MediaTek/Rockchip des
Chromebook ARM64
([source](https://onarm.net/guides/arm-hackintosh-snapintosh)).
Cela ne rend pas le CM1406 compatible — cela illustre plutôt l’ampleur du
travail qu’exigerait un tel portage (device tree Apple émulé, SPTM/TXM,
pages 16 Kio, pilotes sur mesure…).

### Licence

La licence macOS limite l’installation et l’exécution à du matériel de
marque Apple (« for use on Apple-branded Systems »,
[SLA Apple](https://www.apple.com/legal/sla/docs/macOS27.pdf)). Les « ISO
macOS ARM universelles » vendues ou distribuées hors Apple sont des
recompilations non officielles, sans support ni garantie — à éviter.

## Ce qui peut réellement fonctionner

Voir [`docs/alternatives.md`](docs/alternatives.md). En résumé :

1. **Vrai macOS = vrai Mac.** Mac mini (Apple Silicon) à distance ou en
   local, et le CM1406 comme terminal (Chrome Remote Desktop, Jump
   Desktop, VNC/SSH…). C’est la seule voie supportée pour macOS.
2. **Linux/Debian sur le CM1406 = Crostini** (l’environnement Linux de
   ChromeOS) : sûr, réversible, sans toucher au firmware.
3. **Linux bare-metal sur CM1406 = expérimental** : il existe des projets
   de boot Linux ARM spécifiques à la carte (*tarkin*, famille Skywalker,
   MT8189) qui réutilisent le noyau ChromeOS d’origine — accès SSH
   seulement, écran non géré, boot physique non confirmé par leurs auteurs
   au moment de l’écriture. À ne tenter que sur une machine dont vous êtes
   propriétaire, avec sauvegarde et clé de recovery ChromeOS sous la main.
4. **Hackintosh Chromebook** : uniquement sur certains Chromebooks
   **Intel** (générations anciennes) avec firmware UEFI de remplacement
   MrChromebox — projet x86_64 uniquement, ARM explicitement non supporté
   ([doc MrChromebox](https://docs.mrchromebox.tech/docs/supported-devices.html)).
   Le CM1406 n’en fait pas partie.

## Vérifier votre machine (lecture seule)

[`scripts/check-chromebook.sh`](scripts/check-chromebook.sh) inspecte
l’architecture, le modèle d’arbre de périphériques et le nom de carte, puis
affiche un verdict. Il ne télécharge rien, n’écrit rien, ne flashe rien :

```bash
bash scripts/check-chromebook.sh
```

Codes de sortie : `0` = x86_64 détecté (éligibilité Hackintosh *à vérifier*
carte par carte), `2` = ARM détecté (macOS natif impossible),
`3` = indéterminé (ne rien tenter).

Tests des règles de décision :

```bash
bash scripts/test-check-chromebook.sh
```

## Workflow Debian : ZIP → terminal → `./install.sh`

Attention : `sudo apt install.sh` ne lance **pas** un script (`apt`
installe des paquets `.deb`). La procédure correcte est :

```bash
unzip macos-cm1406.zip
cd macos-cm1406
chmod +x install.sh
./install.sh                # diagnostic sans sudo, aucun flash
./install.sh --install-tools # optionnel : outils Linux dans Crostini/Debian
./install.sh --remote-mac    # lancer macOS sur un vrai Mac, à distance
./install.sh --flash-macos   # refusé explicitement (explique pourquoi)
```

[`install.sh`](install.sh) détecte le modèle, l’architecture et les clés
USB visibles **en lecture seule**, puis affiche le verdict. Sur le
CM1406 (ARM64), il s’arrête volontairement avec le code `2` :
**il ne flashe pas macOS, n’efface aucune clé et ne redémarre pas la
machine**, parce qu’adapter macOS au Kompanio 540/Mali-G57 est
techniquement impossible sans écrire un système d’exploitation entier
(noyau, chargeur de démarrage, pilotes Metal/Wi-Fi/audio Apple).
Le détail du workflow est dans
[`docs/install-debian.md`](docs/install-debian.md).

Tests du script d’installation :

```bash
bash scripts/test-install.sh
```

## « Flash via le script, ou une autre méthode ? »

Aucune méthode locale ne lance macOS sur ce modèle — ni le flash USB,
ni OpenCore (Intel x86_64 uniquement), ni Snapintosh (un seul modèle
Snapdragon, Mac hôte requis), ni une VM macOS ARM (recherche sur
serveur validé, pas sur CM1406/Crostini). La seule méthode
fonctionnelle pour *utiliser* macOS depuis le CM1406 est de le lancer
sur un vrai Mac et d’y accéder à distance (`./install.sh --remote-mac`).
L’analyse méthode par méthode est dans
[`docs/methodes-etudiees.md`](docs/methodes-etudiees.md).

## Debian sur clé USB, démarré en mode développeur

La voie locale réaliste pour ce matériel n’est pas macOS mais **Debian
ARM64 sur USB**, démarré en disque externe (`Ctrl+U`) : une image
Debian générique ne suffit pas — il faut réutiliser le **noyau ChromeOS
stock** de la carte `tarkin`, le re-signer (futility, clés dev,
`root=PARTUUID=%U/PARTNROFF=1`) et l’associer à un rootfs Debian ARM64
sur la partition 2. C’est ce que fait
[`install-debian-usb.sh`](install-debian-usb.sh) (dry-run par défaut,
double confirmation, refus du disque interne, vérification SHA-256 du
noyau relu) :

```bash
# Préparer le rootfs dans Crostini, puis, dans le shell développeur ChromeOS :
sudo ./install-debian-usb.sh --dry-run \
    --rootfs-tarball ~/Downloads/debian-rootfs.tar.xz --write-usb /dev/sdX
sudo ./install-debian-usb.sh --write-usb /dev/sdX \
    --rootfs-tarball ~/Downloads/debian-rootfs.tar.xz
# Redémarrer, clé branchée, écran « OS verification is OFF » : Ctrl+U
```

Procédure complète (rootfs mmdebstrap, flags `crossystem`, démarrage,
dépannage) : [`docs/debian-usb.md`](docs/debian-usb.md).
**Expérimental** : adaptation Debian non exécutée sur CM1406 physique
ici ; le principe est celui des projets Linux Tarkin existants.

## Avertissements

- **Sauvegarde** : activer le mode développeur efface déjà les données
  locales. Toute manipulation firmware peut rendre la machine
  irrécupérable sans matériel adapté.
- **Machine gérée (école/entreprise)** : si le CM1406 a été fourni par un
  établissement (p. ex. Région Île-de-France), il peut être enrôlé en
  entreprise/école. Ne modifiez pas un appareil qui ne vous appartient pas,
  et vérifiez les conditions de prêt avant tout essai Linux bare-metal.
- **Ni « UEFI » ni boot USB générique** sur ARM ChromeOS : ne suivez pas de
  tutoriel x86 (MrChromebox, OpenCore, Rufus…) sur cette machine.

## Contenu du dépôt

| Fichier | Rôle |
|---|---|
| `README.md` | Verdict et résumé (ce fichier) |
| `install.sh` | Point d’entrée Debian : détection modèle/USB, verdict, refus explicite du flash macOS ; `--install-tools` pour des outils Linux Crostini |
| `install-debian-usb.sh` | Écriture d’une clé USB Debian ARM64 bootable (noyau stock re-signé + rootfs Debian), démarrage externe `Ctrl+U` ; dry-run par défaut, refus du disque interne |
| `docs/install-debian.md` | Workflow ZIP → terminal → `./install.sh` (et pourquoi pas `sudo apt install.sh`) |
| `docs/methodes-etudiees.md` | Flash, OpenCore, Snapintosh, VM ARM, émulation, portage : pourquoi aucune méthode locale ne démarre macOS ici, et la méthode distante |
| `docs/debian-usb.md` | Debian ARM64 sur clé USB démarrée en mode développeur (`Ctrl+U`) : rootfs, flags, écriture vérifiée, dépannage |
| `docs/pourquoi-les-etapes-proposees-echouent.md` | Correction détaillée, étape par étape, des instructions initiales |
| `docs/alternatives.md` | Alternatives réalistes (vrai Mac à distance, Crostini, Linux ARM expérimental) |
| `scripts/check-chromebook.sh` | Diagnostic lecture seule + verdict de compatibilité |
| `scripts/test-check-chromebook.sh` | Tests automatisés du diagnostic |
| `scripts/test-install.sh` | Tests automatisés de `install.sh` (aucun apt réel) |
| `scripts/test-debian-usb.sh` | Tests des refus de sécurité de `install-debian-usb.sh` (aucune écriture réelle) |
