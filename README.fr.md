<p align="center"><img src="docs/icon.png" width="128" alt="Icône de Platine"></p>

<h1 align="center">Platine</h1>

<p align="center">
Votre musique dans l'encoche, sur le bureau et sur l'écran verrouillé du Mac.<br>
Gratuit, open source, sans compte ni pistage.
</p>

<p align="center"><a href="README.md">English</a> · <b>Français</b> · <a href="README.es.md">Español</a></p>

<p align="center"><img src="docs/appareils.gif" width="480" alt="Les lecteurs de Platine en mouvement : platine, cassette, radio, CD, magnétophone, juke-box…"></p>

<p align="center"><a href="https://github.com/TEK-nologies/platine/releases/latest/download/Platine.zip"><b>Télécharger pour Mac</b></a> · ou dans le Terminal :</p>

```bash
curl -fsSL https://raw.githubusercontent.com/TEK-nologies/platine/main/install.sh | bash
```

<p align="center"><a href="https://ko-fi.com/teknologie"><img src="https://img.shields.io/badge/Ko--fi-offer%20a%20disc-FF8C32?logo=kofi&logoColor=white" alt="Ko-fi"></a></p>

<p align="center">
macOS 14.2 ou plus · Apple Silicon et Intel · Spotify, Musique et vidéos YouTube du navigateur
</p>

---

