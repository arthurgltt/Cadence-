# AGENTS.md — règles de développement Cadence

Ce fichier s'adresse aux développeurs et aux modèles IA qui reprennent le projet. Lisez-le entièrement avant de modifier le code, ainsi que [README.md](README.md) et [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Les commentaires `v2`…`v32` dans le code sont des traces de prototypage interne : ils documentent des régressions réelles. Ne les supprimez pas en masse ; ils expliquent pourquoi le code est ainsi.

## Produit

- Cadence est un **chef de cabinet 100 % local** pour personnes actives : décharge en vrac (texte, voix, photo, scan), tri local immédiat, journée claire, archive cherchable.
- **Aucun compte, aucun cloud applicatif, aucune télémétrie.** Les captures et les cartes ne quittent pas l'appareil. Le seul téléchargement réseau est le modèle local optionnel, à l'initiative de l'utilisateur.
- Friction zéro à la capture : un geste pour décharger, aucun formulaire, aucune validation obligatoire, jamais d'attente bloquante.
- Un seul endroit par information, un seul chemin par action. Si deux écrans disent la même chose, l'un des deux est de trop.

## Règles non négociables

1. **Aucune option vide ou morte.** Tout ce qui est affiché fonctionne et montre une vraie valeur mesurée. Si une capacité est impossible sur l'appareil, on omet l'option ou on explique honnêtement l'état réel — jamais un message « indisponible » décoratif, jamais un réglage sans effet, jamais une valeur inventée.
2. **Jamais d'invention.** Ni sujet, ni personne, ni date, ni heure, ni détail absent de la capture. Une heure ne s'affiche que si l'utilisateur l'a écrite (`hasTime`).
3. **Jamais de blocage.** Toute capture dépose des cartes dans le délai imparti, même si les modèles échouent. Les échéances dures (`Deadline.run`) abandonnent le perdant, elles ne l'attendent pas.
4. **Français, vouvoiement.** Toute l'interface, les dialogues Siri, les erreurs et le diagnostic parlent français et vouvoient l'utilisateur. Pas de jargon interne à l'écran.
5. **Données préservées.** Aucune mise à jour ne perd les captures ni les cartes. Décodage tolérant des anciens champs, migrations douces dans `AppStore.migrateFromV1()`.
6. **Honnêteté de mesure.** Ne jamais présenter une vitesse, une qualité ou une fluidité comme mesurée sur un appareil sans mesure réelle sur cet appareil. Compilé ≠ exécuté ≠ validé.

## Design

- Identité **monochrome blanc / gris / noir** (voir `DesignSystem.swift`), SF uniquement, aucune police embarquée. Seule exception colorée : le fond abstrait de glyphes, aux teintes désaturées ; aucun grand animal ou motif figuratif.
- Deux onglets Jour / Notes, dock de verre flottant, Capturer central bourgeonnant, Réglages en engrenage discret. Bulle de saisie flottante ancrée au clavier, un tap pour écrire.
- **Glyphes signature** : les caractères de la capture forment un courant, se séparent par note et se recomposent aux positions réelles du titre, à l'emplacement exact de la ligne. Tout précalculé avant la formation ; aucune allocation ni layout par frame pendant la pose.
- Fond courant typographique abstrait : rubans fins et glyphes discrets, sans illustration centrale. Rendu borné, en pause pendant scène/bulle/détail, statique en Reduce Motion, économie d'énergie et chauffe.
- Le tri ne montre jamais le texte brut en attente et ne bloque jamais la navigation. L'état de réflexion reste calme et lisible.
- Sombre et clair au même niveau de finition. Contrastes vérifiés dans les deux thèmes.
- Dynamic Type, VoiceOver, Réduire les animations et Réduire la transparence sont des exigences, pas des options. Toute animation a un équivalent calme.
- Niveau visé : professionnel, épuré, comme si Apple l'avait fait. Pas d'interface générique, pas de « AI slop », pas de gros blob central décoratif.

## Extraction et modèles

- **Un seul modèle performant, rapide et léger, avec un bon prompt système.** Pas deux petits modèles, pas de raccourci déterministe qui dépose une structure devinée avant le modèle : cette voie a produit des cartes fausses et a été retirée.
- Ordre des moteurs : Apple Foundation Models si disponible en français, sinon LFM3-1.7B Q4_K_M si téléchargé, sinon repli déterministe. Même prompt, mêmes garde-fous pour les deux moteurs.
- Le modèle ne calcule jamais une date : `LocalParser.dateTable` résout les expressions et le modèle copie la date ISO. Toute modification du prompt doit conserver ce contrat.
- Budgets actuels : Apple 4,5 s, plafond global 7,5 s, watchdog `CaptureEngine` 8 s, attente App Intent 12 s maximum. Juste en quelques secondes vaut mieux que faux tout de suite, mais le dépôt est garanti.
- Ne changez pas de modèle local sur la foi de benchmarks tiers. Banc d'essai sur appareil cible d'abord, français réel d'abord, licence vérifiée avant tout.
- Licence LFM Open License v1.0 : gratuite sous le seuil de chiffre d'affaires de Liquid AI, à traiter avant commercialisation à grande échelle.

