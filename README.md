# Cadence

Chef de cabinet 100 % local pour iPhone. L'utilisateur décharge en vrac
(voix, texte, photo) ; Cadence organise et range immédiatement, sans
validation ni attente. Aucun compte, aucun cloud : tout vit sur l'appareil.

## Codex v32 — courant typographique, gestes précis, rythme fluide

Itération de finition dédiée aux retours sur le fond, les icônes,
les animations et l'ergonomie. Elle retire la baleine de l'interface
courante : trois rubans très fins et un courant de glyphes discret
occupent le fond sans former de grande illustration. Les teintes
restent douces et réservées à l'arrière-plan.

- Les onglets Jour et Notes ont chacun une icône SF pleine à l'état
  actif, avec transition de symbole et rebond léger à l'arrivée.
  Le bouton de capture passe du plus à la croix, le bouton Réglages
  pivote légèrement et les pressions sont moins sèches.
- Les vols de glyphes animent leur propre chronologie à 60 ips avec
  cache de sprites ; la racine n'est plus réveillée 42 fois pour
  avancer chaque vol. Le fond est plafonné à 30 ips et réduit ses
  variantes de cache.
- La recherche annonce son rôle, le vide de résultats offre un
  effacement direct, les commandes tactiles principales mesurent
  au moins 44 points et la saisie suit Dynamic Type.
- Réduire la transparence donne des surfaces opaques ; Réduire les
  animations conserve des transitions calmes. Les lignes simples de
  réglages basculent aussi au toucher du libellé et de la ligne.
- Le tri local, les données, la capture et les modèles ne changent pas.

Version de travail **Codex v32**, branche `codex/cadence-v32-premium`.
À valider sur iPhone : aucun build ni essai sur appareil n'a été fait
pour cette itération.

## v31 — baleine ASCII animée (historique, remplacée en v32)

Retour v30 : koï « assez moche et pas animé », coupé aux
bords ; trouver des bibliothèques de ce design animé ou
« prends directement la baleine ». Fluidité beaucoup
mieux, à optimiser encore ; texte formé encore mieux pile
à l'emplacement de la note.

- **Bibliothèque : ASCII Lab** (sapozhkov/ascii-lab-public),
  code et modèles sous **licence MIT, © 2026 Aleksandr
  Sapozhkov** ; vidéos et images de prévisualisation sous
  CC BY 4.0 — aucune copiée. Le motif adapte leur
  « 09 · Whale Breach » : profil axial de la baleine à
  bosse de `whale_scene/model.py` (stations et
  demi-profondeurs), rendu ASCII par densité et bord
  lumineux, océan de caractères. Rendu 2D, teintes et
  composition adaptés à Cadence ; attribution aussi dans
  `Views/GlyphBackground.swift`. WithAnimation premium non
  copié, comme toujours.
- **Baleine animée pour de vrai** : courbure de la
  colonne, roulis et tangage lents, queue fourchue qui
  bat, longue nageoire pectorale de baleine à bosse qui
  balaie, œil net, plis de gorge, caractères dont la
  densité respire, océan d'écume discret en bas. Entière
  dans l'écran, marges réelles, jamais coupée. Teintes
  désaturées sable → violet fumé → bleu-gris, seul endroit
  coloré. Reconnaissabilité validée par rendu ASCII du
  modèle avant intégration.
- **Rendu stable** : Canvas à 12 ips comme le terminal
  d'ASCII Lab, grille bornée, glyphes en cache, aucun
  layout par frame. Pause pendant scène, bulle, détail,
  arrière-plan ; statique en Reduce Motion, économie
  d'énergie et chauffe ; clair/sombre.
- **Formation parfaite** : positions des caractères par
  CoreText, le moteur de SwiftUI — crénage, ligatures et
  retours à la ligne réels au lieu d'avances approchées.
  Espaces et remplissage éteints avant la pose, aucun
  point visible sur le titre formé. Taille finale quantifiée
  au demi-point pour suivre Dynamic Type exactement.
  Crossfade invisible, aucun saut, aucun double texte,
  échéance idem.
- Version 31.0.0 build 35, build release zéro warning,
  extraction verte, métadonnées App Intents injectées et
  vérifiées dans l'IPA, données préservées.

## v30 — un koï en caractères, formation super stable

l'utilisateur aime vraiment beaucoup la v29. Deux demandes : de
vrais dessins reconnaissables sur le fond de caractères
(poissons ou fleurs, exemples), et la fin des légères
pertes de stabilité pile quand les caractères se forment à
l'emplacement de la note.

- **Un seul motif : un koï.** Correction de l'utilisateur : « ou »,
  pas les deux. Le koï prolonge le courant de glyphes du
  tri et la baleine de référence — la matière typographique
  nage — là où des fleurs figeraient le fond en jardin.
  Construction géométrique explicite, pas de bruit : colonne
  vertébrale courbe, profil d'épaisseur, queue fourchue à
  deux lobes, dorsale striée, pectorale, pelvienne, arc
  d'ouïe creusé, œil en trou cerclé, écailles en arcs.
  Densité selon la forme, rampe `. : - = + * # % @`, contour
  renforcé, teintes désaturées sable → violet fumé →
  bleu-gris, seul endroit coloré. Diagonale basse, tête à
  droite, atténuation douce derrière les lignes du haut,
  aucun rectangle. Reconnaissabilité vérifiée par rendu
  ASCII du même modèle géométrique avant intégration.
- **Nage stable** : deux phases de courbure pré-rendues en
  Canvas statiques, fondu croisé GPU lent (3,6 s) + dérive
  par translation (26 s). Aucun recalcul de densité en
  continu. Pause pendant scène, bulle, détail, arrière-plan ;
  statique en Reduce Motion, économie d'énergie, chauffe.
- **Formation super stable** : causes des micro-saccades à
  la pose trouvées et gelées avant la formation. Positions
  d'échéance recalculées à chaque frame (police, mesures,
  découpage) → cache. Morphose de taille × alphas créant
  des centaines de sprites neufs en pleine pose →
  quantification (tailles entières, 8 alphas) + préchauffage
  étalé pendant la séparation. Cibles exactes préparées
  pendant la séparation, après défilement et mesure ; la
  formation ne fait plus qu'interpoler et dessiner en cache.
  Cadres gelés dès la recomposition (préférences ignorées,
  dernier instantané fait foi), liste sans animation
  d'items pendant la scène, transition de ligne en fondu
  pur, voile déjà à sa valeur de formation, pulse du dock
  après le fondu croisé, étiquette de phase statique,
  anneau du toast à 10 ips, budget glyphes 48–84.
  Atterrissage exact et naturel conservés.
- Version 30.0.0 build 34, build release zéro warning,
  extraction 173/173, métadonnées App Intents injectées et
  vérifiées app + widget, données préservées.

## v29 — stabilité, aucune nouvelle fonction

Retour utilisateur v28 : gros problème de stabilité, immense
rectangle noir au centre, bulle collée en haut.

- **Rectangle noir tué à la cause** : la pile de navigation
  ne couvrait que la zone centrale et son fond opaque
  système masquait le courant de caractères entre l'en-tête
  et le dock. Elle enveloppe désormais tout l'écran, le fond
  teinté traverse Jour et Notes uniformément.
- **Fond allégé agressivement** : Canvas statique dessiné
  une fois, dérive lente par translation GPU. Plus de
  recalcul de densité 15 fois par seconde. Statique en
  Reduce Motion, économie d'énergie et chauffe, en pause
  pendant scène, bulle et détail.
- **Spinner coincé supprimé** : le pull-to-refresh, inutile
  sur Jour, laissait son indicateur au centre. Retiré ; la
  recherche reste à un tap sur la loupe.
- **Bulle ancrée au clavier** : la hauteur du clavier était
  comptée deux fois (zone sûre SwiftUI + observateur
  manuel), ce qui collait la bulle en haut. Observateurs
  clavier supprimés, placeholder natif du champ système,
  plus de curseur sur la première lettre.
- **Cadres mesurés seulement pendant la scène**, préférences
  dédupliquées : la racine ne se réévalue plus à chaque
  défilement.
- **Scène bornée** : chien de garde 12 s, lignes masquées
  toujours restaurées, budget glyphes réduit (55–110),
  voile de scène allégé.
- Version 29.0.0 build 33, build release zéro warning,
  extraction 173/173, métadonnées App Intents injectées et
  vérifiées app + widget, données préservées.

## v28 — fluidité, fond de caractères teintés, bulle de saisie

Retour utilisateur v27 : animation qui frise, recomposition pas
parfaitement à l'endroit de la note, arrière-plan de
caractères teintés absent, saisie à repenser en bulle.

- **Frise corrigée à la cause** : les glyphes résolus sont
  mis en cache (layout de texte fait une fois par caractère /
  taille / couleur quantifiée), slots et caractères
  précalculés, budget resserré (85–150), rendu plafonné à
  60 ips, aucune allocation chaude dans la boucle, fond mis
  en pause pendant la scène.
- **Atterrissage exact** : cadres réels du titre et de
  l'échéance mesurés, positions de caractères calculées avec
  les métriques réelles SF 17 (Dynamic Type, retour à la
  ligne par mots reproduit), taille finale = taille du
  titre, stagger dans l'ordre de lecture, fondu croisé
  glyphes ↔ ligne au même endroit, aucun saut.
- **Arrière-plan signature** : courant de caractères ASCII
  diagonal, esprit baleine de caractères sans copie, teintes
  désaturées bleu-gris / violet fumé / sable — seul endroit
  coloré, interface noir/blanc/gris. Densité faible, atténué
  derrière le contenu, plus présent dans les vides, 15 ips,
  statique en Reduce Motion / économie d'énergie, pause en
  arrière-plan. Clair et sombre adaptés.
- **Bulle de saisie** : un tap sur + ouvre la bulle Écrire
  née du bouton par morphing liquide, curseur actif, hauteur
  adaptative, Dicter/Photo/Scanner intégrés, envoi en cercle
  d'encre, fermeture par glissement bas / tap extérieur / ×.
  Appui long sur + : les modes bourgeonnent. À l'envoi, la
  bulle se contracte et les caractères s'en échappent.
- Version 28.0.0 build 32, build release zéro warning,
  extraction 173/173, métadonnées App Intents injectées et
  vérifiées app + widget, données préservées.

## v27 — scène de glyphes, recomposition exacte

l'utilisateur aime le design v26 ; défaut à tuer : la feuille figée
« Cadence trie… » avec le texte intact et un immense vide.
Inspiration WithAnimation visitée pièce par pièce (ASCII
Jellyfish, ASCII Background, Bottom Arc Tab, Particle Burst,
Metaball/Twinkling/Moving Particles, Type Fold, Spring Text,
Thinking Text, Glass Drag, Paper Shredder — principes
seulement, premium ni acheté ni copié) : la baleine de
caractères devient un courant typographique monochrome.

- **Envoi** : la feuille se replie immédiatement, aucun écran
  mort. Les caractères réels de la capture se détachent de
  leur place dans le bloc de texte.
