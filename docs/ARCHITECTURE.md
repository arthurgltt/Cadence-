# Architecture de Cadence — base publique v31, interface de travail Codex v32

Ce document décrit l'état du code de la V1 publique (itération interne v20) et les retouches d'interface de la branche Codex v32. Il sert de carte aux contributeurs et aux modèles IA qui reprennent le projet.

## Vue d'ensemble

Cadence est une app SwiftUI iOS 26, organisée en trois cibles SwiftPM :

| Cible | Rôle | Dépendances |
| --- | --- | --- |
| `Cadence` | App principale : vues, store, moteurs IA, dictée, OCR, App Intents | `llama`, `CadenceShared` |
| `CadenceShared` | Partage app ↔ widget : App Group, instantané, actions en attente, liens profonds | aucune |
| `CadenceWidget` | Extension WidgetKit : widgets, cases interactives, contrôle | `CadenceShared` |

La seule dépendance externe est le XCFramework officiel de llama.cpp (ggml-org, release b12977), épinglé par URL et checksum dans `Package.swift`, slice iOS arm64 avec backend Metal. Aucun framework d'architecture, aucune dépendance Swift tierce.

Identifiants :

- App : `com.cadence.app`
- Extension : `com.cadence.app.CadenceWidget`
- App Group déclaré : `group.com.cadence.app`
- Schéma URL : `cadence://`
- Version V1 : 1.0.0, build 1, dans les deux `Info.plist`

## Flux de capture

```text
Texte / voix / photo / scan / Siri / widget
        │
        ▼
CaptureEngine.submit          file séquentielle, non bloquante
        │  fragments provisoires « organizing », jamais dans les listes
        ▼
AIService.extractActions      plafond global 7,5 s
        ├─ 1. AppleModelService   Foundation Models, budget 4,5 s
        ├─ 2. LlamaEngine         LFM3-1.7B Q4_K_M, grammaire GBNF
        └─ 3. Repli déterministe  LocalParser + ExtractionValidator
        │  garde-fous appliqués à toutes les sorties
        ▼
AppStore                      dépôt des cartes, toast Annuler, notifications
        │
        ▼
Instantané widget             App Group + reload WidgetKit
```

Points clés :

- `CaptureEngine` sérialise les captures : une seule organisation à la fois, les suivantes attendent dans la file sans bloquer l'interface. Les phases affichées (Lecture, Découpage, Rangement) sont les états réels de la file.
- Les fragments provisoires vivent dans l'essaim de particules, jamais dans les listes sous leur forme brute.
- Watchdog dur de 8 secondes côté `CaptureEngine`, en plus du plafond interne d'`AIService`. Le perdant d'une échéance est abandonné, jamais attendu (`Deadline.run`).
- `submitAndWait` sert aux App Intents : même chemin que l'interface, attente bornée à 12 secondes pour pouvoir répondre à voix haute.
- Le diagnostic du dernier tri (durée, moteur, repli, raison) est persisté et affiché dans les Réglages.

## Modèle de données

`Sources/Cadence/Models.swift` :