## Tests obligatoires

Avant toute livraison :

```bash
swiftc -O Sources/Cadence/Models.swift Sources/Cadence/LocalParser.swift \
  Sources/Cadence/ExtractionValidator.swift Sources/Cadence/Deadline.swift \
  Tools/ExtractionTests/main.swift -o /tmp/extraction-tests
/tmp/extraction-tests   # attendu : TOUT PASSE — 173 vérifications
```

- Toute modification de `LocalParser`, `ExtractionValidator`, du prompt ou de la grammaire ajoute ou adapte des cas dans le banc. Un cas réel qui a échoué en test devient un cas de régression permanent.
- Build release **zéro warning**. Un warning est un défaut à corriger, pas un bruit à tolérer.
- Vérifiez le contenu de l'IPA final : extension widget présente et non vide, `Metadata.appintents` dans l'app et l'extension, versions cohérentes.

## Pièges connus — ne pas réapprendre à ses dépens

### xtool et SideStore

- L'IPA livré est **non signé** ; la signature et l'installation se font côté SideStore. N'introduisez aucune authentification Apple dans le flux de build.
- Le SDK Darwin « slim » d'xtool ne contient ni `appintentsmetadataprocessor` ni le plugin de macros `AppIntentsMacros`. Conséquences : métadonnées App Intents générées à la main et injectées par `Tools/inject-appintents.py` après chaque build ; app schemas Siri AI impossibles par cette voie.
- Sans `Metadata.appintents/extract.actionsdata`, Siri, Raccourcis et Spotlight ne découvrent **aucun** intent, même si le code compile. Toute modification d'intent dans `Intents.swift` ou `CadenceWidget.swift` doit être répercutée dans le générateur, puis vérifiée dans l'IPA.
- L'extension widget exige `-all_load` (voir `Package.swift`) et l'ancre `@used` dans `CadenceWidget.swift`, sinon le lieur livre un `.appex` vide.
- Premier build après nettoyage : SwiftPM peut échouer une fois sur l'extraction du XCFramework llama.cpp ; relancer suffit.
- L'icône PNG est versionnée en base64 texte : `python3 Tools/restore-app-icon.py` avant de builder.

### App Group et widget

- SideStore/AltStore réécrivent l'App Group accordé en `group.com.cadence.app.<TEAMID>` et publient les identifiants provisionnés dans `ALTAppGroups`. Ne cherchez jamais seulement l'identifiant déclaré : passez par `CadenceShared.resolvedAppGroupID` / `containerURL`.
- L'app publie l'instantané au lancement, à chaque retour au premier plan et à chaque sauvegarde. Le widget lit tous les conteneurs candidats.
- Terminer depuis le widget dépose une action en attente dans le groupe et retire la ligne immédiatement ; l'app applique et republie la vérité à l'ouverture. Si le groupe n'est pas accordé, rien ne bouge : pas de fausse coche.
- Les rendez-vous n'ont pas de case à cocher dans le widget ; seules les tâches se terminent.

### Dictée

- Un seul chemin : `SFSpeechRecognizer` français sur l'appareil, machine à états sérialisée, jeton de génération. Le chemin `SpeechTranscriber` a crashé en test réel malgré deux réécritures et a été retiré entièrement. Ne le réintroduisez qu'avec un banc d'essai sur appareil et un repli éprouvé.
- Si la reconnaissance française sur l'appareil est indisponible, la dictée l'explique et propose l'écriture. Elle ne tente aucun autre chemin en silence.

### Animations et gestes

- Le panneau Reporter/Supprimer du swipe doit être clippé dans l'espace libéré par le geste, et l'overlay de fermeture ne doit jamais recouvrir les boutons d'action : un overlay appliqué après `.offset` reste à la position d'origine et avale les taps. C'est un bug réel déjà corrigé.
- La disparition d'une carte est naturelle et synchronisée ; pas de masque en coin, pas de front visible, pas de grains désynchronisés.
- L'annulation restaure la carte exactement à sa place, avec une horloge unique de six secondes partagée par l'anneau et l'expiration. Pas de minuteurs concurrents.
- Aucune animation permanente au repos. Les surcouches de particules ne captent jamais les touches.

### Concurrence

- `withThrowingTaskGroup` attend les tâches annulées : il a déjà bloqué le tri pendant des minutes. Utilisez `Deadline.run`, qui abandonne le perdant sans l'attendre.
- Une génération Apple abandonnée continue en arrière-plan : la garde d'occupation empêche d'empiler une deuxième génération derrière elle.

## Méthode de travail

- Diagnostic d'abord, sans deviner : reproduire, lire le code, identifier la cause, puis corriger. Signalez aussi les défauts non demandés que vous voyez.
- Petites itérations vérifiables plutôt que réécritures. Préservez ce qui est validé : design, disparition, barre du bas, dictée, tri, annulation, extraction.
- Mettez à jour la documentation dans le même changement que le code : README, architecture, historique, feuille de route.
- Ne committez jamais : IPA, modèles `.gguf`, `.build`, secrets, identifiants personnels, données utilisateur. Le `.gitignore` couvre les artefacts ; vérifiez quand même le diff.
