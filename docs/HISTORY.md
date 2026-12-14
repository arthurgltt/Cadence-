# Historique interne condensé — de la v1 de prototype à la v32

Cadence a été prototypée en vingt itérations rapides, chacune testée sur iPhone réel et corrigée à partir de captures, de vidéos et de retours d'usage. La **V1 publique (1.0.0)** correspond à l'itération interne **v20**, rebasée proprement. Les commentaires `v2`…`v20` dans le code renvoient à cette histoire : ils marquent les endroits où une régression a déjà eu lieu.

## Genèse

Le concept validé dès le départ : un « chef de cabinet 100 % local » pour personnes actives. On décharge en vrac — voix, texte, photo — et l'IA embarquée structure en tâches datées, rendez-vous, brouillons et résumés, sans compte ni cloud. Direction produit fixée tôt et jamais reniée : **un seul modèle performant, rapide et léger, avec un bon prompt système** ; le déterministe en garde-fou et en repli, jamais en raccourci qui devine.

## v1 → v7 : le cœur et les particules

- **v1** : llama.cpp Metal, extraction contrainte par grammaire GBNF, voix, OCR Vision, onboarding/Aujourd'hui/Capture/Actions/Réglages. Bon début, trop de friction, interface trop simpliste.
- **v2** : capture en deux gestes, identité monochrome, orbe signature, brief déterministe. Demande fondatrice : la note se désintègre « comme par les pierres de l'infini » puis se recompose à l'endroit voulu.
- **v3** : désintégration en particules vers l'emplacement exact de la première carte ; passage à LFM3-1.7B ; garde-fous anti-invention ; dictée durcie.
- **v4** : capture unique depuis le bouton central, Archive remplace le Flux, constellation de fragments en lévitation.
- **v5** : raisonnement en vrai flottement sans rectangle opaque, barre symétrique, extraction par sujet enfin juste. Vision précisée : tout se décompose en particules qui s'organisent dans un coin, sans texte bloquant, puis se recomposent directement à l'endroit voulu.
- **v6** : essaim dans le coin supérieur, aucun texte brut, rien ne bloque, recomposition aux emplacements exacts. Validé avec enthousiasme.
- **v7** : nid intégré dans l'en-tête, micro-libellé « Cadence trie… », barre capsule Liquid Glass. Retours : note parasite « Pour », tri à ramener vers 1 à 3 secondes, verre plus élaboré.

## v8 → v12.2 : vitesse, fiabilité, design galet

- **v8** : Apple Foundation Models en priorité, LFM3 allégé en Q4_K_M, garde-fou anti-parasite, barre en verre élaboré. Un bug d'URL de modèle (révision Hugging Face tronquée) a bloqué le téléchargement : corrigé en v8.1 avec onboarding non bloquant.
- **v8.1 → v9** : régression franche — barre catastrophique, saccades, tri faux sur les notes date-d'abord. Le chemin rapide déterministe, confiant à tort, a été **supprimé** : un seul moteur, prompt système partagé, animations permanentes au repos supprimées.
- **v10** : tri bloqué une trentaine de secondes. Cause : un timeout par `withThrowingTaskGroup` qui attend les tâches annulées. Nouvelle échéance dure `Deadline.run`, dépôt garanti, diagnostic « Dernier tri ». Mais le repli déterministe déposait à la place du modèle, avec des dates fausses.
- **v11** : prompt raccourci avec table de dates copiable, budgets réalistes, préchauffage, île de tri au-dessus de la barre. Restaient des regroupements de sujets coordonnés au titre brut.
- **v12** : design organique « galet », extraction réparée sur les cas coordonnés. **v12.1** : retour des particules dans ce design, bannière de téléchargement compacte. **v12.2** : particules de complétion convergeant sur l'icône Archive, cascade des cartes, morphing de case. Validé : « c'est très bien ».

## v12.3 → v18 : moteur Apple explicite, noir/blanc/jaune, finitions