- `ItemKind` : `task`, `event`, `draft`, `note`.
- `ItemStatus` : `organizing` (en cours de tri, hors listes), `pending` (mode validation), `accepted`, `done`, `dismissed`.
- `Priority` : basse, normale, haute — restaurée depuis le texte, jamais devinée.
- `ActionItem` : titre, détail, date optionnelle, `hasTime` (vrai seulement si l'heure figure dans la capture), priorité, statut, capture d'origine, drapeau provisoire. Décodage tolérant des anciens champs.
- `CaptureRecord` : texte brut déchargé, source (texte/voix/photo), date. Conservé tel quel, visible dans l'Archive.
- `AppData` : items, captures, état d'onboarding. Un seul fichier JSON.

## Persistance et état

- `AppStore` (`@MainActor @Observable`) est l'état central : données, réglages, notifications, toasts, instantané widget.
- Données : JSON encodé et écrit de façon atomique dans `Application Support/Cadence/data.json`.
- Réglages : `UserDefaults` (apparence, haptique, rappel quotidien, mode validation).
- Migrations douces au lancement : cartes en attente rangées si le mode validation est éteint, cartes restées « organizing » déposées nettoyées, titres parasites supprimés, sujets coordonnés séparés, détails bruts nettoyés. Aucune donnée perdue.
- Notifications locales : rappel à l'échéance quand une heure explicite existe, sinon rappel interne le matin du jour concerné — jamais présenté comme une échéance horaire. Brief quotidien optionnel.
- Export Markdown généré dans le dossier temporaire, partagé via `ShareLink`.

## Extraction

### Prompt partagé

`AIService.systemRules` + `AIService.systemExamples` : un seul prompt court, partagé par les deux moteurs, avec des exemples exactement au format réel envoyé — table « Dates » résolue par le code, puis « Texte ». Règles centrales : une carte par sujet distinct, sujets coordonnés séparés sauf action unique, contexte gouvernant appliqué à chaque sujet, dates gouvernantes jusqu'à la prochaine date, titres reformulés à l'infinitif sans fragment brut, détail seulement s'il porte une information, date copiée de la table ou `null`.

Format de sortie compact : `{"i":[{"k":"t|e|b|n","t":"titre","d":"détail","date":"ISO|null"}]}`.

### Moteur Apple

`AppleModelService` utilise `FoundationModels` :

- disponibilité réelle interrogée (`SystemLanguageModel.default.availability`) et français accepté quelle que soit la région (`fr`, `fr_FR`, `fr_BE`…) ;
- schéma de génération dynamique construit sans macro, mêmes clés courtes que la grammaire locale ;
- préchauffage avec les mêmes instructions, session conservée en vie ;
- garde d'occupation : une génération abandonnée par l'échéance empêche d'en empiler une deuxième ;
- résultat typé (succès, indisponible, occupé, échec) pour un diagnostic honnête.

### Moteur local

`LlamaEngine` encapsule llama.cpp :

- file série dédiée, chargement paresseux, préchargement du modèle et du préfixe système ;
- cache KV du préfixe stable (règles + exemples décodés une seule fois) ;
- génération contrainte par grammaire GBNF, température 0, budget de tokens proportionnel au nombre de clauses ;
- annulation par drapeau protégé, lu entre chaque token ;
- rechargement propre lors d'une bascule de modèle.

`ModelManager` gère le téléchargement optionnel de LFM3-1.7B Q4_K_M : URL Hugging Face à révision épinglée, taille exacte vérifiée, progression réelle, pause/reprise, suppression, transition depuis l'ancien fichier Q6_K sans double stockage durable.

### Garde-fous déterministes

`LocalParser` (analyse française : clauses, dates, titres, fragments) et `ExtractionValidator` (jugement des sorties modèle) appliquent :

1. dates explicites souveraines par fragment ;
2. aucune heure inventée ;
3. traçabilité du vocabulaire, des noms propres et des nombres ;
4. retrait des dates et détails non fondés ;
5. couverture : réinjection des fragments datés oubliés ;
6. séparation des sujets coordonnés et reformulation des titres bruts ;
7. déduplication ;
8. rejet des titres parasites (« Pour », etc.).

Le banc `Tools/ExtractionTests/main.swift` verrouille ce comportement : 120 vérifications, sorties modèle simulées incluant les erreurs réelles du prototypage.

## Entrées : voix, photo, scan

- `SpeechService` : dictée française `SFSpeechRecognizer` sur l'appareil, machine à états (repos → démarrage → écoute → finalisation), jeton de génération, tap audio au format matériel, interruptions gérées, texte conservé, échéance dure à l'arrêt. Aucun autre chemin.
- `OCRService` : `VNRecognizeTextRequest` Vision, niveau précis, langues fr-FR et en-US, correction linguistique.
- `CaptureView` : compositeur unique Écrire/Dicter/Photo/Scanner, clavier rétracté à l'envoi, désintégration de la note vers l'emplacement de la carte.

## Interface

- `RootView` : trois écrans (Aujourd'hui, Archive, Réglages) gardés en vie, barre du bas en capsule de verre, bouton Capturer central avec menu en verre liquide, île de tri et pilule Annuler, liens profonds.
- `TodayView` : brief déterministe, jour et à venir proche, complétion en particules vers Archive.
- `ActionsView` (Archive) : recherche, section À valider si mode validation, historique groupé par jour, captures sources.
- `Components.swift` : lignes de cartes, listes, état vide, swipe Reporter/Supprimer clippé à l'espace libéré, dissolution naturelle.
- `Disintegration.swift` : coordinateur de particules — désintégration, recomposition aux emplacements mesurés, complétion vers l'icône Archive, budgets stricts, jamais bloquant, jamais capteur de touches.
- `Swarm.swift` : organisation en arrière-plan, île calme, phases réelles.
- `SwiftPiecesCadence.swift` : Touch Grid, verre liquide, timeline de phases, anneau Annuler — principes SwiftPieces réimplémentés, aucun code copié.
- `DesignSystem.swift` : tokens noir/blanc/jaune, typographie, formes galet, verre, fondus de bord, styles de pression.
- `SettingsView` : thème, haptique, validation, rappel quotidien, état réel des moteurs, dictée, Widgets et Siri, export, diagnostic du dernier tri.
- `OnboardingView` : présentation et état du moteur Apple ; jamais bloquant, le téléchargement du modèle local est optionnel.

## Widgets et partage

`CadenceShared` résout l'App Group réel, dans cet ordre :

1. entrées `ALTAppGroups` du bundle correspondant au groupe déclaré ;
2. groupe déclaré suffixé de l'identifiant d'équipe déduit du bundle ID réécrit par SideStore ;
3. groupe déclaré tel quel (signature développeur classique).

Le premier conteneur accordé gagne ; la lecture balaie tous les candidats.

- `WidgetSnapshot` : brief, items du jour (6), items à venir (8), prochain item, compteurs. Écrit en JSON dans le conteneur partagé, relu par le widget.
- `PendingWidgetAction` : actions déposées par le widget (terminer une tâche), appliquées par l'app à l'ouverture, puis instantané de vérité republié.
- `DeepLink` : `cadence://today`, `cadence://archive`, `cadence://capture`, `cadence://capture/write|dictate|photo`.
- Timeline widget : rechargement à la prochaine échéance, à minuit, ou dans une heure au plus tard ; l'app recharge aussi à chaque sauvegarde.
- Familles : petit, moyen, grand, écran verrouillé rectangulaire et inline. Aperçu galerie sur données d'exemple.
- Contrôle « Capturer dans Cadence » pour le Centre de contrôle et le bouton Action ; la destination en attente passe par les préférences du groupe résolu.

## App Intents et Siri

`Sources/Cadence/Intents.swift` :

- `CadenceTaskEntity` + `CadenceTaskQuery` : tâche cherchable par Siri, Raccourcis et Spotlight, annotée à l'écran via `appEntityIdentifier`.
- `CaptureNoteIntent` : capture en vrac, même tri local, résultat chaînable et dialogue français.
- `NextDeadlineIntent`, `TodaySummaryIntent` : consultation sans ouvrir l'app.
- `CompleteTaskIntent` : terminer une tâche nommée.
- `OpenCadenceIntent` : ouvrir Aujourd'hui, Archive ou Capture.
- `CadenceShortcuts` : 14 phrases françaises, tuile jaune, aucune configuration.
- `CadenceRuntime` : runtime partagé entre interface et intents — même store, même moteur.
- `updateAppShortcutParameters()` au lancement, défensif contre un catalogue système en cache.

Dans la voie xtool, les métadonnées de découverte sont générées à la main par `Tools/inject-appintents.py` et injectées dans l'IPA, app et extension. Les sources versionnées vivent dans `Resources/AppIntentsMetadata/`. `actionConfiguration` est omis volontairement. Les app schemas Siri AI iOS 27 ne sont pas intégrés : plugin de macros absent du SDK slim.

## Build

- `Package.swift` : swift-tools 6.2, iOS 26 / macOS 14, produits bibliothèques `Cadence` et `CadenceWidget`, binaire llama.cpp épinglé, `-all_load` sur le widget.
- `xtool.yml` : bundle ID, produit, Info.plist, icône, entitlements, extension déclarée.
- Voie de référence V1 : xtool 1.24.0, SDK Darwin iOS 27.3, `xtool dev build --ipa -c release`, injection des métadonnées, IPA non signé signé ensuite par SideStore.
- Voie Xcode : projet hôte à créer, voir README. Xcode génère alors les métadonnées App Intents lui-même.

## Addendum v21 → v32

- **Navigation** : deux onglets, Jour (retards, aujourd'hui, à venir groupés par date) et Notes (sans date, recherche, Terminées repliée) ; Réglages en engrenage ; Capturer central bourgeonnant, bulle de saisie flottante ancrée au clavier.
- **Types** : note, idée, liste cochable, tâche, événement ; déduplication par mise à jour du même titre ; passage source exact stocké et surligné dans le détail.
- **Scène de tri** (`Views/GlyphScene.swift`) : les caractères de la capture forment un courant de glyphes, se séparent par note et se recomposent aux positions CoreText réelles du titre, à l'emplacement mesuré de la ligne. Tout est précalculé avant la formation ; cadres et liste gelés pendant la pose.
- **Fond v32** (`Views/GlyphBackground.swift`) : courant abstrait de trois rubans et glyphes typographiques à faible contraste, sans baleine ni illustration figurative. Seul endroit coloré, teintes désaturées ; Canvas plafonné à 30 ips, cache de sprites borné à quelques variantes, pause pendant scène/bulle/détail et statique en Reduce Motion, économie d'énergie ou chauffe.
- **Finitions v32** : icônes SF actives/inactives avec transitions, vols de glyphes autonomes via TimelineView 60 ips et cache de texte, tailles tactiles renforcées, recherche plus explicite, saisie adaptée à Dynamic Type et surfaces compatibles avec Réduire la transparence. Le tri, les modèles et la persistance restent hors de cette refonte.
- **Sons** (`SoundService.swift`) : grains générés en code, aucun fichier audio ; ambiance optionnelle désactivée par défaut, mode silencieux respecté.
- Le reste — moteurs Apple/LFM3, garde-fous, App Group dynamique, métadonnées App Intents injectées, dictée `SFSpeechRecognizer` seule — est inchangé depuis la V1 publique décrite ci-dessus.