- **Chargement** : glyphes blanc/gris (`@ # % * + = : .` et
  lettres source mélangées) en courant ondulant à densité
  variable, Canvas + TimelineView, budget adaptatif
  (120–215 glyphes selon thermique/économie d'énergie),
  durée calée sur le moteur réel (minimum lisible 1,25 s,
  plafond 9,5 s, jamais figé). Toucher la scène la passe.
- **Compréhension** : le courant se sépare en un courant par
  note ; les glyphes nés dans le passage source d'une note
  rejoignent son courant. Étiquette de phase discrète
  (« Cadence trie… », « 3 notes… », « Rangement… »).
- **Recomposition exacte** : navigation Jour/Notes, défilement
  doux vers la ligne, cadres mesurés par PreferenceKey dans
  l'espace de la racine, chaque courant vole et se dépose à
  l'emplacement réel de sa ligne — titre caractère par
  caractère, échéance à droite, révélation de la ligne en
  synchronie, pulse de pose, son/haptique d'atterrissage,
  dock qui pulse. Ligne hors écran : défilement, puis
  sous-groupes visibles ; repli honnête sur l'onglet si le
  cadre reste introuvable. Lignes masquées (mais mesurables)
  jusqu'à leur révélation.
- **Toutes les animations raffinées** : bourgeonnement en arc
  liquide, icônes bounce, transition d'onglet directionnelle,
  ouverture capture en cascade, dictée en onde de glyphes au
  niveau réel de la voix, scan photo en bande de glyphes,
  coche sink, suppression en caractères du titre qui se
  consument (Paper Shredder), vol de complétion en glyphes,
  Reporter son/haptique, recherche reflow, détail en zoom
  matched, switches liquides qui s'étirent, toast en ressort.
  Rien de permanent au repos.
- **Accessibilité** : Reduce Motion = fondu propre avec
  navigation et révélation ; VoiceOver annonce le tri et le
  résultat (toast) ; annulation exacte inchangée.
- Version 27.0.0 build 31, build release zéro warning,
  extraction 173/173, métadonnées App Intents injectées et
  vérifiées app + widget, données préservées.
  SDK Darwin réinstallé après redémarrage VM (proxychains
  récupéré en .deb direct, apt système bloqué).

## v26 — deux onglets, vivant mais monochrome (one shot)

Retour : v25 trop basique, trop d'onglets. Ressources visitées
et appliquées pièce par pièce, réimplémentation maison, aucun
achat, aucun code copié : Apple HIG (contenu héros, verre en
navigation seulement, SF, cibles 44, symboles signifiants),
WithAnimation (Bottom Arc/Bounce Tab, Twinkling/Metaball
Particles, Paper Shredder — principes seulement, premium non
copié), SwiftPieces MIT + Commons Clause (Floating Dock, Glass
Quick Add/Action Menu, Done Sinks, Undo Pill, Pull to Search,
Filter Reflow, Section Fold, Liquid Switch).

- **Deux onglets seulement** : Jour (retards, aujourd'hui et à
  venir groupés par date : En retard / Aujourd'hui / Demain /
  jour nommé) et Notes (sans date, recherche, Terminées
  repliée). Réglages en engrenage discret en haut à droite.
- **Dock flottant** de verre monochrome resserré (308 pt max),
  indicateur d'encre liquide qui glisse en ressort
  (matchedGeometry), icônes bounce au pulse d'atterrissage.
- **Capturer bourgeonne** : le + tourne en × et fait naître
  Écrire / Dicter / Photo / Scanner en bulles de verre
  décalées, haptique et son, actions VoiceOver directes.
- **Tri signature vivant** : particules scintillantes
  (Twinkling), essaim relié par filets métaball, vol vers Jour
  ou Notes, dock pulse, pilule Annuler avec anneau qui se vide
  sur l'horloge unique de 6 s (Undo Pill).
- **Lignes** : titres sur deux lignes (plus de troncature
  mathématiques/sciences), coche dessinée, barré, sink vers
  Terminées, swipe Reporter/Supprimer, suppression en grains
  (Paper Shredder), annulation exacte. Recherche par tirage
  (Pull to Search) + Filter Reflow, Terminées en Section Fold
  chevron rotatif, section « Sans date » nommée.
- **Réglages** : Liquid Switch monochrome, curseur en ressort.
- **Grammaire corrigée à la source** (capture v25) : sujet déjà
  élidé (« d'anglais ») ne donne plus « Évaluation de
  d'anglais » ; titre modèle fautif normalisé sans casser
  « sciences de l'ingénieur » ; liste à virgules : le premier
  sujet hérite de la date en queue (« Évaluation d'histoire,
  d'anglais et d'allemand pour jeudi » → histoire datée jeudi,
  plus d'historique sans date dans Notes). Banc d'extraction
  étendu : 173/173.
- **Siri/widgets** : destination « Jour » (raw `write` conservé
  pour compatibilité métadonnées), liens profonds historiques
  inchangés, métadonnées réinjectées et vérifiées app + widget.
- Version 26.0.0 build 30, build release zéro warning, données
  préservées, .

## v25 — minimalisme monochrome radical

l'utilisateur a rejeté la v24 (« design atroce ») : soustraction avant
tout, aucune couleur, nuances de blanc/gris/noir seulement.
Recherche appliquée : Things/Drafts (SF système, hiérarchie par
poids et espace, chrome invisible), HIG iOS 26 (contenu héros,
verre uniquement en navigation, grille 8, cibles 44), Nothing
(monochrome fonctionnel), Rams (less but better, aucun ornement).

- **Supprimé sans pitié** : orbe dorée, dôme prune, étoiles,
  orbites décoratives, jaune/or/prune/rose/vermillon, serif,
  gros titres, halos, dégradés colorés, états vides centrés
  théâtraux, sous-titres redondants, rouge système des dialogues
  de suppression. `Atmosphere.swift` devient `Particles.swift`.
- **Système** : noir #0A0A0A / blanc #FAFAFA, gris dérivés de
  l'encre, clair blanc/gris/noir également sobre. SF uniquement :
  titre de lieu 28 semibold, lignes 17 regular, échéance 13 gris
  à droite (encre semibold si retard ou aujourd'hui), marges 20,
  grille 8, filets 10 %, deux bords gauches.
- **Navigation** : Aujourd'hui / À venir / Notes / Réglages,
  Capturer cercle plein d'encre au centre (blanc sur noir en
  sombre, noir sur blanc en clair), dock de verre gris fin,
  labels 10, actif en plein d'encre, inactif gris, même symbole
  actif/inactif. État vide : une ligne alignée à gauche,
  prochaine échéance en ligne secondaire jamais tronquée.
- **Capture** : feuille simple fond uni, texte SF 20, icônes
  fines micro/photo/scanner, envoi monochrome, point de tri
  minuscule de 6 pt.
- **Signature conservée, monochrome** : particules blanc/gris
  fines, désintégration, orbite discrète autour du point de tri,
  vol vers l'onglet destination, suppression en grains gris,
  complétion vers Notes. Sons/haptiques v24 conservés discrets,
  réglages Sons/Ambiance inchangés.
- **Icône** : trois lignes blanches sur noir, la dernière se
  désintègre en points gris — monochromie vérifiée pixel par
  pixel. Widget monochrome, liste SF claire, Écrire en aplat
  d'encre. Tuile Raccourcis `grayBlue` : le système n'offre
  aucun gris pur, c'est la teinte la moins colorée.
- Types, déduplication, passage source surligné en gris,
  réglages épurés, Siri et données préservés.
- Extraction 164/164, build release zéro warning, version
  25.0.0 build 29, IPA 19 322 027 octets, MD5
  `0f8da278bf231d40b019facb9a065c09`, extension widget et
  métadonnées App Intents (6 actions, 18 phrases) vérifiées
  dans l'IPA. Compilé ici, non exécuté sur l'iPhone de l'utilisateur.
  Rien poussé sur GitHub.

## v24 — notre base, orbe et particules, sons générés

l'utilisateur a rejeté la direction deux pages de la v23 : plus de lien
avec notre base, particules et suppression disparues, navigation
moins pratique. Inspiration artistique Mitwa AI (orbe lumineuse,
sphère-horizon, orbites fines, dégradés prune doux, vibrations et
sons soignés) — aucun asset, texte, musique ou écran copié.

- **Navigation retrouvée** : Aujourd'hui / À venir / Notes,
  Capturer orbe au centre du dock, Réglages dans le dock. Labels
  courts jamais tronqués, dock verre sombre lisible, icônes
  animées signifiantes, sous-titres en vraies valeurs.
- **Identité** : noir profond/blanc, jaune historique devenu
  lueur dorée #E9C46A (Capturer, actif, échéances, particules),
  prune/rose uniquement dans l'horizon. Clair = aube pâle, même
  horizon. Orbe Cadence en en-tête, respiration subtile,
  horizon + étoiles rares en capture et états vides. Icône
  refaite : orbe sur horizon.
- **Particules signature restaurées** : capture désintégrée,
  essaim en orbite autour de l'orbe pendant le tri sans bloquer,
  passages détachés, vol de particules vers l'onglet destination
  réel avec pulse ; complétion en particules vers Notes ;
  suppression qui se consume en grains synchronisés, annulation
  exacte 6 s. Swipe Reporter/Supprimer sans chevauchement.
- **Sons 100 % générés dans le code** : grains de synthèse pour
  capture, orbite, atterrissage, coche, suppression, navigation.
  Ambiance générative douce optionnelle. Réglages Sons (activés
  par défaut, catégorie ambient : muets en silencieux, ne coupent
  pas la musique) et Ambiance (désactivée par défaut). Haptiques
  chorégraphiées synchronisées, réglage existant respecté.
- **Gains conservés** : types réels, déduplication par mise à
  jour, passage source exact surligné dans le détail, réglages
  épurés, diagnostic discret, widgets/Siri adaptés, données
  préservées.
- Extraction 164/164, build release zéro warning, version
  24.0.0 build 28, IPA 19 484 356 octets, MD5
  `6c4611a0b1e924cb31b3cedb5143ae4f`, extension widget et
  métadonnées App Intents (6 actions, 18 phrases) vérifiées
  dans l'IPA. Compilé ici, non exécuté sur l'iPhone de l'utilisateur.
  Rien poussé sur GitHub.

## v23 — deux pages, papier et vermillon, le tri visible

Critique Claude sur captures v22, appliquée par remplacement, pas
par ajout : Aujourd'hui, Le Fil et Bibliothèque étaient trois
filtres de la même liste ; il n'en reste que deux pages.

- **Écrire** : écran d'ouverture, page papier, curseur actif,
  clavier levé. Dicter, Photo, Scanner en icônes seules au-dessus
  du clavier, un seul envoi. Ni cadre, ni feuille modale, ni titre.
- **Notes** : une seule liste — aujourd'hui et retards, puis par
  date, puis sans date, Terminées repliée, À valider en tête si
  le réglage l'exige. Swipe horizontal entre les deux pages,
  en-tête « Écrire Notes » (actif plein, autre à 35 %), Réglages
  en icône en haut à droite de Notes.
- **Tri signature** : à l'envoi, un fin balayage vermillon parcourt
  le texte, les passages retenus sont surlignés, séparés par de
  fines coupures, puis se détachent en notes (spring 0,45/0,85)
  vers Notes qui pulse une fois. Page vierge, toast « N notes ·
  Annuler » 5 s, haptique léger. Le modèle renvoie le passage
  source exact de chaque note, vérifié comme sous-chaîne du texte
  avant stockage ; le détail le montre surligné dans la capture.
- **Doublons** : les notes actives (titres + échéances) sont passées
  aux deux moteurs ; le dépôt met à jour une note de même titre et
  même famille au lieu d'en créer une seconde (histoire 15 → 18 :
  une note, date corrigée). Annuler restaure l'état antérieur,
  date comprise.
- **Système** : papier chaud #F3F0E9 / #121110 (jamais noir pur),
  encre #16140F / #ECE8DF, secondaire 55 %, un seul accent
  vermillon #E4491F (balayage, échéances, case cochée). New York
  serif 20 pt pour tout ce que l'utilisateur écrit, SF 13–15 pt
  pour l'interface. Pas de cartes, marges 24 pt, filets 8 %.
  Case uniquement pour tâche/liste datées ; trait dessiné, titre
  barré en 250 ms, ligne repliée vers Terminées. Swipe natif :
  l'échéance voyage avec la ligne, jamais recouverte.
- **Réglages** : quatre lignes (Apparence, Retour haptique,
  Rappel quotidien, Valider avant de ranger). Diagnostic en appui
  long sur le titre. Le modèle de secours (1,1 Go) n'est jamais
  téléchargé sans consentement explicite : écart assumé avec la
  suggestion de téléchargement silencieux.
- **Supprimé** : barre d'onglets et dock, bouton +, île de tri,
  essaim, particules et dissolution, halo, jaune, onboarding,
  feuilles de capture, écrans Aujourd'hui/Le Fil/Bibliothèque,
  cartes, brief, badges, anneau Annuler, « depuis votre capture »
  sur chaque ligne, sections Moteur/Dernier tri/Partage/compteurs
  des Réglages, texte explicatif partout. Huit fichiers de vues
  supprimés (Capture, Today, Fil, Actions, Onboarding,
  Disintegration, Swarm, SwiftPiecesCadence).
- Extraction 164/164, build release zéro warning, version
  23.0.0 build 27, IPA 18 892 569 octets, MD5
  `1e5aea16c42e6a801734ed7a967e058c`, extension widget et
  métadonnées App Intents (6 actions, 18 phrases, pages
  Écrire/Notes) vérifiées dans l'IPA. Compilé ici, non exécuté
  sur l'iPhone de l'utilisateur. Rien poussé sur GitHub.

## v22 — décisions, soustraction, Bibliothèque

Critique Claude sur captures v21, appliquée point par point :
absence de décisions, trop de texte, redondances, architecture floue.

- **Décisions** : quatre lieux lisibles (Aujourd'hui / Le Fil /
  Bibliothèque / Réglages, labels partout, dock opaque, Capturer
  jaune au centre). Archive devient Bibliothèque partout (widget,
  Siri, deep link `cadence://library`, ancien `cadence://archive`
  toujours accepté) ; actifs groupés par type, Terminé séparé.
- **Soustraction** : barres jaunes latérales, rail et point du Fil,
  sous-titre « Tâche · date », brief qui répète la liste, état vide
  dit trois fois, paragraphes explicatifs et notes de dev des
  Réglages (version, groupe, dernier tri, compteurs, phrases Siri
  derrière un appui long sur le titre → Diagnostic) : supprimés.
  Aujourd'hui vide = une phrase, prochaine échéance en une ligne.
  En-têtes compacts qui défilent au lieu de manger l'écran.
- **Types** : note, idée, liste, tâche, événement — modèle,
  extraction Apple + LFM, validateur et repli déterministe alignés.
  Liste = éléments cochables persistés (cocher le lait ne termine
  pas les courses), éditables dans le détail. Migration : ancien
  type brouillon décodé en note, texte conservé ; ancienne tâche
  courses avec liste en détail convertie en liste cochable.
- **Source visible** : chaque ligne dit « depuis votre capture
  de 19:44 » (heure réelle, jour si pas aujourd'hui), sans répéter
  la date quand le lieu la dit déjà (colonne du Fil, aujourd'hui).
- **Tri signature** : les fragments glissent en ressort vers leur
  destination réelle (leur ligne si visible, sinon l'onglet de
  leur lieu), haptique léger à l'arrivée, toast Annuler 5 s.
  Particules seulement au service de cette scène et de la
  complétion. Springs `.smooth`/`.snappy`, matchedGeometry
  ligne → détail, cocher barre puis sort.
- **Système** : tokens uniques (couleurs, grille 8 pt, 3 tailles
  de texte, motion) dans `DesignSystem.swift`, jaune réservé à
  l'action principale et à l'état actif (toggle activé jaune,
  onglet actif jaune), serif pour les titres uniquement.
  Capture : un seul envoi, retour clavier = saut de ligne.
- Extraction 130/130, build release zéro warning, version
  22.0.0 build 26, IPA 20 901 930 octets, MD5
  `063a72128e537d01adf09219fcaa1007`, extension widget et
  métadonnées App Intents (6 actions, 17 phrases) vérifiées
  dans l'IPA. Compilé ici, non exécuté sur l'iPhone de l'utilisateur.
  Rien poussé sur GitHub.

## v21 — refonte « le fil du jour », critique à chaque passe

Demande de l'utilisateur (2026-12-14) : interface qui fait encore IA à
repenser entièrement, icônes et animations d'icônes super
importantes, navigation ergonomique et originale, niveau produit
présentable au monde entier, critique personnelle à chaque étape,
aucun bâclé. Plan « le fil du jour » validé avant code.

- **Navigation** : trois lieux Aujourd'hui / Le Fil / Archive,
  Réglages en icône dans le dock. Dock de verre flottant minimal,
  Capturer jaune au centre exact se déployant en Écrire / Dicter /
  Photo / Scanner (tap = Écrire, maintien-glisser = choix).
- **Interface éditoriale** : date héros serif, brief en phrase avec
  règle jaune, lignes nettes séparées par filets, Le Fil en
  timeline verticale à rail jaune et dates en colonne, Archive à
  recherche soulignée. Cartes-blobs, grille tactile décorative,
  disques gris, étincelles et pilule pleine encre retirés.
- **Icônes animées** : onglet actif Magic Replace + point jaune
  glissant, coche dessinée au trait, micro variable color en
  dictée, diaphragme photo qui tourne au survol, symbole du fil
  cohérent app/widget/tri, plus aucun « sparkles ».
- **Animations** : tokens motion par intention, cascade plafonnée,
  particules de complétion/recomposition reciblées sur Archive
  (onglet 2), Reduce Motion respecté, rien au repos.
- **Widgets reconstruits** : colonne des heures, fil jaune,
  nœuds-perles, cases interactives 30 pt, grand/moyen/petit/
  verrouillé/circulaire, timeline multi-entrées, modes teintés,
  VoiceOver corrigé. Partage durci : les deux formes de bundle ID
  réécrit par SideStore résolues, écritures/lectures sur tous les
  conteneurs accordés, un fichier par action en attente,
  instantané renormalisé au jour réel.
- **Siri/Raccourcis** : 6 actions, 16 phrases, nouvel intent
  Nouvelle capture, métadonnées corrigées (categoryName dans
  descriptionMetadata, sideEffect, parameterSummary), injection
  atomique vérifiée. Format toujours reverse-engineered : à
  valider sur iPhone, parameterSummary premier suspect si échec.
- **Critiques personnelles** : passe structure (drawOn inversé,
  icônes incohérentes, colonne Fil trop large corrigés), passe
  relecture (salut, commentaires faux, indices d'onglet), passe
  widgets/finition (phrase capture cassée, débordements, sparkles
  résiduels et Touch Grid mort supprimés par Void).
- Extraction 120/120, build release zéro warning, version 21.0.0
  build 25, IPA 21 239 835 octets, MD5
  `12bfe08c008db59fe6faa887f2fc58bd`, extension et métadonnées
  vérifiées dans l'IPA. Compilé ici, non exécuté sur l'iPhone
  de l'utilisateur. Rien poussé sur GitHub.

## v20 — métadonnées App Intents, widget liste, partage réel

Retour de l'utilisateur sur la v19 (2026-12-14, captures) : Siri répond
qu'aucune action Cadence n'existe, Raccourcis ne trouve rien,
widget sans liste affichant « Ouvrez Cadence une fois ».
Demande : s'appliquer, un widget qui fasse liste et prise de
notes, bien conçu.

- **Cause Siri/Raccourcis** : sans
  `Metadata.appintents/extract.actionsdata` dans le bundle, le
  système ne découvre aucun App Intent. Xcode le génère via
  `appintentsmetadataprocessor`, absent du SDK slim xtool.
  **Correctif** : métadonnées générées à la main, fidèles au
  format public vérifié (CookingSupport iOS 18.4, Myne
  Widgets, Superwhisper IPA décodée, notes intents-mcp) —
  5 actions, paramètres (texte, entité tâche, énumération
  écran), entité + requête, 14 phrases Siri françaises miroir
  de `CadenceShortcuts`, `version.json`. Sources versionnées
  dans `Resources/AppIntentsMetadata/` (app + widget),
  injection dans l'IPA par `Tools/inject-appintents.py`
  (à relancer après chaque build ; l'ajout de fichiers ne
  touche ni binaire ni entitlements, SideStore re-signe).
  `actionConfiguration` omis volontairement : forme non
  confirmée par un exemple public, noyau propre préféré.
  `updateAppShortcutParameters()` au lancement, défensif
  contre un catalogue système en cache. Toute modification
  d'intent dans `Intents.swift` doit être répercutée dans
  les métadonnées.
- **Cause widget vide** : SideStore/AltStore réécrivent l'App
  Group accordé en `group.com.cadence.app.<TEAMID>` et
  publient les identifiants provisionnés dans `ALTAppGroups`
  (Info.plist de l'app et de l'extension) ; le code v19
  cherchait l'ancien nom. **Correctif** (`CadenceShared`) :
  résolution du groupe réel — `ALTAppGroups` d'abord, suffixe
  d'équipe déduit du bundle ID réécrit ensuite, groupe déclaré
  en dernier ; premier conteneur accordé gagne, lecture de
  l'instantané sur tous les candidats. Instantané republié à
  l'ouverture, à chaque retour au premier plan et à chaque
  sauvegarde.
- **Widget liste + prise de notes** : grand (Aujourd'hui
  jusqu'à 5 lignes, À venir jusqu'à 4, dates) et moyen (liste
  du jour) avec cases interactives — terminer une tâche sans
  ouvrir l'app (action en attente dans le groupe, ligne
  retirée tout de suite, app applique et republie à
  l'ouverture ; les rendez-vous n'ont pas de case) — et
  boutons Écrire/Dicter/Photo ouvrant la capture dans le bon
  mode (`cadence://capture/write|dictate|photo`). Petit :
  prochaine échéance + Capturer + Dicter. Écran verrouillé
  rectangulaire/inline. Aperçu galerie sur données d'exemple
  élégantes, jamais de texte d'accueil tronqué. Noir/blanc/
  jaune, sombre et clair, Dynamic Type, VoiceOver.
- **Réglages Widgets et Siri** : état mesuré (liste
  synchronisée / partage prêt / capture seule), identifiant
  du groupe réellement provisionné, 5 actions, phrases à
  essayer, conduite à tenir si Siri tarde après mise à jour.
- Rien d'autre touché : extraction, moteurs, dictée, barre,
  disparition, annulation, scroll Archive intacts. Banc
  d'extraction 120/120 (commande : ajouter `Deadline.swift`
  aux sources), build release zéro warning, version 20.0.0
  build 24, IPA 20 779 688 octets, MD5
  `4e318a47134f2a24ef1f85aa4685e019`, métadonnées et
  extension vérifiées dans l'IPA final. Compilé ici, non
  exécuté sur l'iPhone de l'utilisateur : découverte Siri/Raccourcis
  et liste widget restent à valider après installation
  SideStore et une première ouverture de Cadence.

## v19 — widgets, raccourcis, Siri, scroll Archive

Demandes de l'utilisateur après validation de la v18 (2026-12-14) :
scroll Archive dans le vide entre notes, widgets, raccourcis
et actions Siri (iOS 27.3), Siri AI présent sur son iPhone.

- **Scroll** : la réserve permanente pour l'île de tri créait
  une zone de défilement dans le vide en bas d'Archive ;
  retirée (l'île éphémère recouvre temporairement, comme un
  toast système). `scrollBounceBehavior(.basedOnSize)` sur
  Archive, Aujourd'hui et Réglages : contenu court = aucun
  défilement, contenu long = bornes exactes.
- **App Intents** (`Intents.swift`) : Capturer dans Cadence
  (texte parlé/écrit → même tri local, résultat chaînable),
  Prochaine échéance, Résumé du jour, Terminer une tâche
  (entité tâche cherchable), Ouvrir Cadence
  (Aujourd'hui/Archive/Capture). Phrases françaises
  `AppShortcutsProvider` sans configuration, dialogues en
  français, cartes annotées `appEntityIdentifier` pour que
  Siri AI sache de quelle carte visible on parle.
- **App schemas Siri AI** (`notes.createNote`) : tentés,
  vérifiés dans le SDK, mais le plugin de macros
  AppIntentsMacros est absent du SDK Darwin « slim » d'xtool
  (vérifié 2026-12-14) ; compilation impossible ici, fichier
  retiré plutôt que livré cassé. Piste : SDK complet ou
  xtool incluant le plugin. Siri AI utilise en attendant
  les intents et phrases ci-dessus.
- **Widget** (`CadenceWidget.appex`, bundle
  `com.cadence.app.CadenceWidget`) : petit et moyen (journée,
  prochaine échéance, bouton Capturer), écran verrouillé
  rectangulaire et inline, noir/blanc/jaune, sombre et clair.
  Données via App Group `group.com.cadence.app` (instantané
  JSON écrit à chaque sauvegarde, timeline rechargée) ;
  entitlements embarqués dans l'app et le widget. Si
  SideStore n'accorde pas le groupe à la signature, le
  widget affiche honnêtement d'ouvrir Cadence une fois.
  Contrôle « Capturer » pour le Centre de contrôle et le
  bouton Action. Lien profond `cadence://capture|today|archive`.
- **Pièges xtool rencontrés** : sans `-all_load`, le stub
  d'extension ne référence aucun symbole et l'appex part
  vide (49 Ko) ; l'application des entitlements échouait
  alors (« Can't find free space of LoadCommands »). Avec le
  code réel (356 Ko), entitlements app + widget acceptés.
- Réglages : section « Widgets et Siri », phrases à essayer,
  état réel du partage. Banc d'extraction 120/120, build
  release zéro warning, version 19.0.0 build 23.
- Sources : doc xtool (extensions Foundation), interfaces
  AppIntents/WidgetKit du SDK iPhoneOS 27.3 installé,
  https://sharpskill.dev/fr/blog/ios/app-intents-siri-shortcuts-automatisation-ios-avancee
  (limites Siri AI tiers : Developer Preview, UE).

## v18 — corrections profondes, barre professionnelle

Retour de l'utilisateur sur la v17 (2026-12-14, capture + vidéo) :
animation de disparition « pas du tout naturelle » (masque en
coin jaune, voisines superposées, brief en double fondu),
boutons Supprimer/Reporter sans action, barre du bas à
repenser complètement, dictée qui crashe toujours, réflexion
du tri « bof » à simplifier.

- **Disparition naturelle** : masque/front/lueur supprimés.
  La carte se contracte légèrement (0,985), s'efface en fondu
  et flou en 0,55 s pendant que des grains fins aux couleurs
  de la carte dérivent (suppression) ou convergent dans
  l'Archive (complétion). Liste refermée en un mouvement,
  brief remplacé en place sans double fondu, annulation exacte.
- **Boutons réparés** : cause trouvée — l'overlay « toucher
  pour refermer » appliqué après `.offset` gardait le cadre
  d'origine de la carte et recouvrait Reporter/Supprimer,
  avalant les taps. Il voyage maintenant avec la carte.
  Terminer/Rouvrir tappable aussi (swipe droite partiel),
  retour de pression sur toutes les actions.
- **Barre du bas professionnelle** : capsule de verre net
  64 pt, pilule de sélection pleine encre qui glisse,
  Capturer en cercle parfait jaune 52 pt au centre exact,
  long-press conservé. Fini le blob approximatif.
- **Dictée, stratégie changée** : SpeechTranscriber retiré
  entièrement (analyseur, convertisseur, pack téléchargé).
  Unique chemin : `SFSpeechRecognizer` français sur
  l'appareil, machine à états et interruptions conservées.
  Indisponible = message clair, aucun autre chemin tenté.
- **Réflexion simplifiée** : île calme (symbole, titre, phase,
  indicateur système), plus de blob/ruban/essaim dans l'île ;
  particules de capture et recomposition conservées.
- Banc d'extraction 120/120, build release zéro warning.
  IPA v18.0.0 build 22, 19 246 738 octets, MD5
  `db555058be81ac0a70ad534b9ae9409c`. Compilée ici, pas
  exécutée sur l'iPhone de l'utilisateur : à tester en priorité la
  dictée, les boutons Reporter/Supprimer/Terminer, la
  disparition et l'annulation, la barre en sombre et clair.

## v17 — suppression revue avec attention

Retour de l'utilisateur sur la v16 (2026-12-14) : « l'animation
n'est pas correcte, il faut revoir ça, et même le bouton
pour la supprimer se superpose, ce n'est pas très beau ».

Causes trouvées dans le code v16 : bulles d'actions fixes
derrière la carte, recouvertes pendant le geste
(superposition) ; carte qui revenait à sa place avant de se
dissoudre pendant que les bulles disparaissaient d'un coup ;
grains nés sur une autre courbe que le front du masque
(désynchronisation visible) ; transition de retrait en
double effet après la dissolution.

- **Panneau d'actions propre** : Reporter/Supprimer (et
  Terminer à gauche) dessinés uniquement dans l'espace
  libéré par le swipe, clippés à cet espace — jamais sous
  ni sur la carte, à aucun moment du geste. Boutons pleine
  hauteur, libellés lisibles ; au cran de swipe complet,
  Supprimer prend la largeur libérée en jaune plein.
- **Chorégraphie unique** : le panneau s'efface en fondu
  pendant que la carte se recentre, dissolution aussitôt,
  grains synchronisés au front par inversion exacte de la
  courbe du masque (même courbe, même durée 0,9 s, même
  rectangle), front calmé (amplitude et trous réduits,
  ~520 grains), retrait en simple fondu, anneau Annuler
  inchangé. Même synchronisation à la complétion.
- **Annulation entièrement revue** (précision de l'utilisateur :
  « c'est surtout l'annulation de disparition qui n'est pas
  bien, soit perfectionniste ») : instantané exact de la
  carte et position d'origine dans les données, retour à
  sa place précise (suppression, complétion, report),
  notification reprogrammée, horloge unique de 6 s partagée
  par l'anneau et l'expiration (un seul minuteur, annulé au
  remplacement ou à l'annulation), retour de carte centré
  sans rebond sur une seule courbe avec les voisines et
  l'île, message nommé avec le titre de la carte.
- Reporter à demain, VoiceOver, Réduire les
  animations/transparence, Dynamic Type, défilement et
  Touch Grid intacts. Version 17.0.0 build 21.

## v16 — dissolution élaborée, état vide épuré, SwiftPieces approfondi

Retour de l'utilisateur sur la v15 (2026-12-14, capture + vidéo) :
« l'animation de suppression n'est pas ouf, il faut quelque
chose de plus élaboré » ; « supprime le gros truc au milieu de
l'écran » (blob d'état vide) ; « fais plus de recherche sur le
site, je suis sûr qu'il y a plein de trucs intéressants, mais
ne bâcle pas les choses ».

- **Dissolution niveau cinéma** : la carte elle-même se
  consume — front organique irrégulier (sinusoïdes + morsures
  cubiques), trous d'érosion près du front, lueur jaune fine
  au bord qui chauffe, texte lisible jusqu'à l'arrivée du
  front. ~850 grains aux couleurs échantillonnées sur la
  carte (titre blanc, métadonnées grises, contrôle jaune),
  tailles et profondeurs variées, éclats qui tournent, vent
  latéral avec tourbillon et montée accélérée ; la liste se
  referme en cascade pendant que la poussière finit de
  dériver. Même front à la complétion : ~300 grains naissent
  au front puis convergent dans l'icône Archive. Un seul
  Canvas, budget borné, Réduire les animations = fondu.
- **État vide épuré** : gros blob central supprimé. Micro-
  étincelle jaune, typographie éditoriale alignée à gauche,
  trois lignes fantômes qui s'estompent (même géométrie que
  les vraies cartes), Touch Grid en fond, rien au repos.
- **SwiftPieces, recherche approfondie** (120 pièces ;
  réimplémentation maison, MIT + Commons Clause citée, aucun
  code copié). Retenues et intégrées : **Swipe Action Row**
  (bulles Reporter/Supprimer qui bourgeonnent du bord avec
  col liquide, une seule ligne ouverte, swipe complet qui
  clique comme un cran — haptique rigide à l'armé, bulle
  Supprimer étirée en jaune plein), **Task Row** (séquence de
  complétion : flash de carte, coche dessinée au trait et
  pop, barré, dissolution ; swipe droite pour terminer ou
  rouvrir avec bulle coche ; chip Prioritaire ; report à
  demain annulable), **Undo Pill** (anneau jaune qui se vide
  sur la durée exacte du toast dans l'île, carte qui repousse
  à sa place à l'annulation, message nommé). Écartées après
  exploration : Thought Orb / Thinking State (l'île de tri
  raconte déjà le travail), Silk (doublon Touch Grid), Voice
  Recorder (dictée déjà pourvue), Elastic Button (pression
  déjà maison), Date Strip, Reminder Pill, Outcome Screen,
  Filter Reflow, Pin to Top, Section Fold, Reschedule Drag,
  Glass Segments, Text Reveal, Status Morph, Toast, Notice
  Stack, Reaction Toggle (déjà là ou sans usage réel ici —
  pas de décoratif gratuit).
- Extraction, prompt, moteurs, dictée corrigée, panneau
  long-press, dates, diagnostic : inchangés. Banc
  d'extraction : 120/120.
- IPA v16.0.0 build 20, 19 534 458 octets, MD5
  `4f2514826f9bdb67ce5173035e52579c`, build release zéro
  warning, compilations sous timeout. Compilée ici, pas
  exécutée sur l'iPhone de l'utilisateur : à tester la dissolution
  (suppression et complétion, sombre et clair), les bulles
  de swipe et le cran, le report à demain, l'anneau Annuler,
  l'état vide, fluidité dissolution + défilement.

## v15 — crash vocal corrigé, swipe, dissolution Thanos

Retour de l'utilisateur sur la v14 (2026-12-14) : « encore une fois
très bien », mais le mode vocal fait crasher l'app, les
événements non cochables doivent pouvoir se supprimer d'un
simple glissement, et l'animation de suppression doit
ressembler au gant de Thanos : la carte se consume dans un
sens, en poussière.

- **Crash dictée — diagnostic et réécriture** (`SpeechService`
  refait). Causes plausibles du code v14, toutes éliminées :
  aucun état « démarrage » (un second tap pendant les
  permissions, le téléchargement du pack ou la préparation
  relançait un démarrage concurrent — deux analyseurs, tap
  audio réinstallé moteur en marche, exception AVFoundation
  non rattrapable) ; `cancel()` sans effet pendant le
  démarrage (l'enregistrement partait hors écran après
  fermeture) ; convertisseur audio statique partagé entre
  sessions et threads ; format analyseur absent non géré
  (tampons matériels bruts envoyés tels quels) ; timeout de
  finalisation par `withTaskGroup` (piège v9). V15 : machine
  à états repos → démarrage → écoute → finalisation, jeton de
  génération qui invalide toute session abandonnée, un
  convertisseur par session confiné au thread du tap, format
  analyseur obligatoire sinon repli hérité `SFSpeechRecognizer`
  sur l'appareil, locale réellement supportée rendue par le
  système, échéance dure `Deadline`, interruptions audio,
  changements de route/configuration et bascule d'app qui
  arrêtent proprement avec message clair et texte conservé.
  Permission refusée : message + bouton « Ouvrir Réglages ».
  État « Préparation du micro… » visible, bouton verrouillé
  pendant démarrage et finalisation.
- **Suppression par glissement** : swipe gauche sur toute
  carte, événements compris, Aujourd'hui et Archive. Action
  Supprimer révélée sous la carte (encre, puis jaune plein au
  seuil de suppression complète, haptique au franchissement),
  glisser loin supprime, toucher l'action aussi, toucher la
  carte referme. Geste simultané engagé seulement s'il est
  franchement horizontal : défilement et Touch Grid intacts.
  Annulation quelques secondes via l'île (instantané restauré
  à l'identique, notification comprise) ; le menu contextuel
  de l'Archive bénéficie de la même annulation. VoiceOver :
  action nommée « Supprimer » sur chaque carte.
- **Animation Thanos** : à la suppression, un front consume
  la carte de droite à gauche (masque animatable, bord
  adouci) pendant que 230 particules noir/blanc/jaune
  naissent au front et dérivent latéralement en s'élevant,
  puis la liste se referme. Même esprit à la complétion :
  la carte cochée se consume de gauche à droite pendant que
  ses particules convergent dans l'icône Archive. Un seul
  Canvas, budget borné, Réduire les animations = fondu propre.
- Extraction, prompt, moteurs, échéances, diagnostic,
  panneau long-press, disparition des notes cochées et dates :
  inchangés. Banc d'extraction : 120/120.
- IPA v15.0.0 build 19, 19 260 562 octets, MD5
  `f499b6671709d61a84709625c8dc61b2`, build release zéro
  warning (SDK Darwin réinstallé depuis l'artefact persistant,
  compilations sous timeout). Compilée ici, pas exécutée sur
  l'iPhone de l'utilisateur : à tester en priorité la dictée
  (démarrage, double tap, fermeture pendant la préparation,
  interruption), puis le swipe sur un événement et la
  dissolution.

## v14 — noir, blanc, un peu de jaune

Retour de l'utilisateur sur la v13 (2026-12-14, capture du menu
long-press) : « c'est excellent », puis quatre demandes —
interface noir et blanche avec légèrement de jaune, panneau du
clic prolongé repensé avec de bonnes ressources SwiftPieces,
note cochée qui disparaît vers la corbeille au lieu de rester
barrée, esthétique générale repensée avec la matière du site.

- **Palette noir/blanc/jaune léger** : le jaune signature
  remplace la sauge partout — blob Capturer et actions primaires
  jaunes à encre noire, tri, sélection, complétion, Touch Grid
  qui se réchauffe en jaune, particules noir/blanc/jaune.
  Neutres noir profond et blanc cassé, doré profond lisible en
  clair. Dosage fin, jamais criard.
- **Panneau long-press repensé** (Glass Action Menu + Glass
  Mode Bar, SwiftPieces, réimplémenté) : voile de fond qui
  assombrit proprement, quatre bulles de verre proportionnées
  (60 pt) en arc, fini les cônes translucides, indice
  « Glissez, puis relâchez », bulle visée cernée de jaune et
  pleine, le + devient ×. Tap = Écrire inchangé.
- **Note cochée qui disparaît** : morphing de la case,
  particules dans l'icône Archive, puis la carte sort de la
  liste en glissant vers le bas-droite et les autres remontent.
  Aujourd'hui ne montre plus de sections « Terminé » ; la note
  vit terminée dans l'Archive, décochable là-bas, annulation
  possible quelques secondes via l'île. Métadonnées avec date
  restaurées, y compris sur les terminées.
- **Esthétique** : point jaune signature des sections, icônes
  étincelles à la place des feuilles, verre teinté plus léger,
  cohérence noir/blanc/jaune sur barre, île, capture, réglages
  et état vide. Fluidité budgétée inchangée, Réduire les
  animations/transparence, VoiceOver, Dynamic Type.
- Extraction, prompt, moteurs, échéances, diagnostic et
  absence de bannière si Apple disponible : inchangés.
  Banc d'extraction : 120/120.
- IPA v14.0.0 build 18, 19 033 338 octets, MD5
  `f170b02f7a603d9ba7cb1cb62789281a`, build release zéro warning
  (SDK Darwin réinstallé après redémarrage VM, compilations sous
  timeout). Compilée ici, pas exécutée sur l'iPhone de l'utilisateur :
  rendu du jaune et du panneau long-press, disparition des
  notes cochées et fluidité restent à valider en main.

## v13 — SwiftPieces à la façon Cadence

Demande de l'utilisateur (2026-12-14) : intégrer les effets de
swiftpieces.com qu'il aime — Touch Grid, Glass Action Menu
pour la prise de notes « refait à ta façon », inspirations
Glass Quick Add et Done Sinks — « toujours avec l'histoire des
particules mais avec de beaux éléments comme ça, car
actuellement c'est un peu trop simple ». Réimplémentation
maison dans l'identité galet : principes repris, aucun code
copié. SwiftPieces (120 pièces, 14 catégories) est gratuit
sous MIT + Commons Clause ; source citée ici et dans
`Views/SwiftPiecesCadence.swift`, aucune pièce embarquée telle
quelle.

- **Touch Grid sauge** sur Aujourd'hui et Archive : grille de
  points discrets au repos, gonflement et réchauffement sauge
  sous le doigt avec léger écartement, ressort au relâcher,
  onde au tap. Un seul Canvas, redessiné uniquement pendant le
  toucher ou l'onde (zéro coût au repos, aucun TimelineView
  permanent), geste simultané : défilement et touches des
  cartes jamais gênés. Réduire les animations = grille statique.
- **Capture en verre liquide** (Glass Action Menu + Quick Add) :
  tap sur le blob Capturer = Écrire immédiatement, le geste le
  plus rapide inchangé ; maintenir = quatre bulles en Liquid
  Glass natif teinté sauge bourgeonnent en arc (Dicter, Écrire,
  Photo, Scanner) avec cols liquides qui s'amincissent vers le
  blob, glisser sur une bulle et relâcher déclenche, relâcher
  dans le vide annule. La capture se reforme sur place dans la
  façon choisie (clavier, écoute, sélecteur photo ou scanner
  ouverts d'emblée). Bulle d'envoi qui bourgeonne dès qu'il y a
  du texte, goutte satellite qui la rejoint. Réduire la
  transparence = surfaces solides nettes, même géométrie ;
  VoiceOver : actions nommées Dicter/Photo/Scanner sur le blob.
- **Done Sinks + particules**, une chorégraphie lisible :
  cocher barre la carte en douceur à sa place (case en
  morphing, éclat sauge bref), la poussière part dans
  l'icône Archive, puis la carte coule sous une ligne
  « Terminé » pendant que les autres remontent — Aujourd'hui
  comme Archive, par section et par jour. Décocher la remonte.
- **Autres pièces du catalogue** : Status Timeline retenue en
  principe (trois points de phase Lecture → Découpage →
  Rangement qui se cochent dans l'île de tri) ; Reaction
  Toggle en principe (éclat de la case à cocher). Écartées :
  Parallax Card, Fan Stack, Scrub Chart, Timer Dial — belles,
  mais sans usage réel dans Cadence ; pas de décoratif gratuit.
- **Fluidité** : verre et particules cohabitent sous budgets
  stricts inchangés, rien de permanent coûteux, pause en
  arrière-plan, Réduire les animations et Réduire la
  transparence respectés, Dynamic Type, sombre et clair.
  Extraction, prompt, moteurs, échéances, diagnostic et
  absence de bannière si Apple disponible : inchangés.
  Banc d'extraction : 120/120.
- IPA v13.0.0 build 17, 18 990 450 octets, MD5
  `955acd8316157c74943f8af619f58c0d`, build release zéro warning
  (SDK Darwin réinstallé après redémarrage VM, compilations sous
  timeout). Compilée ici, pas exécutée sur l'iPhone de l'utilisateur :
  rendu du verre liquide et de la Touch Grid, geste
  maintenir-glisser du menu et chorégraphie Done Sinks restent
  à valider en main.

## v12.3 — le modèle Apple d'abord, zéro téléchargement imposé

Demande de l'utilisateur (2026-12-14) : utiliser le modèle Apple déjà
présent sur l'iPhone plutôt que retélécharger le modèle local,
surtout hors de chez lui. Le moteur Apple Foundation Models
était déjà prioritaire depuis la v8, mais la bannière de
téléchargement local donnait l'impression qu'il était obligatoire.

- État Apple explicite (`AppleModelService.Status`) : disponible,
  Apple Intelligence désactivé, modèle en préparation, appareil
  non éligible, français non disponible. Le français est accepté
  quelle que soit la région (`fr`, pas seulement `fr_FR`) pour ne
  pas faire croire à tort que le moteur est absent. Préchauffage
  au lancement, à l'ouverture de la capture, au retour au premier
  plan et après chaque tri ; budgets et échéance dure inchangés.
- Apple disponible : aucune bannière sur Aujourd'hui, onboarding
  « Prêt, sans téléchargement », Réglages affiche « Moteur Apple ·
  intégré à l'iPhone, aucun téléchargement ». Le modèle local
  devient un secours optionnel relégué en Réglages. Le tri
  fonctionne immédiatement, y compris en 4G hors de chez lui.
- Apple indisponible : la raison est expliquée en langage simple
  (activation, préparation, langue ou appareil), l'app n'est
  jamais bloquée, l'analyse locale trie déjà et le secours local
  reste proposé comme optionnel.
- Diagnostic « Dernier tri » inchangé, avec raison de repli
  précise quand Apple n'a pas trié. Extraction, prompt, design
  galet et particules inchangés. Banc d'extraction : 120/120.
- IPA v12.3.0 build 16, 18 662 226 octets, MD5
  `0a12d99e0eaa0f646c8e8a5d716b5223`, build release zéro warning
  (SDK Darwin réinstallé après redémarrage VM, compilations sous
  timeout). Compilée ici, pas exécutée sur l'iPhone de l'utilisateur :
  disponibilité réelle d'Apple Intelligence en français et
  « Dernier tri » restent à confirmer sur l'appareil.

## v12.2 — animations bien choisies, complétion vers Archive

Retour de l'utilisateur sur la v12.1 (captures 09 h 58, 2026-12-14) :
« c'est pas trop mal. Peux-tu ajouter un peu plus d'animations
bien choisies ? Au niveau de la désintégration c'est vraiment
pas mal, par contre quand je coche une note j'aimerais bien que
les particules aillent directement dans la corbeille, et pas
dans le vide » (cercle rouge en bas à gauche : l'ancien nid de
l'île). La « corbeille » = le bouton Archive, bas à droite.

- Complétion reciblée : les particules d'une note cochée
  convergent sur le centre MESURÉ de l'icône Archive (préférence
  sur l'icône seule, plus sur tout le bouton ; dispersion
  d'arrivée resserrée à 7 pt pour entrer dans l'icône), depuis
  Aujourd'hui comme depuis l'Archive. À l'arrivée (~0,8 s) :
  rebond organique de l'icône, inclinaison, éclat sauge bref,
  haptique doux. Repli géométrique seulement avant première mesure.
- Animations ajoutées, chacune avec une raison : cascade douce
  carte par carte (délai plafonné), insertions/retraits qui
  glissent (recherche, complétion), case à cocher en morphing
  (disque sauge né du centre + coche), icône d'onglet actif
  légèrement grandie, + Capturer qui rebondit, brief qui se
  révèle en fondu décalé, blob d'état vide qui respire lentement
  (écran actif au premier plan uniquement), recherche Archive
  qui s'éveille au focus (liseré sauge, loupe qui rebondit,
  bouton effacer en fondu-échelle), dictée/éditeur en transition
  douce, icônes de capture en morphing de symbole, blob d'envoi
  qui change de forme quand il s'active. Dictée déjà réactive à
  la voix, inchangée.
- Fluidité : aucun rendu permanent nouveau (respiration = une
  transformation, coupée hors écran actif/arrière-plan/Réduire
  les animations), budgets particules inchangés, Réduire les
  animations respecté partout, VoiceOver inchangé.
- Rien d'autre ne change : extraction, prompt, moteurs,
  diagnostic, design galet. Banc d'extraction : 120/120.
- IPA v12.2.0 build 15, 18 628 018 octets, MD5
  `69b0a1c28e68e79bc07e981b3e4af91c`, build release zéro warning
  (SDK Darwin réinstallé après redémarrage VM, compilations sous
  timeout, build figé tué et relancé proprement). Compilée ici,
  pas exécutée sur l'iPhone de l'utilisateur.

## v12.1 — le retour des particules dans le design galet

Retour de l'utilisateur sur la v12 (captures 09 h 05, 2026-12-14) :
« le design est sympa mais j'aimerais bien que tu remettes les
animations de particules, en gardant ce design ». Modèle non testé
(absent de chez lui, téléchargement du moteur en pause sur 4G).

- Particules signature réintégrées, design galet v12 intact :
  désintégration de la note saisie vers l'île, essaim en
  sous-essaims par fragment dans l'icône de l'île pendant le tri
  (aucun texte brut, rien qui bloque), recomposition aux
  emplacements exacts des cartes, complétion d'une tâche en
  particules, traînée d'onglets. Le code v11 existait toujours ;
  v12 l'avait débranché de la racine, v12.1 le remonte.
- Palette sauge/crème (`DS.accent` + `DS.particleCream`) partout :
  flux, essaim, grappe, poussière d'orbe — fini le blanc/noir v11.
- Géométrie corrigée : le nid se calcule sur la hauteur réelle de
  l'île de tri (68 pt, `DS.sortingIslandHeight`), plus sur celle
  du toast (50 pt) ; essaim resserré (canvas 104 pt) pour ne pas
  déborder sur le texte de l'île.
- Fluidité : budgets inchangés et stricts (désintégration ≤ 280,
  recomposition ≤ 240, complétion 120, traînée 28, essaim ≤ 140),
  particules générées une fois par événement puis en cache, rien
  au repos (aucune TimelineView), pause en arrière-plan (les deux
  surcouches), Réduire les animations = fondu simple, VoiceOver
  inchangé.
- Bannière moteur refaite (défaut capture du 14 décembre : énorme,
  texte en colonne étroite, césure « Télécharge-ment ») : compacte
  et aérée, texte pleine largeur, titres courts (« Moteur en
  pause »), sous-titre court, bouton Reprendre proportionné sur sa
  propre ligne.
- Rien d'autre ne change : extraction, prompt, moteurs, échéances,
  diagnostic. Banc d'extraction : 120/120.
- IPA v12.1.0 build 14, 18 436 802 octets, MD5
  `ea9f10601209407114881aa823d59fdd`, build release zéro warning.
  Compilée ici, pas exécutée sur l'iPhone de l'utilisateur.

## v12 — bases neuves : organique, léger, extraction réparée

Retour de l'utilisateur sur la v11 (captures 23 h 37, 2026-12-13) :
interface trop simple, modèle qui crée mal les notes, chargement
du tri au milieu de l'écran peu intuitif. Direction : formes
organiques, animations légères, fini le carré, les grosses masses
et les animations composées de caractères. Note testée : « j'ai
des courses à faire pour mardi et pour jeudi je dois réviser de
l'allemand et de l'histoire » → « Des courses à faire » + carte
regroupée au titre brut « Je dois réviser de l'allemand et de
l'histoire ».

### Fonction principale

- Cause reproduite au banc : le repli déterministe produisait
  exactement ce résultat — « je dois réviser de X et de Y » n'était
  ni séparé (le verbe gouvernant n'était pas en tête) ni reformulé.
- Têtes modales retirées partout (« je dois », « il faut »,
  « je vais », « penser à ») ; sujets coordonnés après verbe
  séparés avec préposition retirée (« réviser de l'allemand et de
  l'histoire » → 2 cartes) ; « des courses à faire » → « Faire les
  courses ». Le validateur répare aussi une sortie modèle regroupée
  au titre brut, quelle que soit son origine.
- Prompt : règle d'infinitif explicite + exemple exact du cas v11.
  Température du moteur local à 0 (greedy), comme Apple.
- Recherche modèles (déc. 2026) : Ministral-3-3B Q4_K_M (2,15 Go,
  Apache-2.0) et Qwen3.5-4B Q4_K_M (2,6 Go) sont les challengers
  crédibles ; aucune mesure indépendante d'extraction française
  sur iPhone 16e. Décision v12 : ne pas changer de modèle à
  l'aveugle pour un téléchargement de plus de 2 Go non testé sur
  l'appareil ; garder Apple + LFM3 bornés par échéance dure, avec
  un validateur qui répare. Banc sur appareil à faire avant tout
  changement de moteur.
- Banc d'extraction : 120 vérifications, cas v11 inclus (repli et
  modèle regroupé).

### Design organique « galet »

- Neutres chauds (noir chaud, crème), accent sauge discret pour
  le tri, la sélection et la complétion. Fini le grand vide noir.
- Cartes douces à coins continus asymétriques, espacées ; état
  vide en blob organique en couches, plus de cible centrale.
- Barre des tâches : pilule nette, sélection sauge douce, bouton
  Capturer en blob signature. Constellation de points supprimée.
- Tri : île au-dessus de la barre, blob qui respire, « Cadence
  trie votre note », phase et nombre de fragments, ruban liquide
  de progression. Essaim et désintégration en particules retirés
  de l'écran ; les cartes arrivent en fondu doux.
- Capture : champ rayon 28, focus sauge, envoi en blob.


## v11 — révolution perfectionniste : le modèle réussit, l'île de tri

Retour de l'utilisateur sur la v10 (captures 23 h 21, 2026-12-13) : les
notes apparaissent vite mais le résultat est mauvais ; interface à
retravailler à fond avec ses ressources, surtout les animations ;
disposition naturelle sans chevauchement ; indicateur de tri à un
meilleur endroit avec une autre icône. « Là je veux une révolution,
sois perfectionniste. » Note testée : « Évaluation en fin de semaine :
vendredi j'ai sciences de l'ingénieur et mathématiques, jeudi j'ai
allemand et histoire et mercredi j'ai anglais » → histoire datée
mercredi, « Évaluation de j'ai anglais », titre brut regroupé : le
repli déterministe avait déposé à la place du modèle.

### Le modèle doit réussir, pas le repli

- Diagnostic : budget Apple 3,2 s trop court pour un prompt long ;
  indices de fragments incohérents (numérotation des clauses
  déterministes, fausses sur cette structure) ; parser qui coupait
  « jeudi j'ai allemand | histoire et mercredi… » au premier « et »
  dès que les deux côtés contenaient une date quelque part, et qui
  ne gérait ni « j'ai » ni le contexte avant deux-points.
- Prompt raccourci et limpide, partagé par les deux moteurs, 4
  exemples au format réel exact (cas v10 « j'ai », quantifié,
  date-d'abord, courses + brouillon + rendez-vous). Indices de
  fragments remplacés par une table de dates résolue par le code
  (« vendredi = 2026-12-18 ; jeudi = … ») que le modèle copie.
- Schéma minimal : k, t, d, date. Priorité retirée (le validateur
  la restaure depuis une urgence explicite), détail conservé
  (message des brouillons, liste des courses). Température Apple 0.
- Budgets : Apple 4,5 s, plafond global 7,5 s, course extérieure
  8 s, échéance dure inchangée. Si Apple échoue, le modèle local
  prend le relais dans le temps restant (≥ 1,2 s). Préchauffage au
  lancement, à l'ouverture de la capture, au toucher de Capturer
  et après chaque tri.
- Repli déterministe excellent : « j'ai », contexte deux-points,
  coordination datée corrigée, courses en une carte avec liste en
  détail. Cas v10 en test : repli seul → 5 cartes justes
  (18/18/17/17/16) ; sortie modèle parfaite conservée ; sortie v10
  réelle fausse → 5 cartes justes après validation.
- Diagnostic « Dernier tri » enrichi : raison du repli en langage
  simple (« moteur Apple trop lent », « sortie du modèle
  rejetée »…), persistée, affichée en Réglages.
- Banc d'extraction : 116 vérifications, tout passe.

### Révolution interface et animations

- **L'île de tri** : fini le nid coincé en haut à droite. Une île
  morphing juste au-dessus de la barre du bas, née du bouton
  Capturer, accueille l'essaim (icône grappe de points, phase
  réelle), puis se transforme en place en « Organisé · N cartes
  rangées · Annuler » avant de se résorber. Un seul système tri +
  toast, géométrie partagée au point près : le toast ne peut plus
  jamais passer derrière la barre. Aucune interaction bloquée.
- En-tête fixe hors zone défilante, fond opaque : la date ne passe
  plus jamais sous la barre de statut. Titre serif à taille
  humaine, un seul bouton Réglages 44 pt, filet unique.
- Brief en serif callout, sans étiquette ni doublon avec l'île.
  Métadonnées en casse de phrase SF (« Tâche · mer. 16 déc. »),
  fini la mono capitales. Barre du bas allégée (56 pt), pilule
  d'onglet glissante, capture disque plein au centre exact.
- Capture : champ title3 SF dans une surface relevée, contrôles
  46 pt, pied de page en safeAreaInset (jamais tronqué par le
  clavier). Archive et Réglages aérés, cibles ≥ 44 pt partout.
- Animations : désintégration vers l'île, essaim resserré dans
  l'icône (≤ 140 particules), recomposition easeOutQuart,
  convergence easeInOutCubic, naissance d'île easeOutBack doux,
  micro-pression uniforme. Rien de permanent au repos, budgets
  stricts, pause arrière-plan et Réduire les animations.
- Ressources de l'utilisateur utilisées : DesignBookmark Motion (Morph
  island, Loading to success, Bottom bar/Tab pill, Dust delete,
  Thinking sphere — transposées, aucun code copié), Laws of UX,
  Easings, Checklist Design, tweakcn (contrastes). SF Symbols
  assumés après évaluation d'Icônes/Neat Icons (aucun achat) ;
  New York/SF assumés, aucune police embarquée.

IPA v11.0.0 build 12, 18 326 626 octets, MD5
`6d3f3f540fad85705c5de321aa6b6658`, build release zéro warning.
Compilée ici, pas exécutée sur l'iPhone de l'utilisateur : que 4,5 s
suffisent à Apple Intelligence sur son 16e, le rendu de l'île et
la fluidité restent à valider sur l'appareil — le diagnostic
« Dernier tri » dira moteur, durée et raison de repli éventuelle.

## v10 — le tri ne peut plus jamais se bloquer

Retour de l'utilisateur sur la v9 (captures 22 h 55 → 22 h 57, 2026-12-13) :
« le tri ne se fait pas, je suis resté environ 30 secondes en
regardant l'animation du tri, mais rien ne s'affiche après » — plus
« de meilleures icônes et une bien meilleure organisation des
icônes ». Capture bloquée : « pour demain, rendre la physique. Pour
vendredi deux évaluations en sciences de l'ingénieur et en maths, et
pour jeudi histoire et allemand. et pour mercredi anglais. » Seule
la capture source vivait dans l'Archive, aucune carte déposée.

### Cause probable du blocage (lecture du code)

Le timeout Apple v9 (`AppleModelService.withTimeout`) utilisait
`withThrowingTaskGroup` : à l'échéance de 6 s, `group.cancelAll()`
était appelé, mais la sortie du groupe **attend quand même la fin
de toutes les tâches enfants**, même annulées. Si la génération
Foundation Models ignore ou tarde à honorer l'annulation, le
« timeout » ne rend jamais la main : le repli local n'est jamais
atteint, les cartes provisoires restent en état `organizing`
(invisibles), la file séquentielle bloque les captures suivantes,
et le watchdog de 25 s ne faisait qu'annuler le moteur local —
qui n'avait jamais démarré. Cause probable principale, cohérente
avec les captures ; pas une télémétrie de l'appareil de l'utilisateur.

### Recherche (déc. 2026) et choix du moteur

- Foundation Models : disponibilité via
  `SystemLanguageModel.default.availability`, langue vérifiée à
  part (`supportsLocale`), français parmi les langues Apple
  Intelligence ; contexte 4 096 tokens par session, une demande à
  la fois par session, `prewarm()` utile avec ~1 s d'avance,
  guardrails pouvant refuser
  (https://www.yuigui.com/developers/on-device).
- Retours développeurs : en simulateur, sorties structurées
  parfois très lentes ou en échec — ne pas juger la vitesse en
  simulateur, vérifier sur vrai iPhone
  (https://www.praveensingh.co.in/blog/apple-foundation-models-ios-27-simulator) ;
  sur appareil, une génération peut échouer (timeout, refus,
  modèle occupé) et la bonne architecture dégrade vers un résultat
  connu plutôt qu'une erreur (https://monoidx.dev/blog/generative-ui/) ;
  annulation par `Task.cancel()`, sans cas d'erreur dédié
  (https://antongubarenko.substack.com/p/ios-26-foundation-model-framework-f6d).
- LFM3-1.7B Q4_K_M : 1,10 Go, français parmi 16 langues, conçu
  pour extraction structurée locale ; décodage rapporté ~43-53
  tokens/s sur iPhone 17 Pro selon les sources (fournisseur ou
  tierces, non reproduites ici, rien mesuré sur iPhone 16e)
  (https://arxiv.org/html/2612.00514v1,
  https://www.runaihome.com/blog/lfm3-local-ai-hardware-guide-2026/).
- Décision : garder Apple en priorité **uniquement derrière une
  échéance dure qui n'attend jamais le perdant**. Le problème
  n'était pas le moteur, c'était l'absence de borne réelle.

### Watchdog dur de bout en bout

- `Deadline.run` : course résolue exactement une fois (résultat,
  erreur ou échéance) ; le perdant est annulé puis abandonné,
  jamais attendu. Testé avec une opération qui ignore
  l'annulation pendant 10 s : l'appelant repart à l'échéance.
- Budgets : Apple 3,2 s ; si Apple consomme son budget, dépôt
  immédiat du repli plutôt qu'enchaîner un deuxième moteur lent ;
  si Apple échoue vite, modèle local dans le temps restant ;
  plafond global d'extraction 5 s, course extérieure
  CaptureEngine 6 s. Visée 1 à 3 s quand le moteur répond.
- Repli déterministe complet (`deterministicItems`) : toutes les
  cartes de l'analyse locale, datées ou non — jamais d'écran
  vide, jamais de capture perdue.
- Gardes d'occupation Apple et Llama : une génération abandonnée
  n'empile pas les captures suivantes ; elles retombent tout de
  suite sur l'autre moteur ou le repli.
- Parser : « deux évaluations en X et en Y » (quantifié, pluriel,
  préposition « en ») gouverne ses sujets et les elliptiques
  suivants ; « devoirs » nu reste un contexte, pas un gouvernant.
  Cas exact de l'utilisateur en test : 6 cartes — Rendre la physique
  lun. 14, Évaluation de sciences de l'ingénieur ven. 18,
  Évaluation de maths ven. 18, Évaluation d'histoire jeu. 17,
  Évaluation d'allemand jeu. 17, Évaluation d'anglais mer. 16.
  Banc d'extraction : 91 vérifications, tout passe (cas v9,
  repli sans date, échéance dure sur moteur figé inclus).
- Prompt resserré : règle des noms gouvernants quantifiés,
  exemples réduits à trois (date-d'abord, cas v9 quantifié,
  envoi/déjeuner/brouillon) — moins de contexte, génération plus
  courte, schéma strict inchangé.
- Diagnostic Réglages : « Dernier tri » — durée réelle, moteur
  utilisé, nombre de cartes, repli ou non, en langage simple,
  persisté après relance.

### Icônes et organisation

SF Symbols lisibles, même taille/graisse/ligne de base partout ;
la signature Cadence vit dans l'orbe et l'essaim, plus dans des
glyphes en points peu lisibles. Barre du bas : soleil
(`sun.max`/`sun.max.fill`) pour Aujourd'hui, boîte d'archive
(`archivebox`/`archivebox.fill`) pour Archive, Capturer en disque
plein avec + net (fini l'effet « viseur » des anneaux autour du
+). Pilule « Cadence trie » descendue sous le filet d'en-tête.
Recherche Archive : placeholder « Rechercher », jamais tronqué.
Sources de capture : `keyboard` (fini le « A| » de `text.cursor`),
`waveform`, `photo`, dans des disques alignés. Capture : `mic`,
`photo.on.rectangle`, `doc.viewfinder` (Scanner), envoi
`arrow.up` inchangé. Types de cartes : `checkmark.circle`,
`calendar`, `envelope`, `note.text`. Sections Réglages avec
icônes alignées (`circle.lefthalf.filled`, `tray.full`, `bell`,
`cpu`, `mic`, `externaldrive`). Fluidité v9 préservée : aucune
animation permanente, aucun flou ajouté.

Ressources design de l'utilisateur réellement consultées pour la v10 :
DesignBookmark Motion (Bottom bar / Tab pill : pilule active qui
suit l'onglet, icône qui réagit à la sélection, respect de
prefers-reduced-motion — transposé en SwiftUI via
`matchedGeometryEffect` + `symbolEffect(.replace)`, aucun code
copié ; Thinking sphere est Pro, non utilisé, l'essaim Cadence
existant tient ce rôle) https://designbookmark.com/motion ;
Laws of UX (proximité, Fitts — cibles ≥ 44 pt, Capturer au centre
bas —, charge cognitive, prégnance des icônes simples) ;
Neat Icons évalué puis écarté pour la v10 : 201 icônes gratuites
statiques, animations réservées aux licences payantes — aucun
achat sans accord de l'utilisateur, SF Symbols natifs préférés (aucun
risque de licence, `symbolEffect` natif) https://neaticons.com/ .
Écartés comme demandé : couleur, slides, illustrations
génériques, CSS daté.


## v9 — un bon modèle, un bon prompt, fluidité d'abord

Retour de l'utilisateur sur la v8.1 (7 captures, 2026-12-13 au soir) :
« on a un peu régressé. La barre du bas est catastrophique. La
disposition des éléments n'est vraiment pas optimale. Et il y a
beaucoup de saccades, ce n'est pas fluide. Et le triage ne modifie
même plus correctement la note. » Puis sa direction produit :
« il faut vraiment simplement un bon modèle, performant, rapide et
léger, avec un bon prompt système. »

### Extraction simplifiée : un seul moteur, un seul prompt

- **Suppression du chemin rapide déterministe** (v8) et de
  l'enrichissement silencieux : c'est lui qui s'était déclaré
  confiant sur « pour vendredi, faire science de l'ingénieur,
  mathématiques et pour jeudi… » et avait déposé 3 cartes fausses.
  Un seul chemin désormais : le moteur rapide (Apple Foundation
  Models quand disponible, sinon LFM3 Q4_K_M) structure la note,
  les garde-fous jugent, les cartes se déposent. La vitesse vient
  du moteur + prompt court + sortie compacte (budget tokens
  resserré, délai Apple 6 s), visée 1 à 3 s, essaim non bloquant.
- **Prompt système unique** (`AIService.systemRules` +
  `systemExamples`), partagé par les deux moteurs : date annoncée
  avant les sujets qui gouverne jusqu'à la prochaine date, verbe
  ou mot gouvernant propagé aux sujets elliptiques, une carte par
  sujet, jamais de regroupement, anti-invention. Exemples : les
  cas réels de l'utilisateur (5 matières date-après, date-d'abord
  « pour vendredi, faire… », courses + évaluations) et les pièges
  (envoi lié, rendez-vous, brouillon).
- **Déterministe en garde-fou et repli uniquement** : indices de
  dates par fragment (le parser sait maintenant les dates
  gouvernantes date-d'abord et les énumérations coordonnées sous
  date gouvernante), dates explicites souveraines, anti-parasite,
  anti-invention, couverture des sujets oubliés. Nouveau garde-fou :
  un titre-fragment brut avec date embarquée (« Mathématiques et
  pour jeudi faire allemand et histoire ») est écarté et chaque
  sujet réinjecté à sa date. Cas exact de l'utilisateur en test : 5 cartes
  — Faire science de l'ingénieur ven. 18, Faire les mathématiques
  ven. 18, Faire l'allemand jeu. 17, Faire l'histoire jeu. 17,
  Faire l'anglais mer. 16. Banc : 84 vérifications, tout passe.

### Barre du bas refaite, lisible

Fini le verre élaboré v8 (Liquid Glass empilé + reflet flouté +
constellation en surimpression) qui rendait glyphes et libellés
flous et illisibles : fond presque opaque et net, filet hairline,
constellation en arrière-plan derrière les éléments, pilule active
nette, orbe Capturer intégrée sans bosse ni décalage, hauteur
maîtrisée. `CadenceGlass` devient une surface solide sobre (fond,
filet, une ombre) partout : nid, Réglages, pilule de tri.

### Fluidité : audit et coûts supprimés

- Orbes statiques au repos (plus de TimelineView 30 ips permanente
  par orbe, y compris dans les onglets montés mais masqués) ;
  animation seulement en traitement ou écoute.
- Glyphes d'onglet statiques (plus de rotation 20 ips permanente).
- Poussière ambiante du nid statique au repos ; essaim
  d'organisation borné à 170 pt autour du nid (plus plein écran),
  budget 220 particules max.
- Particules de désintégration générées une fois par événement et
  mises en cache (avant : jusqu'à 560 régénérées à chaque image) ;
  budgets resserrés (340 / 280 / 150 / 28), flous réduits.
- Plus aucun glassEffect ni flou de surface ; fondus de bord
  raccourcis (haut : zone de statut + 16, bas : 96 pt) pour ne
  plus assombrir « Bonsoir. » au défilement.

### Disposition retravaillée

- Réglages : interrupteurs en gris moyen (fini les énormes pilules
  blanches où le bouton disparaissait), « INTELLIGENCE LOCALE » sur
  une ligne, valeurs longues qui passent proprement à la ligne,
  inset bas aligné sur la nouvelle barre (100 pt partout).
- Capture : placeholder masqué dès le focus (plus de curseur
  superposé), champ contenu, contrôles rapprochés, pied de page
  sous le compositeur, jamais tronqué par le clavier.
- Toast discret et sombre, proportionné, annulation claire.
- En-tête : disques allégés (36 pt), sections resserrées (28 pt),
  brief déterministe toujours construit depuis les cartes réelles.

Version 9.0.0 build 10. Données et modèle téléchargé préservés.

## v8.1 — correctif téléchargement modèle (urgent)

l'utilisateur bloqué sur l'onboarding v8 : « Le fichier téléchargé est
incomplet ». Cause : la révision Hugging Face épinglée dans
`ModelManager.swift` était tronquée à 38 caractères
(`cd0c74c575b5c416f3011b5c298077f26ca8c2`, 404 vérifié par HEAD)
au lieu des 40 de la révision réelle
(`cd0c74c575b5c416f3011b5b4c298077f26ca8c2`). URL corrigée et
vérifiée par HEAD le 2026-12-13 : 302 puis 200,
`X-Linked-Size: 1099627808`, `content-length: 1099627808` —
exactement la taille attendue. Audit : c'est la seule URL du code
Swift ; le checksum du XCFramework llama.cpp (Package.swift) et les
tailles attendues (Q4_K_M 1 099 627 808, legacy Q6_K 1 427 638 304)
sont inchangés et cohérents.

Durcissement : le statut HTTP est vérifié explicitement à la fin du
téléchargement — un non-2xx produit un message clair (« le serveur
du modèle a répondu 404 ») au lieu d'un « fichier incomplet »
trompeur, et supprime les données de reprise qui pointaient sur
l'URL fautive. Pause/reprise et validation taille + en-tête GGUF
inchangées ; taille fausse et en-tête invalide ont des messages
distincts.

Plus jamais bloqué : le moteur local n'est plus une condition
d'entrée (`RootView` ne teste que l'onboarding terminé).
L'onboarding propose « Continuer sans télécharger », et la bannière
d'Aujourd'hui couvre absence, échec et pause pour relancer le
téléchargement (Réglages aussi). Sans moteur local, le tri rapide
déterministe et le moteur Apple quand disponible prennent le relais.
Défaut de capture corrigé : « Wi-Fi recommandé » ne se coupe plus en
« Wi- / Fi » (trait d'union insécable, une ligne, priorité de mise
en page).

## v8 — vitesse, verre, finition

Retour de l'utilisateur sur la v7 (testée sur iPhone le 2026-12-13) : une
tâche parasite « Pour » créée par le modèle, un tri d'une dizaine de
secondes à ramener à 1-3 s, une barre du bas pas assez belle (verre
plus élaboré que le verre de base d'Apple, skills à chercher), et le
contenu qui défile sous les icônes de l'iPhone. Plus tous les défauts
visibles sur ses captures.

### Vitesse : tri perçu en 1 à 3 secondes

Trois leviers, recherche de décembre 2026 à l'appui :

1. **Chemin rapide déterministe** : quand l'analyse locale est
   confiante (note courte structurée, fragments datés ou actions
   simples, aucun brouillon à rédiger, aucune ambiguïté), les cartes
   se déposent après ~1,2 s d'essaim, sans attendre aucun modèle.
   L'enrichissement modèle suit en arrière-plan, en silence : titres
   et détails affinés en place, mêmes identifiants, dates
   déterministes intouchées, uniquement si la structure concorde —
   sinon ignoré. Annulation toujours possible, aucun clignotement.
2. **Moteur Apple d'abord** : Foundation Models (Apple Intelligence,
   Neural Engine) quand il est disponible et que le français est
   supporté — iPhone 16e éligible, français parmi les langues Apple
   Intelligence, latence chaude mesurée par des tiers compatible
   1-3 s sur sortie courte. Schéma dynamique (aucune macro),
   préchauffage au lancement, timeout 8 s, repli silencieux sur le
   moteur local en cas d'indisponibilité, de refus de guardrail ou
   de lenteur. Mêmes garde-fous déterministes pour les deux moteurs.
   À confirmer sur l'appareil : disponibilité réelle, latence
   froid/chaud, qualité française. Aucune vitesse promise.
3. **Moteur local allégé** : LFM3-1.7B passe de Q6_K (1,43 Go) à
   Q4_K_M (1 099 627 808 octets, taille vérifiée) — 23 % plus léger,
   décodage mesuré ~25 % plus rapide à matériel égal, écart de
   qualité négligeable en extraction contrainte. Bascule douce :
   l'ancien moteur reste actif pendant le téléchargement, bannière
   « moteur plus rapide et plus léger ». Sortie modèle compacte
   (clés d'une lettre, dates courtes, ~35 % de tokens en moins),
   budget de tokens proportionnel aux fragments, cache KV du
   préfixe conservé.

### Plus jamais de carte parasite

Garde-fou dur `FragmentCleaner.isParasiteTitle` : tout titre sans
contenu réel (« Pour », « Et », « Demain », « Pour vendredi »,
mot-outil seul) est rejeté partout — sortie modèle, fragments
provisoires, couverture, dépôt, migration. Les parasites hérités
sont supprimés au lancement. Au passage, la couverture ne réinjecte
plus de doublon sous forme voisine (« maths » / « mathématiques »).
Banc d'extraction : **78 vérifications, toutes réussies**, dont le
cas réel de l'utilisateur avec sa carte « Pour » et la confiance du chemin
rapide.

### Barre en verre élaboré et fondu supérieur

- **Verre signature** (`CadenceGlass`) : Liquid Glass natif pour la
  réfraction, plus bordure spéculaire en dégradé (lumière en haut,
  filet en bas), reflet supérieur clipé, double ombre de
  profondeur, teinte monochrome. Appliqué à la barre, à l'orbe
  Capturer, au nid, au bouton Réglages et à la pilule de tri.
  Références : skills liquid-glass (farkasseb/liquid-glass-skill,
  Apple-Style-Liquid-Glass), WWDC25 ; réfraction custom par capture
  du fond écartée (fragile, contraire au compositeur iOS).
- Barre plus basse et plus profonde, pilule active fine à bordure
  dégradée, glyphes points plus lisibles, + de Capturer dessiné en
  traits ronds (fini l'étincelle sur le point central de l'orbe).
- **Fondus de bord** haut et bas : le contenu s'évanouit sous la
  barre de statut et avant la barre de navigation, en plus du
  `scrollEdgeEffectStyle(.soft)` existant. Hauteur du fondu haut
  bornée à la zone de statut : l'en-tête n'est jamais assombri.

### Défauts des captures corrigés

Pilule « Cadence trie » ancrée à la marge, jamais coupée, trois
points qui respirent au lieu de huit illisibles ; date sur une
ligne, point intégré ; disques Réglages/nid réduits en verre
élaboré ; brief cohérent pendant le tri (« Cadence trie votre
capture. Rien ne bloque, continuez. ») et sans duplication avec
l'état vide ; métadonnées mono resserrées ; case à cocher en anneau
unique léger avec point central ; barres de défilement masquées.

## v7 — le design signature

Retour de l'utilisateur sur la v6 (testée sur iPhone le 2026-12-13) :
« ce que tu as fait est excellent, ça marche super bien ». Trois
demandes : l'essaim en haut à droite était caché par les icônes de
l'iPhone, la barre de navigation devait devenir reconnaissable avec
un vrai impact visuel, et le design général plus beau.

### Le nid intégré à l'interface

Cause du défaut v6 identifiée : `.ignoresSafeArea()` sur le
GeometryReader de la surcouche annulait `safeAreaInsets`, le nid se
plaçait à y = 40, en pleine barre de statut, superposé au réseau,
au Wi-Fi et à la batterie. Correction : les insets réels sont lus
avant d'étendre la scène en coordonnées plein écran. Le nid vit
maintenant **dans la ligne d'en-tête**, sous la zone de statut,
aligné sur le bouton Réglages (même centre, même marge), posé sur
un disque de verre de 44 pt au même gabarit. L'essaim est resserré
pour rester dans la bande d'en-tête. Pendant le tri, un
micro-libellé en pilule de verre sous le nid — « Cadence trie… »
et un point par fragment — apparaît et s'efface en fondu : on
comprend en une seconde que ça trie en arrière-plan et que rien
ne bloque. Au repos, aucun texte, l'orbe respire. Chorégraphie
décomposition → sous-essaims → recomposition inchangée.

### La barre signature

Capsule de verre Liquid Glass (`glassEffect` + `GlassEffectContainer`,
le verre est la couche de navigation, jamais le contenu) semée
d'une constellation de points fixe et discrète. Glyphes dessinés
en points plutôt qu'icônes génériques : Aujourd'hui = soleil de
constellation (cœur plein, anneau de huit points en rotation lente
quand actif), Archive = trois strates de points rangées. Onglet
actif : pilule qui glisse d'un onglet à l'autre
(`matchedGeometryEffect`), glyphe animé, libellé renforcé.
Capturer = orbe de verre centrale surélevée, anneaux concentriques
vivants, + intégré au cœur (plus de badge rapporté), pulsation
pendant le tri en écho au nid. Symétrie parfaite, trois colonnes
égales, insets bas relevés pour ne jamais masquer le contenu.
Traînée de particules entre onglets conservée.

### Raffinements

- En-tête composé comme une une : point signature avant la date,
  titre serif 40, filet de une (trois points qui se resserrent
  puis le trait), boutons de verre au même gabarit.
- Étiquettes de section : point, petites capitales espacées,
  filet jusqu'au bord.
- État vide centré et intentionnel : orbe à poussière orbitale,
  titre et message centrés, trois points signature — fini l'orbe
  décalée à gauche sur fond vide.
- Brief en serif plus présent ; cases à cocher en double anneau ;
  métadonnées mono espacées.
- Références : Liquid Glass iOS 26 (Apple, WWDC 2025 — verre pour
  la navigation flottante, `glassEffect`/`GlassEffectContainer`,
  jamais verre sur verre hors conteneur), Apple Design Awards
  2025 (CapWords, Play, Feather : identité forte, un geste
  signature), skills locales `ios-design-agent-skill` et
  `swiftui-liquid-glass`.
- Aucune régression : extraction 62/62, dictée, essaim, données et
  modèle inchangés. Réduire les animations et VoiceOver respectés
  (libellé de tri annoncé).

## v6 — l'essaim : l'organisation vit dans un coin, en petits points

Retour de l'utilisateur sur la v5 (testée sur iPhone le 2026-12-13) :
« vraiment beaucoup mieux », extraction parfaite (5 cartes reformulées,
bonnes dates, barre symétrique). Reste l'animation d'organisation :
le rangement au centre bloquait visuellement tout et affichait le
texte des fragments en énormes pilules qui se chevauchaient. Sa
vision : « tout se décompose en particules qui s'agitent dans un
coin de l'écran, avec un design vraiment où l'on comprend que ça
s'organise, et quand c'est fini, que ça vienne se recomposer
directement à l'endroit voulu », et maximiser les animations en
petits points dans toute l'app.

### Chorégraphie

1. **Décomposition** : à l'envoi, la note se désintègre (existant,
   réussi) et ses particules convergent vers le **nid** — l'orbe
   Cadence du coin supérieur droit, fixe à l'écran (elle ne défile
   pas avec le contenu, l'en-tête réserve son emplacement). Choisi
   plutôt que le bouton Capturer : c'est un vrai coin, toujours
   visible depuis tous les onglets, et l'orbe y signifiait déjà
   « Cadence travaille ».
2. **Essaim en organisation** : les particules s'agitent autour du
   nid comme un essaim vivant — boids allégé déterministe (cohésion
   vers le sous-essaim, alignement orbital, séparation par bruit
   déphasé). Phases lisibles par le comportement, sans aucun texte :
   Lecture = agitation en vrac près du nid ; Découpage = séparation
   en sous-essaims, un par fragment détecté ; Rangement = orbites
   calmes et alignées. Un compteur discret en points sous le nid
   indique le nombre de fragments. Aucun panneau, rien au centre,
   aucune interaction bloquée : défilement, changement d'onglet et
   nouvelle capture restent possibles pendant le traitement. Le brief
   ne change plus pendant l'organisation.
3. **Recomposition** : quand le modèle a fini (ou échoué — même
   chorégraphie avec les fragments nettoyés, aucun message
   technique), l'essaim quitte le nid en flux de particules, un flux
   par carte échelonné, et se recompose aux emplacements exacts des
   cartes qui se matérialisent reformulées ; haptique douce au départ,
   succès à la dernière arrivée. Si l'utilisateur est sur un autre
   onglet ou si les cartes sont hors écran, l'essaim attend
   calmement dans le nid et la recomposition se fait à l'arrivée sur
   le bon écran ; filet de sécurité à 9 s vers l'Archive, rien n'est
   perdu.

### Petits points dans toute l'app

- **Repos** : l'orbe du nid respire entourée d'une poussière
  orbitale discrète (22 points, 20 ips).
- **Onglets** : traînée de particules entre l'ancien et le nouvel
  onglet.
- **Complétion** : la tâche terminée se désintègre en essaim qui
  rejoint le nid et y est absorbé.
- **États vides** (Aujourd'hui, Archive) : orbe entourée de points en
  dérive qui se regroupent.
- **Brief** : quand il change, une fine traînée de points le
  traverse une fois.
- **Dictée** : l'essaim autour de l'orbe s'écarte et s'accélère avec
  le niveau de la voix ; transcription inchangée.
- **Onboarding** : orbe à poussière orbitale, plus rapide pendant le
  téléchargement du moteur.

### Performance et accessibilité

- Moteur maison Canvas + TimelineView, aucune dépendance ajoutée
  (Pow, Inferno et Particlized évalués : vues SwiftUI ou Metal
  disproportionnés pour quelques centaines de points monochromes ;
  références : boids de Craig Reynolds, SwiftUI Field Guide
  « particle animations »). Budgets bornés : essaim ≤ 340 points,
  décomposition ≤ 560, recomposition ≤ 420, complétion 240,
  traînée 42, poussière 22–30. Un seul Canvas par surcouche,
  particules déterministes, aucun calcul dans les closures
  d'animation.
- 60 ips pendant l'organisation et les flux ; 20–30 ips pour la
  poussière ambiante ; pause complète en arrière-plan ; clé
  `CADisableMinimumFrameDurationOnPhone` pour les écrans ProMotion.
- Réduire les animations : aucun essaim, nid statique, fondu simple,
  haptiques conservées. VoiceOver : phases et arrivée annoncées,
  compteur de fragments dans le libellé du nid. Dynamic Type et mode
  clair inchangés (points noirs sur clair, blancs sur sombre).
- Extraction, garde-fous, dictée, barre d'onglets v5 et données
  inchangés. Banc d'extraction : **62 vérifications, toutes
  réussies**.

## v5 — corrective : flottement sans panneau, barre symétrique, extraction par matière

Retour de l'utilisateur sur la v4 (testée sur iPhone le 2026-12-13) : l'état de
raisonnement était « une sorte de tableaux, qui se superposent et cache
le texte juste en dessous », le menu du bas « pas très beau », et le
modèle regroupait par date avec des titres bruts (« Pour mercredi
anglais ») sur sa note : « Évaluation de sciences de l'ingénieur et
mathématiques pour vendredi. Pour jeudi histoire et allemand, et pour
mercredi anglais ».

- **Raisonnement flottant, sans panneau** : voile très léger, contenu
  visible dessous jamais coupé net ; fragments en pilules de verre
  translucide, texte complet jamais tronqué, étiquettes reformulées,
  positions variées en lévitation autour de l'orbe, phase en une ligne
  sobre. Atterrissage inchangé vers les emplacements exacts.
- **Barre d'onglets symétrique** : Aujourd'hui, capture au centre exact
  (orbe en verre + badge +, libellé « Capturer », proportionnée),
  Archive. Les Réglages vivent en en-tête (bouton engrenage en verre).
- **Extraction par matière** : chaque sujet coordonné partageant une
  date devient sa propre carte — dans le prompt système (règle +
  exemple exact de l'utilisateur en few-shot) ET dans les garde-fous
  déterministes : l'analyse locale sépare les sujets, propage le
  contexte gouvernant (« Évaluation » → histoire, allemand, anglais),
  le validateur sépare les cartes regroupées du modèle et reformule
  chaque titre (jamais « Pour jeudi… »). Exceptions : une seule action
  qui lie ses objets (« envoyer le contrat et la pièce d'identité »,
  « déjeuner avec Paul et Marie ») reste une carte. Migration v5 :
  les anciennes cartes regroupées/brutes sont séparées et reformulées
  au premier lancement.
- **Brief cohérent pendant le traitement** : plus d'invitation à
  décharger ni de vide affirmé pendant que Cadence organise.
- **Aucune troncature** : audit complet des `lineLimit`, titres et
  détails passent à la ligne en entier, plus d'ellipse.
- Banc d'extraction : **62 vérifications, toutes réussies**, dont le
  cas réel v4 (5 cartes : mer. 16, jeu. 17, jeu. 17, ven. 18, ven. 18,
  titres « Évaluation d'anglais », « Évaluation d'histoire », etc.) et
  les variantes de coordination.

## v4 — une app logique, raisonnement flottant

Retour de l'utilisateur sur la v3 (testée sur iPhone le 2026-12-13) : « super »,
animation de désintégration « très bien réussie », dates justes. Dernière
modification demandée : cohérence de l'app (le champ « Déchargez… »
dupliquait le bouton +, le Flux dupliquait Aujourd'hui) et, pendant les
~10 secondes de traitement d'une longue note, ne plus afficher les
fragments bruts provisoires dans la liste mais les faire flotter dans un
état de raisonnement magnifiquement designé, puis les déposer prêts et
reformulés au bon endroit.

### Architecture d'information : un seul chemin, un seul endroit

- **Capture** : une seule entrée, partout identique — le bouton central
  surélevé de la barre d'onglets sur mesure (l'orbe y pulse pendant le
  traitement). Il ouvre l'unique feuille de capture (texte, Dicter,
  Photo, Scanner). Le champ intégré à Aujourd'hui et le bouton flottant
  ont disparu ; plus aucun chevauchement de contenu.
- **Aujourd'hui** : uniquement la journée — en-tête éditorial, brief,
  éléments du jour et à venir sous 7 jours.
- **Archive** (ex-Flux) : l'historique complet et cherchable — recherche
  plein texte, tout ce qui a été organisé groupé par jour (terminées
  incluses), captures sources repliées en section discrète, validation
  par swipe si le mode optionnel est activé.
- **Réglages** : inchangés dans leur rôle.

### État de raisonnement flottant

Les cartes provisoires vivent désormais en statut `organizing`, invisible
dans toutes les listes. À l'envoi : désintégration de la note (inchangée)
vers la constellation, puis les fragments détectés flottent en chips en
lévitation douce autour de l'orbe, étiquettes nettoyées, poussière fine
en arrière-plan, phases réelles de la file (Lecture → Découpage →
Rangement, trois points, aucun pourcentage inventé). La constellation ne
bloque pas le contenu dessous ; si l'utilisateur change d'onglet, une
pilule discrète signale le travail en cours. À la fin : la constellation
descend, les cartes se matérialisent à leur emplacement exact dans la
liste, haptique d'arrivée, toast d'annulation. Échec ou timeout modèle
(45 s) : les fragments nettoyés se déposent quand même, sans message
technique ni perte — et si l'app est fermée pendant le traitement, la
migration au lancement dépose les cartes restées en organisation.

### Nettoyage déterministe des fragments

`FragmentCleaner` (dans `LocalParser.swift`) : étiquettes sans liaison de
tête ni date de queue (« et anglais pour mercredi » → « Anglais »),
détails supprimés quand ils sont bruts, multi-sujets ou redondants
(« histoire et allemand pour jeudi » ne s'affiche plus sous aucune
carte), vrai contexte conservé. Appliqué aux chips, aux titres
provisoires, aux sorties du modèle, au dépôt en cas d'échec et, par
migration, aux anciennes données déjà rangées. Banc d'extraction :
46 vérifications, toutes réussies, dont 14 nouvelles sur le nettoyage.

## v3 — fiabilité, désintégration, dictée réparée

Retour de l'utilisateur sur la v2 (testée sur iPhone le 2026-12-13) : « beaucoup
mieux », mais clavier à rétracter après envoi, modèle encore faillible
(dates fausses, matières et heures inventées), demande d'une animation
signature de désintégration/reconstruction, et crash du bouton de dictée.

### Clavier et animation signature

- Après l'envoi, le clavier se rétracte immédiatement.
- La note saisie se désintègre en particules fines monochromes
  (jusqu'à ~720, Canvas + TimelineView à la fréquence de l'écran),
  vague de désintégration de gauche à droite, texte fantôme qui se défait
  en flou, puis vol en courbes de Bézier avec turbulence légère vers
  l'emplacement **exact** de la première carte créée (positions mesurées
  par GeometryReader/preference keys), qui se matérialise en flou/fondu
  avec le texte reformulé. Haptique synchronisée : impulsion douce au
  départ, notification de succès à l'arrivée.
- Même langage de motion partout : complétion d'une tâche en
  désintégration douce depuis sa ligne, orbe réactive, entrées en cascade,
  transitions d'onglets. Réduire les animations = fondu simple, aucune
  particule.
- Défauts v2 corrigés : contrôles de capture en icônes + libellés complets
  dessous (plus aucun « Dic… »), insets bas de scroll partout (le bouton +
  et la tab bar ne chevauchent plus le contenu), brief en taille maîtrisée
  et phrases naturelles, vouvoiement professionnel cohérent partout.

### Modèle plus fiable : LFM3-1.7B Q6_K

Recherche de décembre 2026, candidats évalués : Qwen3.5-2B en Q5/Q6,
Qwen3.5-4B (2,74 Go, RAM ~3,7-4,1 Go : trop lourd pour un usage fluide
sur iPhone 16e 8 Go), LFM3-1.7B, Gemma 4 E2B/E4B (2,6-5 Go, pas
d'avantage clair en extraction), MiniCPM5-2B (français non officiel,
mélanges d'anglais constatés), Spark-X2.6-4B (chinois/anglais seulement).

Choix : **LFM3-1.7B Q6_K** (Liquid AI, 27 octobre 2026), GGUF de
1 427 638 304 octets contre 1 280 835 840 pour l'ancien Qwen3.5-2B
Q4_K_M — poids comparable, téléchargement de ~1,43 Go. Modèle conçu pour
les agents locaux et l'extraction structurée : IFEval 96,7, IFStruct
93,7, BFCL V4 71,4 (benchmarks vendeur, à confirmer en usage réel),
français parmi les 16 langues annoncées, fidélité Q6_K mesurée à 96,1 %
(top-1 WikiText-2) contre ~86,7 % en Q4_K_M. Architecture `lfm3`
supportée par le llama.cpp b12977 déjà embarqué. Température 0,1 et
top_k 50 selon les recommandations de Liquid. Licence LFM Open License
v1.0 (gratuit sous 10 M$ de chiffre d'affaires) — moins permissive
qu'Apache 2.0, à noter pour une commercialisation à grande échelle.

Migration douce : l'ancien moteur reste actif et l'app pleinement
utilisable pendant le téléchargement du nouveau (bannière Aujourd'hui +
Réglages, progression réelle, pause/reprise) ; il n'est supprimé qu'une
fois le nouveau fichier validé (taille + en-tête GGUF). Jamais de double
stockage durable. Données utilisateur inchangées, décodage tolérant des
anciens champs.

Sources : benchgen.com/models/liquid-ai/lfm3-1-7b ·
ai-tldr.dev/models/lfm3-1-7b · llmhardware.io/guides/lfm3-hardware-requirements ·
docs.liquid.ai/deployment/on-device/llama-cpp/structured-output ·
huggingface.co/LiquidAI/LFM3-1.7B-GGUF (révision épinglée
cd0c74c575b5c416f3011b5b4c298077f26ca8c2) ·
huggingface.co/ngquocvinh/LFM3-1.7B-GGUF (fidélité de quantification) ·
micdrop.dev/docs/local-models/explorations/lfm3 (risque français) ·
gpuwerk.com/blog/best-small-language-models.

### Garde-fous anti-invention

La fiabilité ne vient pas que du modèle. `ExtractionValidator` applique,
après chaque sortie du modèle :

1. **Dates déterministes souveraines** : `LocalParser` résout les dates
   explicites par fragment (« SI pour vendredi », « maths pour jeudi »)
   et le modèle ne peut pas les contredire.
2. **Aucune heure inventée** : `hasTime` n'est vrai que si l'utilisateur a
   écrit un horaire ; sinon seul le jour s'affiche (rappel interne à 9 h,
   jamais présenté comme une échéance).
3. **Traçabilité** : chaque carte doit partager du vocabulaire réel avec
   la capture ; noms propres et nombres du titre doivent exister dans le
   texte (« Appeler Sophie » rejeté si le texte dit « appeler Marc »).
4. **Date modèle non fondée retirée** ; détail inventé retiré si moins de
   30 % de ses mots figurent dans la capture.
5. **Couverture** : un fragment daté oublié par le modèle est réinjecté
   depuis l'analyse locale. Déduplication des titres quasi identiques.
6. Prompt avec règles absolues anti-invention, few-shot français (dont le
   cas réel de l'utilisateur), indices de dates par fragment, température 0,1,
   grammaire GBNF (JSON valide par construction).

Tests : `Tools/ExtractionTests/main.swift`, 18 groupes de cas français,
**32/32 vérifications réussies**, dont le cas réel v2 (maths mercredi
faux, allemand/anglais inventés, heures fabriquées → 3 cartes justes,
maths jeudi 17, SI vendredi 18, aucune heure affichée). Limite honnête :
sorties modèle simulées ; le banc prouve les garde-fous, pas la qualité
brute du modèle sur l'iPhone.

### Dictée : crash corrigé + SpeechTranscriber

Crash v2, causes identifiées dans l'ancien `SpeechService` : tap audio
installé avec le format de sortie du nœud d'entrée (potentiellement
invalide avant activation complète de la session — exception Objective-C
non rattrapable en Swift), appels `append`/`endAudio`/`cancel` depuis
plusieurs threads sans synchronisation, annulation de la tâche dans son
propre callback, envoi immédiat sans attendre la transcription finale.

Correctifs : format matériel (`nil`) validé explicitement, porte audio
sérialisée (`LegacyAudioGate`), finalisation attendue avec délai maximal,
aucun déballage forcé. Une dictée qui échoue affiche un message, jamais
un crash.

Nouveau moteur principal : **SpeechTranscriber** (iOS 26), modèle de
transcription d'Apple. WER français mesuré ~7,6 % contre ~17,1 % pour
l'ancienne dictée (parole lue, protocole Whisper Notes) ; résultats
volatils en direct puis segments finaux ; pack français téléchargé et
géré par le système via `AssetInventory` (progression réelle dans
Réglages, libération possible, taille non épinglable par l'app) ;
streaming natif, orbe réactive au niveau de voix, envoi automatique
après transcription finale — les derniers mots ne sont pas perdus.
Filet de sécurité : ancien `SFSpeechRecognizer` durci si le nouveau
moteur n'est pas disponible pour le français sur l'appareil.

Arbitrage assumé : Parakeet Ultra via FluidAudio affiche un meilleur WER
français mesuré (~5,2 %), mais intégration SwiftPM risquée dans la chaîne
xtool (traits Swift 6.2, binary target, sous-systèmes TTS/diarisation) et
pas de transcription partielle française temps réel. WhisperKit
large-v3-turbo (~6,0 % WER, 626 Mo) reste une option future. Sources :
whispernotes.app/fr/blog/apple-speech-vs-whisper ·
github.com/FluidInference/FluidAudio · github.com/argmaxinc/argmax-oss-swift.

## Architecture

- **SwiftUI iOS 26**, MV : vues déclaratives + stores `@MainActor @Observable`.
- **Moteur IA** : llama.cpp officiel (ggml-org, release b12977, XCFramework
  épinglé par checksum), backend Metal. Wrapper `LlamaEngine.swift` :
  file série, streaming, annulation, cache de préfixe KV, préchargement,
  rechargement propre lors de la bascule de modèle.
- **Modèle unique** : LFM3-1.7B Q6_K (voir ci-dessus), téléchargé depuis
  Hugging Face à révision épinglée, progression réelle, pause/reprise,
  vérification taille + en-tête. Pas dans l'IPA.
- **Extraction** : grammaire GBNF, template ChatML, réflexion désactivée,
  indices de dates déterministes par fragment, validation croisée.
- **Voix** : SpeechTranscriber fr_FR en direct + filet durci.
  **Photo** : OCR Vision sur l'appareil.
- **Persistance** : JSON atomique dans Application Support, réglages en
  UserDefaults, notifications locales, export Markdown.
- **Design** : monochrome noir profond/blanc/gris, aucun bleu, orbe
  signature, typographie éditoriale serif, Dynamic Type et VoiceOver.

## Build

```bash
source ~/cadence-build/env.sh
cd ~/workspace/cadence
xtool dev build --ipa -c release
```

Produit `xtool/Cadence.ipa` non signé (bundle `com.cadence.app`,
version 9.0.0, iOS 26 minimum), à signer/installer via SideStore.
Premier build après nettoyage : SwiftPM peut échouer une fois sur
l'extraction du XCFramework (« I/O error ») ; relancer suffit.

Tests d'extraction :

```bash
source ~/cadence-build/env.sh
cd ~/workspace/cadence
swiftc -O Sources/Cadence/Models.swift Sources/Cadence/LocalParser.swift \
  Sources/Cadence/ExtractionValidator.swift \
  Tools/ExtractionTests/main.swift -o /home/hatch/.tmp/extraction-tests
/home/hatch/.tmp/extraction-tests
```

## Limites honnêtes

Compilé ici, **non exécuté sur l'iPhone de l'utilisateur** : vitesse réelle du
nouveau modèle, qualité du français de LFM3 en usage, téléchargement du
pack vocal, fluidité de l'animation à 120 Hz, mode clair, Dynamic Type
et VoiceOver restent à valider sur l'appareil. Aucune mesure tok/s ni
WER sur iPhone 16e n'existe pour ces modèles ; les chiffres cités sont
ceux des sources, pas des mesures maison.
