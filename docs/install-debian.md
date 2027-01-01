# Workflow Debian : ZIP → terminal → `install.sh`

## La bonne commande

`sudo apt install.sh` **ne lance pas un script**. `apt` installe des
paquets `.deb` depuis les dépôts Debian : il chercherait un paquet nommé
`install.sh`, introuvable.

La procédure correcte, depuis le terminal Linux (Crostini) de ChromeOS :

```bash
# 1. Extraire l'archive téléchargée (adapter le nom du ZIP)
unzip macos-cm1406.zip

# 2. Entrer dans le dossier extrait
cd macos-cm1406

# 3. Rendre le script exécutable (une seule fois)
chmod +x install.sh

# 4. Lancer le diagnostic — sans sudo, il ne modifie rien
./install.sh
```

## Ce que `./install.sh` fait réellement

1. Il détecte l’architecture (`aarch64`, `x86_64`…), le modèle
   d’arbre de périphériques, le nom de carte ChromeOS et le processeur.
2. Il **liste** les clés USB amovibles visibles, en lecture seule
   (via `lsblk`). Pour qu’une clé apparaisse dans Crostini, il faut
   souvent la partager à Linux depuis ChromeOS :
   *Fichiers → clic droit sur la clé → « Partager avec Linux »*.
3. Il affiche un verdict explicite.

Sur le CM1406, la sortie se termine par :

```text
VERDICT : ❌ macOS natif impossible sur cette machine.
...
AUCUN flash n'a été effectué, aucune clé n'a été effacée,
la machine n'a pas été redémarrée.
```

et le script se termine avec le code `2`.

## Ce que `./install.sh` ne fait pas — et pourquoi

Il ne **détecte pas la clé pour la flasher avec macOS**, il ne la formate
pas, il ne redémarre pas la machine. Ce n’est pas un manque de
configuration du script : c’est impossible sur ce matériel.

« Adapter macOS aux composants du PC » supposerait d’écrire, pour un
système fermé et signé par Apple :

- un chargeur de démarrage compatible avec le firmware du CM1406
  (aujourd’hui : noyau Linux + arbre de périphériques, via depthcharge) ;
- un noyau XNU capable de démarrer sur le SoC MediaTek Kompanio 540 ;
- des pilotes pour le GPU Mali-G57 avec accélération **Metal**
  (sans quoi macOS serait inutilisable, donc tout sauf « fluide »),
  le Wi-Fi, l’audio, le tactile, la caméra, la gestion d’énergie…

Aucun de ces éléments n’existe, et aucun `apt install` ne peut les
inventer : Apple ne fournit macOS que pour ses propres puces. À titre de
comparaison, le projet de recherche Snapintosh (2026), qui a fait
démarrer macOS sur un unique modèle Snapdragon, a dû émuler
l’environnement Apple dans un hyperviseur, avec un Mac hôte connecté en
permanence — et sans audio ni Bluetooth ni veille.

## Optionnel : installer des outils Linux dans Debian

Si votre objectif est d’avoir un **environnement Linux utile** dans
Crostini (pas macOS), le script propose un mode séparé et explicite :

```bash
./install.sh --install-tools
```

Il demande de taper `INSTALLER`, puis exécute :

```bash
sudo apt-get update
sudo apt-get install -y --no-install-recommends git curl htop openssh-client
```

Ceci ne concerne que l’espace utilisateur Debian de Crostini : ChromeOS
reste intact, le firmware n’est pas touché, et rien n’est préparé pour
macOS.

## Codes de sortie

| Code | Signification |
|---|---|
| `0` | Diagnostic x86_64 terminé, ou outils Linux installés |
| `2` | ARM détecté : macOS natif impossible, aucun flash |
| `3` | Architecture indéterminée : ne rien tenter |
| `4` | Confirmation requise non donnée (`--install-tools` annulé) |
| `5` | Option invalide ou prérequis manquant |

## Tests

```bash
bash scripts/test-install.sh
bash scripts/test-check-chromebook.sh
```