> **Projet indépendant.** Platine est une app écrite de zéro en Swift. Elle n'est ni affiliée à Needle, ni à Apple,
> ni à Spotify, et ne contient aucun code, aucune image ni aucune ressource d'une autre application.
> L'idée d'afficher la musique dans l'encoche existe dans beaucoup d'apps (voir [Inspirations](#inspirations)) ;
> le fonctionnement de Platine est expliqué ci-dessous, fichier par fichier.

## Ce que fait Platine

| | |
|---|---|
| **L'île** | Une île dans l'encoche (ou en haut de l'écran sur un Mac sans encoche). Elle s'ouvre au survol avec des ressorts : pochette, titre, barre de progression réglable, commandes, ligne de paroles. Onglets : Agenda (un clic ouvre l'événement), Météo, Minuteur et chronomètre (le minuteur peut arrêter la musique à la fin), Étagère (glisser des fichiers, AirDrop), Miroir, Système. Aperçu à chaque nouveau morceau, volume et charge. |
| **La platine** | Sur le bureau, un tourne-disque à courroie dessiné en Core Animation : poulie du moteur, plateau qui prend sa vitesse et ralentit, bras à contrepoids qui avance avec le morceau, lève-bras amorti, son du diamant qui se pose. À la souris : faire tourner le disque pour avancer/reculer, poser le bras pour aller à un moment, lever le lève-bras pour mettre en pause, 33/45 tours. |
| **Les autres appareils** | Neuf lecteurs en plus de la platine (cassette, radio, CD, baladeur CD, magnétophone à bandes, juke-box, MiniDisc, baladeur à molette, clé MP3), en quatre finitions sobres : noir, graphite, argent, blanc. La couleur vient de la pochette. |
| **Les ambiances** | Un appareil, une finition et un fond d'écran par mode de concentration (Réglages Système › Concentration › Filtres › Platine). |
| **Les paroles** | Synchronisées (LRCLIB), en 5 styles dont un karaoké mot à mot. Sur le bureau elles s'effacent à l'approche de la souris pour ne jamais gêner. |
| **La Scène** | Les paroles en plein écran (⌃⌥L) sur la pochette floutée qui dérive : défilement façon Musique (cliquez une ligne pour y aller), constellations où tout le morceau devient une carte du ciel, ou karaoké géant qui bat au rythme. |
| **Écran verrouillé** | Un vinyle qui tourne et les paroles, placés entre l'heure et le mot de passe de macOS, sans doubler le lecteur d'Apple (expérimental). |
| **Face Unlock** | Déverrouillage par la webcam, avec anneau façon Face ID, enregistrement guidé et contrôle anti-photo (expérimental, voir [Sécurité](#sécurité)). |
| **Avec macOS** | Actions dans l'app Raccourcis, Siri et Spotlight (« Qu'est-ce qui passe ? », lecture/pause, suivant, minuterie de sommeil) ; raccourcis clavier ⌃⌥P (île) et ⌃⌥Espace (lecture/pause) ; carte « J'écoute » partagée avec le menu de partage d'Apple (Messages, AirDrop…) ; décalage des paroles mémorisé pour chaque morceau, et calé automatiquement sur la voix à la première écoute ; `now-playing.json` mis à jour en direct pour vos scripts (tmux, SketchyBar…). |
| **Et aussi** | Beat Glow (contour de l'écran au rythme), sons du clavier, journal d'écoute, liens `platine://` pour Raycast/Alfred. |

<p align="center">
<img src="docs/appareils.png" width="860" alt="Les lecteurs de Platine">
</p>

<p align="center">
<img src="docs/bienvenue.png" width="420" alt="Assistant de bienvenue">
<img src="docs/autorisations.png" width="420" alt="Autorisations">
</p>

## Installer

### En une ligne (recommandé)

```bash
curl -fsSL https://raw.githubusercontent.com/TEK-nologies/platine/main/install.sh | bash
```

Le script télécharge la dernière version, vérifie son empreinte SHA-256, copie **Platine.app** dans Applications et
l'ouvre. Le fichier arrive par `curl` et non par un navigateur : macOS n'affiche donc aucun avertissement « app
téléchargée ». Le script est court : [lisez-le](install.sh) avant de le lancer.

### À la main

1. Téléchargez `Platine.zip` dans les [Releases](../../releases), décompressez-le et glissez **Platine.app** dans **Applications**.
2. Premier lancement : l'app n'est pas notarisée par Apple (projet gratuit, sans compte développeur payant), macOS
   affiche donc un avertissement. Ouvrez **Réglages Système › Confidentialité et sécurité** puis **Ouvrir quand même**,
   ou lancez `xattr -dr com.apple.quarantine /Applications/Platine.app`.
3. L'assistant de bienvenue détecte votre Mac (encoche ou non, caméra, lecteurs installés) et vous guide pour les autorisations.

### Compiler soi-même

Prérequis : Xcode et [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
git clone https://github.com/Ethan187-afk/platine.git && cd platine
./build.sh
cp -R Platine.app /Applications/ && open /Applications/Platine.app
```

`build.sh` produit un binaire universel (Apple Silicon + Intel). S'il trouve un certificat « Apple Development »
dans votre trousseau, il signe avec : macOS garde alors les autorisations d'une version à l'autre.
Sinon il signe « ad hoc » et il faudra redonner l'autorisation Accessibilité après chaque mise à jour.

Tests : `xcodebuild -project Platine.xcodeproj -scheme Platine -derivedDataPath build test`

## Soutenir

Platine est gratuite et open source, et le restera. Si elle vous plaît : une étoile sur le dépôt, un mot à un ami, ou une
[issue](../../issues) avec un défaut ou une idée. **Réglages › Soutenir Platine** propose les mêmes liens dans l'app
(et de quoi laisser un pourboire sur [Ko-fi](https://ko-fi.com/teknologie)).

## Comparaison

Face à [Boring Notch](https://github.com/TheBoredTeam/boring.notch), l'appli d'encoche gratuite la plus populaire
(vérifié sur sa page GitHub et son README, décembre 2026). Nous ne listons que ce que nous avons pu vérifier ; si quelque
chose est dépassé, ouvrez une [issue](../../issues).

| | Platine | Boring Notch |
|---|---|---|
| Prix, compte, pistage | Gratuite, sans compte, sans pistage | Gratuite, sans compte |
| Licence | MIT | GPL-3.0 |
| Musique dans l'encoche, agenda, étagère + AirDrop, miroir | Oui | Oui |
| Musique **sur le bureau** (10 appareils originaux, 4 finitions) | Oui | Absent de sa liste de fonctions |
| Paroles synchronisées (5 styles, karaoké mot à mot, calage auto) | Oui | Absent de sa liste de fonctions |
| Musique sur l'**écran verrouillé** | Oui (expérimental) | Indiqué « prévu » |
| Météo, minuteur et chronomètre dans l'île | Oui | Météo indiquée « prévue » |
| Face Unlock avec la webcam | Oui (expérimental) | Non |
| Langues | Anglais, français, espagnol | Traductions communautaires (Crowdin) |
| Ce qui part sur le réseau | Détaillé dans [Confidentialité](#vie-privée) | Voir son dépôt |

**Là où les autres sont devant :** Boring Notch a beaucoup plus d'utilisateurs et de contributeurs (environ 11 000 étoiles,
contre un projet tout neuf ici), plus d'historique et un installeur soigné. Platine est jeune et n'est pas notarisée par
Apple. Notre argument honnête n'est pas « la meilleure » mais « celle qui met votre musique partout sur le Mac, sans rien
cacher » : le code, les requêtes réseau et les limites de sécurité sont écrits sur cette page.

## Autorisations

Platine ne demande que ce que vous utilisez. Tout se gère dans **Réglages › Autorisations** : chaque bouton fait
apparaître la demande de macOS, ou ouvre directement le bon volet de Réglages Système si vous aviez refusé.
Platine revient tout seul au premier plan dès que l'autorisation est donnée.

| Autorisation | Pour quoi faire |
|---|---|
| Automatisation (Spotify, Musique) | Lire le morceau en cours et commander la lecture |
| Enregistrement audio | Animer l'île et le Beat Glow au vrai rythme. Le son est analysé en direct, jamais enregistré |
| Accessibilité | Sons du clavier dans toutes les apps ; Face Unlock qui tape le mot de passe |
| Caméra | Face Unlock et le miroir. Mac verrouillé avec Face Unlock activé, elle surveille une minute au plus, puis s'éteint jusqu'à ce que vous touchiez le clavier ou la souris |
| Calendrier, Position, Bluetooth | Agenda, météo locale, batterie des AirPods |

## Un souci ?

**Réglages › Ce Mac** (ou `platine://diagnostic`) affiche votre Mac (modèle, puce, macOS), vos écrans, caméras,
périphériques USB, sortie audio, lecteurs installés, l'état de chaque autorisation, et une liste de vérifications.
Chaque problème indique **qui est en cause** : Platine, un réglage de macOS, le Mac lui-même, ou une autre app / le réseau.
**Copier le rapport** donne un texte à coller dans une [issue](../../issues), sans numéro de série, nom d'utilisateur ni mot de passe.

## Comment ça marche

| Module | Fichiers | Technique |
|---|---|---|
| Morceau en cours | `Music/MusicController.swift` | AppleScript (une file et un délai de 2 s par app pour ne jamais bloquer) + notifications de Spotify/Musique ; vidéos YouTube lues dans les onglets des navigateurs, commandées par les touches multimédia |
| Calage auto des paroles | `Music/LyricsAutoSync.swift` | Énergie de la bande des voix (300–3000 Hz, 20 mesures/s, jamais de son enregistré) corrélée aux débuts de mots et aux silences entre les lignes ; appliqué seulement si le pic est net et confirmé par les deux moitiés de l'écoute |
| Paroles | `Music/LyricsStore.swift`, `Views/LyricsView.swift` | API publique [LRCLIB](https://lrclib.net). Gère le LRC « enrichi » (temps de chaque mot) ; sinon chaque mot reçoit une durée estimée d'après ses syllabes et la ponctuation. Cache disque plafonné |
| Rythme | `Music/AudioLevelMonitor.swift` | « Process tap » Core Audio (macOS 14.2), actif seulement pendant la lecture |
| Île | `Island/` | Fenêtre `NSPanel` sans bordure au-dessus de la barre des menus ; agrandie juste avant chaque animation SwiftUI puis réduite à la taille de l'île, pour que les clics passent à côté et que le Mac ne recompose pas une grande fenêtre |
| Platine | `Desktop/TurntableView.swift` | Calques Core Animation (rotation du disque, poulie, courroie, bras) : presque rien ne tourne sur le processeur |
| Écran verrouillé | `LockScreen/` | Framework privé SkyLight : la fenêtre est placée dans un espace au-dessus de celui du verrouillage |
| Face Unlock | `FaceUnlock/` | Vision (repères du visage) et empreinte calculée localement ; mot de passe vérifié par OpenDirectory puis gardé dans le Trousseau ; frappe du mot de passe via Accessibilité |
| Raccourcis, Siri | `App/PlatineIntents.swift`, `Core/HotKey.swift` | App Intents d'Apple ; raccourcis clavier globaux par l'API Carbon (sans autorisation) |
| Ce Mac | `Core/SystemInfo.swift`, `Core/Permissions.swift` | IOKit (modèle, USB), AVFoundation (caméras), Core Audio (sortie), TCC/AppleEvents (autorisations) |
| Sons | `Core/UISound.swift` | Sons synthétisés au lancement (aucun fichier audio) |
| Icône | `tools/make-icon.swift` | Dessinée en Core Graphics : `./tools/make-icon.sh` |

Consommation mesurée sur Mac mini : ~6–7 % d'un cœur en lecture (île + platine + paroles), 0–1 % en pause, ~125 Mo.

## Sécurité

- **Face Unlock n'est pas Face ID.** Une webcam ne voit qu'en 2D : une bonne photo ou vidéo de vous peut la tromper,
  même avec le contrôle anti-photo (clignement ou mouvement de tête). Si votre Mac ou votre clavier a **Touch ID**, préférez-le.
- Le mot de passe de session n'est enregistré qu'après vérification, dans le Trousseau de macOS. L'empreinte du visage
  reste sur le Mac. Aucune image n'est enregistrée ni envoyée.
- Face Unlock ne tape le mot de passe que sur l'écran verrouillé, jamais dans les demandes d'administrateur (une autre
  app pourrait les provoquer). Les frappes vont au seul `loginwindow` et le verrouillage est revérifié avant chacune.
  Méthode adaptée de [Glance](https://github.com/jonnyoo/glance) (MIT, © Jonathan Zhou).
- Enregistrer un visage, activer Face Unlock ou assouplir la reconnaissance demande Touch ID ou le mot de passe du Mac.
- Les versions Release utilisent le Hardened Runtime.
- Écran verrouillé et luminosité reposent sur des API privées de macOS : une mise à jour peut les désactiver (l'app ne plante pas, la fonction disparaît).

## Vie privée

Pas de compte, pas de statistiques, pas de pistage. Les connexions réseau, et ce qu'elles envoient :

- **LRCLIB** (paroles) : titre, artiste, album et durée du morceau.
- **Open-Meteo** (météo) : votre position approximative ou la ville choisie.
- **Géocodeur d'Apple** (nom de votre ville, seulement en position automatique) : votre position.
- **API de recherche iTunes** (pochette manquante) : titre et artiste.
- **Serveurs d'images de Spotify et YouTube** (pochettes et vignettes) : l'image affichée.

Le journal de diagnostic (`~/Library/Application Support/Platine/`) reste sur votre Mac et peut contenir des titres de morceaux.

## Inspirations

Des apps qui montrent qu'un Mac peut avoir son « île » : [boring.notch](https://github.com/TheBoredTeam/boring.notch),
[DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit), [NotchDrop](https://github.com/Lakr233/NotchDrop),
[LyricsX](https://github.com/ddddxxx/LyricsX), et des apps payantes comme Needle. Platine reprend des idées d'usage
(une île dans l'encoche, des paroles, une platine), pas de code ni de ressources : tout est réécrit.
Merci à [LRCLIB](https://lrclib.net) et [Open-Meteo](https://open-meteo.com) pour leurs API gratuites, et à
[AudioCap](https://github.com/insidegui/AudioCap) pour avoir documenté la capture audio de macOS 14.2.

## Licence

[MIT](LICENSE). Spotify, Apple Music, Face ID et Touch ID sont des marques de leurs propriétaires respectifs.