- **v12.3** : moteur Apple intégré explicite et prioritaire, aucune bannière de téléchargement quand il est disponible, modèle local en secours optionnel, français accepté quelle que soit la région.
- **v13** : inspirations SwiftPieces réimplémentées — Touch Grid, capture en verre liquide à bulles, Done Sinks combiné aux particules. Jugé excellent.
- **v14** : identité noir/blanc/jaune léger, panneau d'appui long en verre, notes cochées disparaissant vers l'Archive avec annulation.
- **v15** : dictée réécrite en machine à états, swipe de suppression sur toutes les cartes, dissolution façon Thanos. Animation jugée pas assez élaborée, gros élément central à retirer.
- **v16** : dissolution organique en centaines de grains aux couleurs de la carte, état vide épuré, bulles de swipe, Reporter à demain, anneau Annuler. Rejetée : animation incorrecte, bouton qui se superpose, annulation à revoir entièrement.
- **v17** : panneau clippé dans l'espace libéré, dissolution synchronisée, annulation exacte à horloge unique. Rejetée après vidéo : disparition pas naturelle, boutons d'action sans effet, dictée qui crashait encore.
- **v18** : disparition naturelle sans masque ni front, boutons réparés (l'overlay de fermeture recouvrait les actions et avalait les taps), barre du bas professionnelle en capsule de verre, dictée réduite au seul chemin fiable `SFSpeechRecognizer`, tri simplifié en île calme. Validée : « tout est parfait sur les modifications, on approche d'un résultat vraiment satisfaisant ».

## v19 → v20 : widgets, Siri, partage réel

- **v19** : extension widget réelle, cinq App Intents avec phrases françaises, entité tâche cherchable, contrôle Capturer, liens profonds, scroll Archive corrigé. Limite assumée : app schemas Siri AI impossibles sans le plugin de macros du SDK complet.
- Retour v19 : Siri ne trouve aucune action, Raccourcis est vide, le widget n'a pas de liste et reste sur son message d'accueil.
- **v20** : causes identifiées et corrigées. Métadonnées App Intents générées à la main et injectées dans l'app et l'extension ; App Group résolu dynamiquement après réécriture SideStore ; widget grand/moyen en vraie liste interactive avec boutons Écrire/Dicter/Photo ; état de partage mesuré dans les Réglages.
- **V1 publique** : la v20 rebasée en 1.0.0 (build 1), code nettoyé de toute donnée personnelle, documentation complète pour reprise par d'autres développeurs et modèles IA.

## v21 → v31 : refontes, monochrome, glyphes, baleine

Après la V1 publique (v20 interne), onze itérations testées sur iPhone réel :

- **v21 « le fil du jour »** : navigation Aujourd'hui / Le Fil / Archive, dock de verre, icônes animées. Critique externe : décisions avant décoration, redondances, Réglages « notes de dev ».
- **v22** : barres colorées supprimées, types réels (note, idée, liste, tâche, événement), Bibliothèque, passage source visible, diagnostic derrière appui long.
- **v23** : deux pages Écrire/Notes papier/vermillon, déduplication par mise à jour, passage source exact surligné. Rejetée : perte des particules et de la suppression consumée — gains gardés, direction abandonnée.
- **v24** : orbe, dôme, étoiles, sons générés. Rejetée visuellement.
- **v25** : minimalisme monochrome radical, blanc/gris/noir uniquement, SF, soustraction. Jugée trop basique, trop d'onglets.
- **v26 (one shot)** : deux onglets Jour/Notes, Capturer bourgeonnant, ressources HIG / WithAnimation / SwiftPieces réimplémentées. Design validé.
- **v27** : scène de glyphes ASCII, courant ondulant, recomposition à l'emplacement exact de la ligne.
- **v28** : fond de caractères teintés, bulle de saisie flottante. Gros problèmes de stabilité : rectangle noir, spinner coincé, bulle mal ancrée.
- **v29** : stabilité — navigation plein écran, fond statique dérivant, pull-to-refresh supprimé, bulle ancrée au clavier. Validée.
- **v30** : un seul motif, un koï en caractères ; formation précalculée et gelée. Koï jugé moche et pas animé.
- **v31 (31.0.0 build 35, version publiée avant Codex v32)** : baleine ASCII animée adaptée d'ASCII Lab (MIT, © 2026 Aleksandr Sapozhkov), smooth poussé partout, formation des caractères aux positions CoreText réelles du titre.

## Codex v32 — interface et fluidité

- **Fond repensé après retour utilisateur** : la grande forme de baleine est retirée de l'interface courante. Elle devient un courant de rubans fins et de glyphes discrets, sans objet figuratif, avec des teintes désaturées et peu de contraste.
- **Animations et icônes** : états pleins pour les deux onglets, remplacement animé des symboles, micro-retour du bouton de capture, pressions plus douces et particules pilotées localement au lieu de réévaluer la racine à chaque étape.
- **Ergonomie** : libellé et effacement de recherche plus clairs, cible de ligne complète pour les réglages simples, commandes de fermeture agrandies, texte de capture adaptable à Dynamic Type et transparence réduite prise en charge.
- Aucun changement au tri local, à l'extraction, aux modèles ou au format des données. Version de travail sur la branche Codex v32 ; à valider sur iPhone. Aucun build ni essai sur appareil exécuté pour cette itération.

État de la V1 publique : design monochrome deux onglets, bulle de saisie, extraction 173/173, build release zéro warning, IPA non signé pour SideStore. Widgets/Siri : métadonnées injectées, découverte sur appareil toujours à confirmer. Aucune licence de code Cadence incluse pour l'instant.

## Leçons durables

1. Un raccourci déterministe confiant dépose des erreurs plus vite que le modèle ne dépose des vérités. Garde-fou oui, devin non.
2. Une échéance qui attend le perdant n'est pas une échéance. Abandonner, déposer, diagnostiquer.
3. Le modèle ne calcule pas les dates ; le code les résout, le modèle les copie.
4. Sans métadonnées App Intents dans le bundle, les intents n'existent pas pour le système — même s'ils compilent.
5. Un App Group déclaré n'est pas un App Group accordé après re-signature. Résoudre l'identifiant réel et afficher l'état mesuré.
6. Deux chemins de dictée valent zéro chemin fiable. Un seul, durci, avec un message honnête en cas d'indisponibilité.
7. Rien de permanent au repos : la fluidité est une fonctionnalité.
8. Chaque retour d'usage devient un cas de régression dans le banc d'extraction ou une règle dans AGENTS.md.
