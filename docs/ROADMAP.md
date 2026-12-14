# Feuille de route Cadence

État au 14 décembre 2026 : v31 (31.0.0 build 35) demeure la version publiée sur `main`. Une version de travail **Codex v32** remplace la baleine par un courant typographique abstrait et affine icônes, animations, recherche et cibles tactiles sur sa branche dédiée ; elle reste à valider sur iPhone. Découverte Siri/Raccourcis et licence du code restent ouvertes.

Priorités après la V1 publique. L'ordre compte : valider sur appareil et mesurer avant d'ajouter. Chaque piste respecte les règles d'[AGENTS.md](../AGENTS.md) — aucune option vide, aucune invention, aucun blocage, français en vouvoiement, données préservées.

## 1. Valider la V1 sur appareil

- Installer l'IPA V1 via SideStore, ouvrir Cadence une fois, puis vérifier pas à pas :
  - recherche « Cadence » dans Raccourcis : les cinq actions apparaissent ;
  - phrases Siri exactes du README et des Réglages ;
  - widget grand et moyen : liste du jour et à venir, dates lisibles ;
  - cocher une tâche depuis le widget, rouvrir l'app, tâche terminée dans l'Archive ;
  - boutons Écrire, Dicter, Photo du widget ouvrant la capture dans le bon mode ;
  - Réglages → Widgets et Siri : état « liste synchronisée » et identifiant de partage affiché.
- Si les métadonnées App Intents manuelles sont rejetées par le système, itérer sur le format à partir du constat réel — ou basculer vers un build Xcode qui les génère officiellement. Ne pas empiler de champs devinés.
- Vérifier sombre et clair, Dynamic Type aux tailles extrêmes, VoiceOver sur les parcours complets, Réduire les animations.

## 2. Mesurer les moteurs, puis décider

- Mesurer sur les appareils cibles : latence Apple Foundation Models à froid et à chaud, latence LFM3 Q4_K_M, taux de repli déterministe, qualité du français sur un corpus de captures réalistes anonymisées.
- Constituer un corpus d'évaluation français versionné (structures variées : dates gouvernantes, sujets coordonnés, brouillons, listes, rendez-vous) et noter chaque moteur dessus. Le banc actuel prouve les garde-fous ; il ne note pas les modèles.
- Ne changer de modèle local qu'après ce banc sur appareil. Pistes connues à réévaluer alors : modèles 3-4B quantifiés plus lourds (téléchargement supérieur à 2 Go à justifier), licence Apache 2.0 contre LFM Open License.
- Traiter la licence LFM avant toute commercialisation à grande échelle ; choisir et ajouter la licence du code Cadence.

## 3. Durcir l'extraction française

- Étendre le banc d'extraction à chaque nouvel échec réel : expressions de dates, récurrences (« tous les lundis »), durées, lieux, personnes, négations, corrections (« non, plutôt jeudi »).
- Décider du sort des récurrences : aujourd'hui non gérées comme telles. Si elles entrent, elles entrent complètement — modèle de données, rappels, widget, édition — pas en demi-option.
- Améliorer les brouillons et les notes : fidélité du résumé, ton du message prêt à envoyer, sans jamais inventer de contenu.
- Garder le prompt court et partagé ; toute règle ajoutée doit gagner sa place contre un cas de test.

## 4. Siri AI et intégrations système

- App schemas iOS 27 (`@AppIntent(schema:)`, entités note/dossier) dès qu'une chaîne de build fournit le plugin de macros `AppIntentsMacros` — SDK complet ou xtool mis à jour. Vérifier la disponibilité réelle de Siri AI selon les régions avant de promettre quoi que ce soit.
- Annotations d'entités à l'écran et résultats chaînables enrichis, si l'usage le justifie.
- Spotlight : indexation des cartes cherchables, dans le respect du 100 % local.
- Partage entrant : extension de partage et glisser-déposer de texte ou d'image vers Cadence, même chemin de tri.

## 5. Produit, sans trahir le concept

- Recherche dans l'Archive enrichie (dates, natures, captures sources) si le volume réel le demande.
- Export Markdown enrichi et import de sauvegarde locale, toujours sans compte ni cloud.
- Rappels plus fins seulement s'ils restent lisibles : un seul endroit par information.
- Aucune synchronisation cloud, aucun compte, aucune télémétrie sans décision produit explicite et réécriture assumée du concept.

## 6. Distribution

- Projet Xcode versionné à côté du package, pour un build officiel reproductible et des métadonnées App Intents générées par l'outil d'Apple.
- CI : banc d'extraction et build release zéro warning à chaque changement.
- Captures et page de présentation dans l'identité noir/blanc/jaune, sans promesse de vitesse non mesurée.
- App Store seulement après validation appareil, licences réglées et politique de confidentialité alignée sur le 100 % local.
