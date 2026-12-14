# Cadence

**Chef de cabinet 100 % local pour iPhone.** Vous déchargez une pensée en vrac — par texte, voix, photo ou scan — et Cadence la transforme immédiatement en tâches, rendez-vous, brouillons et notes datés. Aucun compte, aucun cloud applicatif : les captures, les cartes et le tri restent sur l'appareil.

> **Version publique V1 — 1.0.0 (build 1).** Cette base correspond à la dernière itération interne, numérotée v20 pendant le prototypage rapide. Le code conserve des commentaires `v2`…`v20` : ils racontent l'historique de conception et les régressions déjà rencontrées. Voir [docs/HISTORY.md](docs/HISTORY.md).

## Le concept

Cadence vise les personnes actives qui veulent vider leur tête sans administrer un outil de plus :

1. **Décharger** en un geste, sans choisir de liste, de date ou de catégorie.
2. **Laisser trier** : un modèle local structure la note, des garde-fous déterministes empêchent les inventions.
3. **Retrouver** une journée claire, une archive cherchable et des rappels locaux.
4. **Corriger** si besoin : édition, report, suppression et annulation restent immédiats.

La capture ne bloque jamais l'interface. La note se désintègre en particules, l'organisation se fait en arrière-plan, puis les cartes se recomposent à leur emplacement. Si aucun modèle ne répond dans le délai imparti, un repli déterministe dépose quand même un résultat propre : jamais d'écran « Cadence trie… » éternel.

## Fonctionnalités V1

### Capture

- **Écrire** : saisie libre, envoi immédiat.
- **Dicter** : transcription française sur l'appareil via `SFSpeechRecognizer`, chemin unique et durci.
- **Photo** : choix dans la photothèque ou prise de vue, OCR Vision sur l'appareil.
- **Scanner** : capture documentaire puis OCR.
- Menu de capture en verre liquide depuis le bouton central ; raccourcis d'accessibilité pour chaque mode.
- Capture depuis Siri, Raccourcis, le widget et le contrôle « Capturer dans Cadence ».

### Organisation locale

- Quatre natures de cartes : **tâche**, **rendez-vous**, **brouillon**, **note**.
- Séparation des sujets coordonnés : « réviser l'allemand et l'histoire pour jeudi » produit deux cartes datées.
- Dates françaises relatives et explicites : demain, jeudi, le 20, 18/12, dans trois jours, etc.
- Aucune heure inventée : une heure ne s'affiche que si elle figure dans la capture.
- Priorité restaurée depuis les marqueurs explicites (« urgent », etc.), jamais devinée par le modèle.
- Mode validation optionnel : les cartes attendent un swipe avant d'être rangées. Désactivé par défaut.
- Diagnostic « Dernier tri » dans les Réglages : durée, moteur utilisé et raison du repli, en français simple.

### Aujourd'hui, Archive et Réglages

- **Aujourd'hui** : brief déterministe, tâches du jour et en retard, échéances proches.
- **Archive** : historique complet cherchable, captures sources conservées, brouillons et notes.
- Cartes éditables ; complétion, report à demain et suppression par swipe ; annulation exacte pendant six secondes.
- Rappels locaux pour les échéances et brief quotidien optionnel.
- Export Markdown des données.
- Thème système/clair/sombre, retour haptique réglable.
- Dynamic Type, VoiceOver et respect de Réduire les animations.

### Widgets, Siri et Raccourcis

