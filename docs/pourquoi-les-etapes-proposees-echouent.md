# Pourquoi les étapes proposées échouent — correction point par point

Les instructions d’origine (identiques pour le CM1406 et pour « Debian
ARM64 ») étaient :

1. Mode développeur + UEFI activé, télécharger « la dernière version de
   macOS compatible ARM (Monterey ou Ventura) » ;
2. Créer une clé bootable avec balenaEtcher ;
3. Démarrer sur la clé via `Esc` + `F3`, suivre l’installateur ;
4. Configurer macOS et « installer les pilotes ».

Voici, pour chaque étape, ce qui se passerait réellement sur un ASUS
Chromebook CM1406 (MediaTek Kompanio 540 / MT8189, GPU Mali-G57, eMMC)
ou sur tout Chromebook ARM64 (MediaTek, Rockchip, Qualcomm), et pourquoi
l’approche x86 habituelle ne s’y transpose pas.

## 1. « Mode développeur et UEFI activé »

**Mode développeur ChromeOS ≠ UEFI.**

- Le mode développeur (`Ctrl+D` en Recovery Mode) désactive la
  **vérification d’intégrité** du firmware et du système, efface les
  comptes locaux au premier passage, et autorise l’amorçage de noyaux non
  signés par Google (`dev_boot_signed_only=0`), le shell `crosh`, etc.
- Il ne transforme pas le firmware en UEFI. Sur les Chromebook ARM, le
  firmware d’origine est **coreboot** (initialisation du SoC) + le payload
  **depthcharge** (dérivé de U-Boot) qui charge le noyau ChromeOS/Linux
  accompagné de **son arbre de périphériques (DTB)** propre à la carte,
  depuis des partitions au format `cgpt` du disque interne ou d’un média
  USB au format attendu.
