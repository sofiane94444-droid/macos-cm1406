# Alternatives réalistes selon l’objectif

macOS natif sur CM1406 / Chromebook ARM64 étant impossible (voir
[`pourquoi-les-etapes-proposees-echouent.md`](pourquoi-les-etapes-proposees-echouent.md)),
voici ce qui fonctionne vraiment, selon ce que vous cherchez à faire.

## 1. Utiliser de vraies applications macOS

**La seule voie supportée : un vrai Mac.**

- **Mac Apple Silicon d’occasion/reconditionné** (p. ex. Mac mini M1/M2) :
  c’est le moyen le moins cher et le plus fiable d’avoir macOS + les apps
  (Xcode, Final Cut, Logic, apps iOS en développement/test…).
- **Le CM1406 comme terminal léger** : Chrome Remote Desktop, Jump
  Desktop, VNC ou SSH/Tailscale vers ce Mac — écran, clavier et trackpad
  du Chromebook servent d’interface, macOS tourne sur la machine Apple.
  ChromeOS reste intact, la garantie et la recovery aussi.
- **Locations de Mac en cloud** : utile pour du test ponctuel, coût
  récurrent à comparer avec l’achat d’un Mac mini reconditionné.

> Évitez les « VM macOS sur Chromebook » téléchargées toutes faites :
> outre la licence Apple (matériel Apple uniquement), émulés sur un SoC
> basse consommation pensé pour ChromeOS, ils seraient d’une lenteur
> rédhibitoire et sans garantie de démarrage.

## 2. Avoir un environnement Linux/Debian sur le CM1406

### Option sûre : Crostini

L’environnement Linux intégré à ChromeOS (« Linux (bêta) ») exécute Debian
dans une VM/conteneur géré par ChromeOS :

- aucune modification du firmware, aucune perte de la recovery ;
- `apt`, VS Code, langages et outils habituels y fonctionnent ;
- idéal pour programmer, tester, administrer — c’est le « Debian ARM64 »
  le plus simple sur cette machine, et celui qui préserve le Chromebook.

C’est l’option à choisir par défaut, en particulier sur une machine
fournie par un établissement scolaire ou un employeur.

### Option expérimentale : Linux bare-metal spécifique à la carte

Il existe des projets communautaires de démarrage Linux sur CM1406
(famille *Skywalker*, carte `google,tarkin`, SoC MT8189) : ils
réutilisent le **noyau ChromeOS d’origine** de la machine (qui contient le
bon arbre de périphériques), le re-signent avec les clés développeur, et
démarrent un système Linux ARM depuis une clé USB via le mode
développeur — **sans toucher au stockage interne** dans le principe.

Certains projets Linux récents pour cette carte annoncent des démarrages
USB réussis sur CM1406 physique (affichage, clavier, Wi-Fi, bureau) ;
leurs affirmations restent à vérifier dans leurs notes, projet par
projet. Notre adaptation **Debian** de cette méthode
([`debian-usb.md`](debian-usb.md), script `install-debian-usb.sh`)
n’a pas été exécutée sur un CM1406 physique ici : démarrage à
confirmer, console/SSH selon les pilotes chargés. C’est un terrain de
recherche pour utilisateurs avancés, pas un « Debian de bureau »
garanti du premier coup.

Si vous explorez cette piste, sur une machine **dont vous êtes
propriétaire** uniquement :

1. Sauvegardez tout ; préparez une **clé USB de recovery ChromeOS**
   officielle (via l’app « Recovery Utility ») avant de toucher au mode
   développeur.
2. Relevez le **nom de carte exact** (`board` en Recovery Mode / HWID,
   ou sortie de `scripts/check-chromebook.sh`) : la prise en charge se
   joue carte par carte, pas au nom commercial.
3. Lisez intégralement le README du projet visé et respectez ses
   garde-fous (ne pas continuer en cas d’erreurs `MISSING`/`FAILED`…).
4. Acceptez que le retour en arrière passe par la recovery ChromeOS et
   que le mode développeur efface les données locales.

## 3. Faire un Hackintosh « pour apprendre »

Ce n’est possible que dans un cadre précis, qui **exclut** le CM1406 :

- Chromebook **Intel x86_64** figurant sur la liste de support
  MrChromebox, avec **firmware UEFI Full ROM** remplaçable
  ([documentation](https://docs.mrchromebox.tech/docs/supported-devices.html)) ;
  les Chromebooks ARM, AMD récents, Celeron/Pentium et Intel de
  génération trop récente n’ont pas de voie macOS ;
- macOS Intel + OpenCore, pilotes limités au matériel documenté de la
  carte, licence Apple en tension (usage sur matériel non-Apple) ;
- risque de *brick* réel au flash du firmware complet : sauvegarde du
  firmware d’origine obligatoire, désactivation de la protection
  d’écriture matérielle selon le modèle.

Si l’objectif est le Hackintosh, il faut donc un autre Chromebook
(x86 Intel compatible) — ou un PC x86 — pas un CM1406 ARM.

## 4. « Donner à Linux un air de macOS »

Icônes, dock, thème clair/sombre… peuvent *ressembler* à macOS dans un
bureau Linux (Crostini ou bare-metal). Cela n’apporte ni les applications
macOS, ni la compatibilité iOS/Xcode, et ne doit pas être confondu avec
une installation de macOS. Utile uniquement si le besoin est esthétique.

## Tableau de décision

| Votre objectif | Voie recommandée | CM1406 concerné ? |
|---|---|---|
| Apps macOS / Xcode / test iOS | Vrai Mac (mini reconditionné) + accès distant depuis le Chromebook | Oui, comme terminal |
| Programmation Linux/Debian | Crostini (Debian intégré à ChromeOS) | Oui, option par défaut |
| Linux hors ChromeOS | Projet bare-metal spécifique à la carte `tarkin`, expérimental, SSH | Oui, avec réserves |
| Hackintosh | Chromebook Intel compatible MrChromebox (autre modèle) | **Non** |
| macOS natif sur la machine | Aucune voie disponible pour un ARM64 Chromebook | **Non** |