- Widget **grand** : Aujourd'hui (jusqu'à 5 lignes) et À venir (jusqu'à 4), avec dates.
- Widget **moyen** : liste du jour, ou à venir si la journée est vide.
- Widget **petit** : prochaine échéance, Capturer et Dicter.
- Widgets d'écran verrouillé rectangulaire et inline.
- Cases interactives : terminer une tâche depuis le widget sans ouvrir l'app.
- Boutons **Écrire / Dicter / Photo** ouvrant la capture dans le bon mode.
- Contrôle pour le Centre de contrôle et le bouton Action.
- Cinq App Intents : Capturer dans Cadence, Prochaine échéance, Résumé du jour, Terminer une tâche, Ouvrir Cadence.
- Entité tâche cherchable, phrases Siri françaises fournies sans configuration.

## Intelligence locale

Cadence utilise **un seul chemin de tri** et un prompt système partagé. Le déterministe ne dépose jamais une structure devinée avant le modèle : il sert de garde-fou et de repli.

### 1. Apple Foundation Models, en priorité

Quand Apple Intelligence est disponible et que le français est supporté, Cadence utilise le modèle système via le framework `FoundationModels` :

- aucun téléchargement Cadence ;
- schéma de génération dynamique, sans macro ;
- préchauffage à l'ouverture et après chaque tri ;
- budget de 4,5 secondes dans un plafond global de 7,5 secondes ;
- repli silencieux en cas d'indisponibilité, de refus de guardrail, d'occupation ou de lenteur.

L'état réel du moteur est affiché dans l'onboarding et les Réglages. Aucune bannière de téléchargement ne s'affiche quand le moteur Apple suffit.

### 2. LFM3-1.7B Q4_K_M, en secours optionnel

Si le moteur Apple ne peut pas répondre, Cadence peut utiliser **LFM3-1.7B** de Liquid AI, quantification **Q4_K_M**, exécuté par llama.cpp avec backend Metal :

- fichier : `LFM3-1.7B-Q4_K_M.gguf` ;
- taille exacte : 1 099 627 808 octets ;
- téléchargé au choix de l'utilisateur depuis Hugging Face, révision épinglée dans `Sources/Cadence/ModelManager.swift` ;
- progression, pause/reprise, vérification de taille et suppression depuis les Réglages ;
- extraction contrainte par grammaire GBNF : JSON valide par construction ;
- cache KV du préfixe système, température 0, annulation propre.

Le modèle n'est **pas** inclus dans ce dépôt ni dans l'IPA.

**Licence du modèle :** LFM Open License v1.0. Elle est gratuite sous un seuil de chiffre d'affaires indiqué par Liquid AI (10 M$ au moment de l'intégration), mais elle est moins permissive qu'Apache 2.0. Toute commercialisation à grande échelle doit relire la licence en vigueur et traiter ce point avant distribution. La licence du code Cadence lui-même n'est pas encore définie dans ce dépôt.

### 3. Garde-fous et repli déterministe

`LocalParser` et `ExtractionValidator` encadrent toutes les sorties, quel que soit le moteur :

- table de dates calculée par le code : le modèle copie une date ISO, il ne la calcule jamais ;
- dates explicites souveraines par fragment ;
- rejet des sujets, personnes, nombres et dates sans trace dans la capture ;
- suppression des détails inventés ou redondants ;
- réinjection d'un fragment daté oublié par le modèle ;
- séparation et reformulation des titres coordonnés ou bruts ;
- déduplication ;
- échéance dure : les cartes sont déposées même en cas d'échec complet des modèles.

Le banc `Tools/ExtractionTests/main.swift` couvre cette logique avec **120 vérifications**. Les sorties de modèle y sont simulées, y compris des erreurs réellement observées pendant le prototypage : le banc prouve les garde-fous, pas la qualité brute d'un modèle sur un iPhone donné.

## Architecture en bref

```text
Sources/
  Cadence/          App SwiftUI, moteurs, store, vues, App Intents
  CadenceShared/    Instantané widget, App Group, liens profonds
  CadenceWidget/    WidgetKit, cases interactives, contrôle
Resources/          Info.plist, entitlements, métadonnées App Intents, icône (base64)
Tools/              Banc d'extraction, injection des métadonnées, restauration de l'icône
docs/               Architecture, historique, feuille de route
```

- SwiftUI, iOS 26 minimum, Liquid Glass natif.
- Stores `@MainActor @Observable`, pas de framework d'architecture tiers.
- Persistance JSON atomique dans Application Support ; réglages en `UserDefaults`.
- Partage app ↔ widget par instantané JSON dans l'App Group `group.com.cadence.app`, avec résolution dynamique après réécriture SideStore/AltStore.
- Dépendance binaire unique : llama.cpp officiel, XCFramework épinglé par checksum dans `Package.swift`.