- Il n’existe donc **aucun réglage « UEFI activé »** à cocher sur un
  CM1406 d’origine. Le firmware UEFI remplaçable (payload edk2 du projet
  MrChromebox) n’existe **que pour les Chromebook Intel/AMD x86_64** :
  la documentation MrChromebox indique explicitement que les appareils
  ARM (MediaTek, Rockchip, Qualcomm, NVIDIA…) ne sont pas supportés
  ([supported devices](https://docs.mrchromebox.tech/docs/supported-devices.html),
  [known issues](https://docs.mrchromebox.tech/docs/known-issues.html)).

> Conséquence : sans firmware UEFI x86, pas d’OpenCore ; sans OpenCore,
> pas de voie Hackintosh. Et pour Apple Silicon, OpenCore n’est de toute
> façon pas le mécanisme de démarrage (voir §2).

## 2. « Télécharger macOS ARM (Monterey/Ventura) »

**Apple ne fournit pas d’image disque ARM universelle.**

- **Apple Silicon (M1…)** : la restauration se fait avec un fichier
  **IPSW signé**, spécifique à un modèle de Mac, poussé depuis un *autre*
  Mac avec Apple Configurator pendant que le Mac cible est en **mode DFU**.
  Le firmware du Mac cible (iBoot) vérifie la signature et l’identité du
  matériel ; le système démarre ensuite via la chaîne de confiance Apple
  (SPTM/TXM, device tree Apple, pages mémoire 16 Kio…). Un IPSW ne se
  « flashe » pas sur une clé pour démarrer sur autre chose.
- **Intel (Monterey 12, Ventura 13, Sonoma 14…)** : l’installateur est une
  application macOS (« Install macOS … ») destinée à un Mac Intel, ou à un
  Hackintosh x86 au moyen d’OpenCore qui mime un Mac (SMBIOS, ACPI
  patché, kexts). Sur un SoC ARM MediaTek, un noyau x86_64 ne s’exécute
  pas, point. Et le noyau ARM64 d’Apple n’est pas un noyau ARM64
  « générique » : il attend l’environnement matériel Apple.
- Les fichiers présentés comme « macOS Monterey/Ventura ARM ISO » sur des
  sites tiers sont des **recompilations non officielles** : provenance
  invérifiable, risque de malware, et aucun support du matériel cible.

Ajoutons la licence : le SLA macOS réserve le logiciel aux systèmes de
marque Apple
([SLA](https://www.apple.com/legal/sla/docs/macOS27.pdf)).

## 3. « Créer une clé USB bootable avec balenaEtcher »

**Une clé d’installation macOS n’est pas une image à écrire telle quelle.**

- Sur un vrai Mac Intel, la clé se fabrique *sous macOS* avec
  `createinstallmedia`, qui formate la clé (HFS+/APFS) et y dépose
  l’installateur dans la disposition attendue par le firmware Apple.
- balenaEtcher se contente d’écrire une image brute secteur par secteur :
  parfait pour la plupart des ISO Linux/Windows, inopérant ici. Même en
  supposant une image correctement écrite, le chargeur depthcharge du
  CM1406 chercherait un noyau Linux + DTB au format ChromeOS
  (partition noyau signée ou re-signée en mode développeur), pas un
  noyau XNU + device tree Apple.
- Sur Apple Silicon, il n’existe même pas de notion de « clé
  d’installation bootable » comparable : le Mac démarre sur son volume
  interne et sur l’environnement de recovery d’Apple.

## 4. « Redémarrer avec Esc + F3 et choisir la clé USB »

**`Esc` + `F3` n’est pas un menu de démarrage.**

- `Esc` + Refresh (la touche F3/Refresh des claviers Chromebook) +
  Power ouvre le **Recovery Mode** ChromeOS : il sert à réparer/réinstaller
  ChromeOS depuis une clé de recovery signée par Google, ou à passer en
  mode développeur (`Ctrl+D`). On n’y « sélectionne » pas un système
  d’exploitation.
- En mode développeur, les raccourcis réels sont : `Ctrl+D` = disque
  interne, `Ctrl+U` = média amovible (si `dev_boot_usb=1`), `Ctrl+L` =
  payload legacy (x86 uniquement, inexistant comme chemin universel sur
  ARM). Aucun ne lance un installeur macOS.
- Il n’y a donc pas d’écran d’installation macOS qui puisse apparaître :
  au mieux, la machine refuse le média (« invalid kernel » / écran
  d’erreur de vérification) ; au pire, si l’on a commencé à bricoler les
  partitions internes, on perd la possibilité de recovery simple.

## 5. « Configurer et installer les pilotes (Wi-Fi, son…) »

**Il n’y a pas de pilotes macOS pour ce matériel — et on ne « les
installe » pas comme sous Linux.**

- macOS charge des extensions noyau (kexts / driverkits) conçues pour
  les périphériques Apple ou pour le matériel PC précis d’un Hackintosh
  Intel documenté. Il n’existe aucun pilote macOS pour le SoC MT8189,
  le GPU Mali-G57, le codec audio, le contrôleur tactile, le Wi-Fi
  MediaTek ou le contrôleur d’eMMC de cette machine.
- « Installer le pilote Linux » sous macOS n’a aucun sens : les piles
  noyau (XNU/IO Kit vs Linux/DT) sont incompatibles.
- Porter macOS sur une nouvelle puce ARM = écrire un BSP complet
  (démarrage, MMU/pages équivalentes, interruptions, GPU/Metal, audio,
  réseau, gestion d’énergie) pour un système fermé — c’est du travail de
  recherche, pas une étape d’installation. À titre d’ordre de grandeur,
  le projet expérimental Snapintosh (2026) a eu besoin d’un hyperviseur
  EL2 émulant l’environnement Apple pour faire démarrer macOS 27 sur un
  unique modèle Snapdragon X2 Elite, Mac hôte attaché en permanence,
  sans audio/Bluetooth/veille ni affichage externe, et sans
  installateur ([présentation](https://onarm.net/guides/arm-hackintosh-snapintosh)).
  Rien de transposable tel quel au Kompanio 540/Mali-G57.

## 6. « Et pour les Chromebook sous Debian ARM64, c’est pareil ? »

Oui — l’OS hôte ne change rien à la chaîne de démarrage :

- **Debian via Crostini** : c’est une VM/conteneur géré par ChromeOS
  (noyau ChromeOS hôte, pas de contrôle du firmware). On peut y installer
  des logiciels Linux, pas changer le chargeur de démarrage de la
  machine, et encore moins y « déposer » macOS.
- **Debian/Linux bare-metal** : là où un boot Linux hors ChromeOS existe
  sur ARM, il passe par le noyau ChromeOS d’origine re-signé en mode
  développeur (avec le DTB de la carte) ou par un noyau Linux spécifique
  à la carte. C’est précisément parce que ces projets embarquent le bon
  DTB qu’ils démarrent — macOS, lui, ignore les DTB Linux et exige
  l’environnement Apple.
- Dans les deux cas, la conclusion est la même : **ARM64 Chromebook ⇒
  pas de macOS natif**, quelle que soit la distribution Linux présente.

## Sources

- ASUS CM1406 — caractéristiques (Kompanio 540, Mali-G57) :
  <https://www.asus.com/laptops/for-home/chromebook/asus-chromebook-cm14-cm1406/techspec/>
- MrChromebox — appareils supportés (Intel/AMD x86_64 uniquement) :
  <https://docs.mrchromebox.tech/docs/supported-devices.html>
- MrChromebox — problèmes connus (ARM non supporté) :
  <https://docs.mrchromebox.tech/docs/known-issues.html>
- SLA macOS (usage limité au matériel Apple) :
  <https://www.apple.com/legal/sla/docs/macOS27.pdf>
- Snapintosh — preuve de concept ARM limitée à un modèle Snapdragon,
  Mac hôte requis :
  <https://onarm.net/guides/arm-hackintosh-snapintosh>
- Depthcharge / Recovery Mode (`Esc`+Refresh+Power, `Ctrl+D`/`Ctrl+U`) :
  <https://enter-dragon.github.io/docs/chromebook/depthcharge>
