# « Flash via le script, ou trouve une autre méthode » — méthodes étudiées

Réponse courte : **il n’existe aucune autre méthode locale pour lancer
macOS sur un CM1406.** Le flash par script n’est pas implémenté dans
`install.sh` (`./install.sh --flash-macos` est explicitement refusé,
code `2`), parce qu’il ne lancerait rien : il effacerait la clé, puis la
machine refuserait de démarrer dessus — avec un risque de détruire le
stockage interne si le mauvais périphérique était choisi.

Ce document passe en revue chaque méthode envisageable, ce qu’elle exige
réellement, et où elle s’arrête sur ce modèle
(MediaTek Kompanio 540 / MT8189, GPU Mali-G57, carte `google,tarkin`,
firmware coreboot/depthcharge d’origine).

| Méthode | Ce qu’elle exige | Sur CM1406 | Verdict |
|---|---|---|---|
| Flasher une clé macOS (Etcher, `dd`…) | Un chargeur qui démarre XNU + l’arbre Apple depuis USB | depthcharge attend un noyau **Linux** re-signé en mode développeur, avec le DTB MT8189 ; aucun pilote macOS/Metal pour le Mali-G57 | ❌ Clé effacée, aucun boot |
| Hackintosh Intel / OpenCore + MrChromebox | Chromebook **Intel x86_64** dont la carte est supportée, firmware UEFI Full ROM | CM1406 = ARM64, pas de firmware MrChromebox (x86_64 uniquement) | ❌ Impossible |
| Snapintosh (recherche 2026) | **Un seul** modèle : ASUS Zenbook A16 Snapdragon X2 Elite, Mac hôte macOS 27 connecté en USB-C à **chaque** démarrage, pilotes Adreno écrits pour cette carte, IPSW J700 | SoC, GPU, carte et firmware totalement différents ; pas de portage MediaTek | ❌ Non transposable |
| VM macOS sur hôte ARM Linux (QEMU/KVM, machine `vmapple`) | Serveur ARM bare-metal validé par le projet, KVM fonctionnel, hôte Ubuntu ARM64, firmware/image Apple à fournir depuis un Mac, pas de bureau Aqua terminé ni de performance utile revendiquée | Crostini n’est pas un hôte bare-metal validé ; RAM partagée avec ChromeOS ; GPU Mali non paravirtualisé pour macOS | ❌ Recherche, pas une méthode sur CM1406 |
| Émulation complète (QEMU TCG, x86 ou Apple Silicon émulé) | Émuler tout un SoC Apple | Des dizaines de fois plus lent que le natif ; licence Apple contraire | ❌ Inutilisable et non conforme |
| Portage XNU sur MT8189 (payload depthcharge sur mesure) | Années de travail : chargeur sur mesure, pilotes GIC/timer/eMMC/audio/Wi-Fi, et surtout un pilote **Metal** pour Mali-G57, qui n’existe pas | Aucun boot macOS démontré publiquement sur cette plateforme ; le GPU est le facteur limitant identifié par les projets de recherche | ❌ Recherche pluriannuelle, pas un script |
| Linux depuis une clé USB (projets Tarkin) | Mode développeur, noyau ChromeOS **stock** re-signé (il contient le bon DTB), rootfs Linux, démarrage `Ctrl+U` | Des projets Linux-ARM spécifiques à cette carte existent (statut expérimental variable) — mais ils démarrent **Linux**, jamais macOS | ⚠️ Utile pour Linux, pas pour macOS |
| **macOS lancé à distance** | Un vrai Mac Apple Silicon (partage d’écran/SSH), CM1406 comme terminal | macOS tourne et s’accélère sur le Mac ; l’écran du CM1406 l’affiche (`./install.sh --remote-mac`) | ✅ **Seule méthode fonctionnelle** |

## Pourquoi le flash ne lancerait rien, en une chaîne

```text
Clé flashée avec une image macOS
        │
        ▼
Firmware CM1406 (coreboot + depthcharge, mode développeur)
attend : noyau Linux signé « developer » + DTB MT8189 (partitions cgpt)
        │
        ▼
Reçoit : noyau XNU Apple + device tree Apple + expectations
         (SPTM/TXM, pages 16 Kio, GPU AGX…)
        │
        ▼
Résultat : refus de démarrage / écran d'erreur.
Et même si XNU démarrait : aucun pilote Mali-G57/Metal,
Wi-Fi, audio, tactile → machine inutilisable, pas « fluide ».
```

Le point clé : les projets qui **réussissent** à démarrer quelque chose
depuis une clé USB sur CM1406 (Linux) y parviennent parce qu’ils
réutilisent le **noyau ChromeOS d’origine**, qui connaît déjà le
matériel. macOS n’a, lui, aucune connaissance du MT8189.

## La seule « autre méthode » qui fonctionne

Lancer macOS **sur un vrai Mac** et l’utiliser depuis le CM1406 :

```bash
./install.sh --remote-mac   # affiche la procédure, ne modifie rien
```

1. Sur le Mac : activer le partage d’écran et/ou SSH (mot de passe fort).
2. Réseau privé commun ou VPN personnel (ex. Tailscale) — ne jamais
   exposer VNC/SSH directement sur Internet.
3. Depuis le CM1406 : Chrome Remote Desktop, Jump Desktop, client VNC
   ou SSH.

La fluidité vient alors du SoC Apple du Mac, seul matériel pour lequel
macOS — et son accélération Metal — est écrit.

## Sources

- Snapintosh : un seul modèle Snapdragon X2 Elite, Mac hôte requis à
  chaque démarrage : <https://github.com/Snapintosh/Snapintosh>
- VM macOS ARM de recherche (QEMU/KVM) : hôte validé unique, bureau non
  terminé, aucune performance utile revendiquée :
  <https://github.com/coffee-the-dev/apple-silicon-anyos-project>
- MrChromebox : Intel/AMD x86_64 uniquement, ARM non supporté :
  <https://docs.mrchromebox.tech/docs/supported-devices.html>
- Démarrage USB ChromeOS (`Ctrl+U`, noyaux signés) :
  <https://enter-dragon.github.io/docs/chromebook/depthcharge>