Détails complets : [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Règles pour les contributeurs et agents IA : [AGENTS.md](AGENTS.md).

## Construire

### Prérequis

- iOS 26 minimum ; appareil de référence du prototypage : iPhone 16e.
- Swift 6.2+ (le `Package.swift` déclare swift-tools 6.2).
- Pour la voie xtool : xtool 1.24.0 et un SDK Darwin iOS 27.3 ont servi à produire la V1.
- Pour la voie Xcode : un Xcode récent capable de cibler iOS 26.

### Icône

L'icône PNG binaire est versionnée en texte base64 dans `Resources/AppIcon.png.b64` pour rester compatible avec un export 100 % UTF-8. Avant tout build, la restaurer :

```bash
python3 Tools/restore-app-icon.py
```

Cela écrit `Resources/AppIcon.png` (1024 × 1024), chemin attendu par `xtool.yml`. Le PNG restauré est un artefact local, ignoré par Git.

### Voie xtool + SideStore

```bash
python3 Tools/restore-app-icon.py
xtool dev build --ipa -c release
python3 Tools/inject-appintents.py xtool/Cadence.ipa
unzip -l xtool/Cadence.ipa | grep -E 'Metadata.appintents|CadenceWidget.appex'
```

Le résultat est un **IPA non signé**, à signer et installer avec SideStore. Aucune authentification Apple n'est requise côté build.

L'étape `inject-appintents.py` est indispensable avec xtool : le SDK Darwin « slim » ne contient pas `appintentsmetadataprocessor`, donc sans `Metadata.appintents/extract.actionsdata` dans l'app et dans l'extension, Siri, Raccourcis et Spotlight ne découvrent aucune action. Le script régénère aussi les sources versionnées dans `Resources/AppIntentsMetadata/`.

Après installation, **ouvrir Cadence une fois** : l'instantané widget est publié et le catalogue Siri est rafraîchi. Vérifier ensuite Réglages → Widgets et Siri.

### Voie Xcode

Ce dépôt est un package SwiftPM, pas un projet Xcode. Pour construire avec Xcode :

1. Créer un projet iOS App « Cadence », déploiement iOS 26, bundle ID `com.cadence.app`.
2. Ajouter ce dépôt comme package local et lier les produits `Cadence` et `CadenceWidget` selon la cible.
3. Ajouter une extension WidgetKit, bundle ID `com.cadence.app.CadenceWidget`, embarquée dans l'app.
4. Reprendre les clés de `Resources/Info.plist` (permissions micro, reconnaissance vocale, caméra, photothèque ; schéma URL `cadence`) et de `Resources/Widget-Info.plist`.
5. Activer l'App Group `group.com.cadence.app` sur l'app et l'extension, avec les entitlements fournis.
6. Utiliser l'icône restaurée dans le catalogue d'assets.
7. Laisser Xcode générer les métadonnées App Intents ; ne pas injecter les métadonnées manuelles dans un build Xcode sans vérifier qu'elles ne doublonnent pas celles du processeur officiel.

Attention : les cibles SwiftPM sont des bibliothèques. Le point d'entrée `@main` de l'app vit dans `Sources/Cadence/CadenceApp.swift` et celui du widget dans `Sources/CadenceWidget/CadenceWidget.swift` ; la configuration Xcode doit éviter tout `@main` en double dans les cibles hôtes.

### Tests d'extraction

```bash
swiftc -O Sources/Cadence/Models.swift Sources/Cadence/LocalParser.swift \
  Sources/Cadence/ExtractionValidator.swift Sources/Cadence/Deadline.swift \
  Tools/ExtractionTests/main.swift -o /tmp/extraction-tests
/tmp/extraction-tests
```

Résultat attendu : `TOUT PASSE — 120 vérifications`.

## État V1 et limites connues

- La V1 est compilée en release sans warning et le banc d'extraction passe 120/120.
- La découverte Siri/Raccourcis repose, dans la voie xtool, sur des métadonnées App Intents écrites à la main d'après le format public. Elles sont présentes et vérifiées dans l'IPA, mais leur acceptation par le système reste à confirmer sur appareil après installation. `actionConfiguration` est volontairement omis : Raccourcis affiche le titre et les paramètres.
- Les app schemas Siri AI iOS 27 (`@AppIntent(schema:)`) ne sont pas intégrés : le plugin de macros `AppIntentsMacros` est absent du SDK slim xtool. Siri passe par les App Intents classiques et leurs phrases.
- Le partage widget dépend de l'App Group accordé à la signature. Le code résout l'identifiant réel après réécriture SideStore (`ALTAppGroups`, suffixe d'équipe, groupe déclaré) et affiche l'état mesuré dans les Réglages, sans promesse.
- Aucune vitesse de modèle n'est promise : les budgets sont des échéances logicielles, pas des mesures. La qualité du français de LFM3 en usage réel et la latence du moteur Apple doivent être mesurées sur les appareils cibles avant tout changement de moteur.
- La dictée utilise uniquement `SFSpeechRecognizer` en français sur l'appareil. Le chemin `SpeechTranscriber` a été retiré après des crashes répétés en test réel ; ne pas le réintroduire sans banc d'essai sur appareil.
- Pas de synchronisation, pas de compte, pas d'export autre que Markdown. C'est un choix produit, pas un oubli.
- Licence du code non définie ; licence LFM à traiter avant commercialisation à grande échelle.

## Feuille de route

Priorités et pistes détaillées : [docs/ROADMAP.md](docs/ROADMAP.md). En résumé : valider Siri et le widget sur appareil, mesurer les moteurs, durcir l'extraction française, puis seulement envisager les app schemas Siri AI et une distribution App Store.

## Crédits et inspirations

- [llama.cpp](https://github.com/ggml-org/llama.cpp) (ggml-org) pour l'inférence locale Metal.
- [Liquid AI](https://www.liquid.ai/) pour LFM3-1.7B.
- [SwiftPieces](https://swiftpieces.com) pour des principes d'interaction réimplémentés à la façon Cadence — Touch Grid, menus en verre, Done Sinks, Swipe Action Row, Task Row, Undo Pill. Aucun code copié ; SwiftPieces est distribué sous MIT + Commons Clause.
- DesignBookmark Motion, Laws of UX, Easings et Checklist Design pour des principes de mouvement et d'ergonomie.
