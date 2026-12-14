import AppIntents
import SwiftUI

/// Ligne d'élément (v11) : titre, détail seulement s'il apporte
/// quelque chose, métadonnées propres en casse de phrase sur une
/// seule ligne (« Tâche · mer. 16 déc. »). Colonne de tête unique
/// de 36 pt — case à cocher pour les tâches, icône de type sinon —
/// alignée au pixel sur toutes les lignes, hairlines en retrait
/// sur la même colonne. Respiration : 14 pt au-dessus et dessous.
struct ItemRow: View {
    let item: ActionItem
    /// Done Sinks : barrée en douceur avant de couler sous la
    /// ligne « Terminé » (le statut suit une fraction de seconde
    /// plus tard, le temps de lire le geste).
    var forceDone: Bool = false
    var onToggleDone: (() -> Void)?
    var onSelect: (() -> Void)?

    private var isDone: Bool { item.status == .done || forceDone }
    @State private var burst = false
    /// Flash jaune bref de la carte à la complétion (séquence
    /// Task Row, SwiftPieces, réimplémentée) : la carte accuse
    /// réception avant de se consumer.
    @State private var flash = false
    /// Disparition v18 : la carte se contracte très légèrement,
    /// s'efface en fondu et en flou pendant que ses grains fins
    /// partent dans l'Archive. Aucun masque, aucun front.
    @State private var vanishing = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.cadenceScreenActive) private var screenActive
    @Environment(DisintegrationCoordinator.self) private var disintegration

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.md) {
            leadingControl

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(isDone ? DS.inkTertiary : DS.ink)
                    .strikethrough(isDone, color: DS.inkTertiary)
                    .animation(DS.Motion.fade, value: isDone)
                    .fixedSize(horizontal: false, vertical: true)

                if let detail = visibleDetail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(DS.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                metaLine
            }
            .padding(.top, 1)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, DS.Space.lg)
        .softCard()
        .overlay {
            UnevenRoundedRectangle(
                topLeadingRadius: 26, bottomLeadingRadius: 18,
                bottomTrailingRadius: 26, topTrailingRadius: 18,
                style: .continuous
            )
            .fill(DS.accent.opacity(flash ? 0.16 : 0))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .measureItemFrame(id: screenActive ? item.id : nil)
        .materializing(
            disintegration.materializingIDs.contains(item.id),
            reduceMotion: reduceMotion
        )
        .animation(DS.Motion.standard, value: disintegration.materializingIDs)
        .opacity(vanishing ? 0 : 1)
        .scaleEffect(vanishing && !reduceMotion ? 0.985 : 1)
        .blur(radius: vanishing && !reduceMotion ? 3 : 0)
        .offset(y: vanishing && !reduceMotion ? 4 : 0)
        .onChange(of: forceDone) { _, done in
            guard done else {
                vanishing = false
                flash = false
                return
            }
            // Séquence v18, simple et physique : flash bref,
            // coche qui se dessine, puis la carte s'efface en
            // se contractant pendant que les grains convergent
            // dans l'Archive. Un seul mouvement, rien d'artificiel.
            withAnimation(.easeOut(duration: 0.14)) { flash = true }
            Task {
                try? await Task.sleep(for: .milliseconds(160))
                withAnimation(.easeIn(duration: 0.4)) { flash = false }
            }
            withAnimation(
                reduceMotion ? DS.Motion.fade
                    : .easeInOut(duration: 0.55).delay(0.14)
            ) {
                vanishing = true
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Modifier") { onSelect?() }
        // v19 : annotation à l'écran — Siri AI sait de quelle
        // carte on parle quand elle est visible.
        .appEntityIdentifier(
            EntityIdentifier(for: CadenceTaskEntity.self, identifier: item.id)
        )
    }

    @ViewBuilder
    private var leadingControl: some View {
        if let onToggleDone, item.kind == .task {
            Button {
                onToggleDone()
            } label: {
                ZStack {
                    // Éclat bref à la complétion (principe Reaction
                    // Toggle) : un anneau jaune qui s'étend et
                    // s'efface, une seule fois, jamais au repos.
                    Circle()
                        .strokeBorder(DS.accent.opacity(burst ? 0 : 0.55), lineWidth: 1.5)
                        .frame(width: 24, height: 24)
                        .scaleEffect(burst ? 1.9 : 1)
                    // Anneau net ; coché = le disque jaune/encre
                    // naît en morphing depuis le centre, la coche
                    // se pose dessus, puis la carte part en
                    // particules vers l'icône Archive (Dust delete,
                    // DesignBookmark Motion).
                    Circle()
                        .strokeBorder(
                            isDone ? DS.accent : DS.inkTertiary.opacity(0.7),
                            lineWidth: 1.5
                        )
                        .frame(width: 24, height: 24)
                    if isDone {
                        Circle()
                            .fill(DS.accent)
                            .frame(width: 24, height: 24)
                            .transition(.scale(scale: 0.35).combined(with: .opacity))
                    }
                    // Coche dessinée au trait (Task Row) : elle se
                    // trace dans le disque jaune, puis pop.
                    CheckMarkShape()
                        .trim(from: 0, to: isDone ? 1 : 0)
                        .stroke(
                            DS.primaryLabel,
                            style: StrokeStyle(
                                lineWidth: 2.4, lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .frame(width: 13, height: 10)
                        .scaleEffect(isDone && !reduceMotion ? 1.08 : 1)
                        .animation(
                            reduceMotion ? DS.Motion.fade
                                : .spring(duration: 0.34, bounce: 0.45)
                                    .delay(0.05),
                            value: isDone
                        )
                }
                .animation(
                    reduceMotion ? DS.Motion.fade
                        : .spring(duration: 0.36, bounce: 0.42),
                    value: isDone
                )
                .onChange(of: isDone) { _, done in
                    guard done, !reduceMotion else { return }
                    burst = false
                    withAnimation(.easeOut(duration: 0.45)) { burst = true }
                }
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                .offset(x: -4, y: -4)
            }
            .buttonStyle(CadencePressStyle())
            .frame(width: 36, height: 36, alignment: .topLeading)
            .accessibilityLabel(isDone ? "Marquer comme à faire" : "Marquer comme terminée")
        } else {
            Image(systemName: item.kind.symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(DS.inkSecondary)
                .frame(width: 36, height: 36)
                .background(DS.surfaceSecondary, in: .circle)
                .accessibilityHidden(true)
        }
    }

    /// Détail affiché uniquement s'il n'est pas redondant avec titre/date.
    private var visibleDetail: String? {
        let detail = item.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !detail.isEmpty else { return nil }
        if item.kind == .task || item.kind == .event {
            let cleaned = AIService.cleanedDetail(detail, title: item.title, date: item.date)
            return cleaned.isEmpty ? nil : cleaned
        }
        return detail
    }

    /// Une seule ligne propre : type · date · priorité, en caption
    /// SF casse de phrase, jamais de retour maladroit. L'échéance
    /// dépassée se signale par le poids, pas par une couleur.
    private var metaLine: some View {
        HStack(spacing: 5) {
            Text(item.kind.label)
            if let date = item.date {
                Text("·").accessibilityHidden(true)
                if item.hasTime {
                    Image(systemName: "clock")
                        .font(.system(size: 10, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(AIService.shortDate(date, hasTime: item.hasTime))
                    .foregroundStyle(isOverdue(date) ? DS.ink : DS.inkTertiary)
                    .fontWeight(isOverdue(date) ? .semibold : .regular)
            }
            if item.priority == .high, !isDone {
                // Chip Prioritaire (Task Row) : jaune dosé,
                // lisible d'un coup d'œil, jamais criard.
                Text("Prioritaire")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DS.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(DS.accentSoft, in: .capsule)
            }
        }
        .font(DS.meta)
        .foregroundStyle(DS.inkTertiary)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .padding(.top, 2)
    }

    private func isOverdue(_ date: Date) -> Bool {
        date < Date() && !Calendar.current.isDateInToday(date)
    }
}

/// Liste v12 : cartes douces organiques espacées, chacune lisible
/// comme un objet rangé — fini les lignes plates séparées par des
/// filets sur fond noir (constat v11 : trop simple, trop vide).
struct ItemList: View {
    let items: [ActionItem]
    /// Cartes en train de couler (barrées, pas encore terminées
    /// dans les données) : elles restent à leur place le temps
    /// du geste, puis rejoignent le bas, sous la ligne.
    var sinkingIDs: Set<UUID> = []
    /// Faux sur Aujourd'hui (v14) : une note cochée disparaît vers
    /// l'Archive au lieu de s'accumuler sous « Terminé ».
    var showsDoneSection: Bool = true
    var onToggleDone: ((ActionItem) -> Void)?
    var onSelect: (ActionItem) -> Void
    /// Suppression par glissement (v15), événements compris :
    /// swipe gauche, action Supprimer, dissolution Thanos,
    /// annulation via l'île.
    var onDelete: ((ActionItem) -> Void)?
    /// Report à demain (v16, bulle Reporter du swipe) : seulement
    /// pour les éléments datés non terminés.
    var onSnooze: ((ActionItem) -> Void)?
    var menu: ((ActionItem) -> AnyView)?

    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    /// Swipe Action Row (SwiftPieces) : une seule ligne ouverte
    /// à la fois dans la liste, les autres se referment.
    @State private var openRowID: UUID?

    /// Done Sinks (SwiftPieces, réimplémenté) : les terminées
    /// coulent sous une ligne « Terminé », les actives remontent.
    /// Combiné aux particules vers l'Archive : barrer, couler,
    /// et la poussière part dans la corbeille — un seul geste lu.
    private var activeItems: [ActionItem] {
        items.filter { $0.status != .done }
    }
    private var doneItems: [ActionItem] {
        showsDoneSection ? items.filter { $0.status == .done } : []
    }

    var body: some View {
        VStack(spacing: DS.Space.sm + 2) {
            ForEach(Array(activeItems.enumerated()), id: \.element.id) { index, item in
                row(item, index: index)
            }
            if !doneItems.isEmpty {
                doneDivider
                    .transition(.opacity)
                ForEach(Array(doneItems.enumerated()), id: \.element.id) { index, item in
                    row(item, index: activeItems.count + index)
                        .opacity(0.72)
                }
            }
        }
        .animation(
            reduceMotion ? DS.Motion.fade : DS.Motion.standard,
            value: items.map { "\($0.id)-\($0.status.rawValue)" }
        )
        .onAppear { appeared = true }
    }

    private var doneDivider: some View {
        HStack(spacing: DS.Space.sm) {
            Text("Terminé")
                .font(.caption.weight(.semibold))
                .foregroundStyle(DS.inkTertiary)
            Rectangle()
                .fill(DS.hairline)
                .frame(height: 1)
            Text("\(doneItems.count)")
                .font(.caption)
                .foregroundStyle(DS.inkTertiary)
                .contentTransition(.numericText())
        }
        .padding(.top, DS.Space.sm)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Terminé, \(doneItems.count) éléments")
    }

    private func row(_ item: ActionItem, index: Int) -> some View {
        swipeWrapped(item) {
            itemRow(item, index: index)
        }
        .modifier(RowAccessibilityActions(
            onDelete: onDelete.map { delete in { delete(item) } },
            onSnooze: canSnooze(item)
                ? { onSnooze?(item) } : nil,
            completeLabel: item.kind == .task && onToggleDone != nil
                ? (item.status == .done ? "Rouvrir" : "Terminer")
                : nil,
            onComplete: { onToggleDone?(item) }
        ))
    }

    private func canSnooze(_ item: ActionItem) -> Bool {
        onSnooze != nil && item.date != nil && item.status != .done
    }

    @ViewBuilder
    private func swipeWrapped<Content: View>(
        _ item: ActionItem, @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        if let onDelete {
            SwipeToDeleteRow(
                rowID: item.id,
                openRowID: $openRowID,
                hapticsEnabled: store.hapticsEnabled,
                canComplete: item.kind == .task && onToggleDone != nil,
                isDone: item.status == .done,
                onComplete: { onToggleDone?(item) },
                onSnooze: canSnooze(item)
                    ? { onSnooze?(item) } : nil,
                onDelete: { onDelete(item) },
                content: content
            )
        } else {
            content()
        }
    }

    private func itemRow(_ item: ActionItem, index: Int) -> some View {
        ItemRow(
            item: item,
            forceDone: sinkingIDs.contains(item.id),
            onToggleDone: { onToggleDone?(item) },
            onSelect: { onSelect(item) }
        )
        .onTapGesture { onSelect(item) }
        .contextMenu {
            if let menu { menu(item) }
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared || reduceMotion ? 0 : 12)
        .scaleEffect(appeared || reduceMotion ? 1 : 0.985, anchor: .top)
        .animation(
            reduceMotion ? DS.Motion.fade
                : DS.Motion.cascade.delay(Double(min(index, 8)) * 0.045),
            value: appeared
        )
        .transition(.asymmetric(
            // Annulation (Undo Pill) : la carte repousse depuis
            // le bas, là où vit la pilule Annuler.
            // Retour d'annulation (v17, revu en entier) : la
            // carte repousse à sa place exacte, centrée, sans
            // rebond ni glissement latéral ; les voisines
            // s'écartent sur la même courbe, un seul mouvement.
            insertion: .opacity
                .combined(with: .scale(
                    scale: reduceMotion ? 1 : 0.96, anchor: .center
                ))
                .combined(with: .offset(y: reduceMotion ? 0 : 8)),
            // Sortie vers la corbeille : la carte s'efface en
            // glissant vers le bas-droite, là où vivent ses
            // particules et l'icône Archive.
            removal: .opacity
        ))
    }
}

/// État vide v16 : le gros blob central a disparu (demande
/// de l'utilisateur, capture du 14 décembre). À la place, l'épure :
/// micro-étincelle jaune, typographie éditoriale alignée à
/// gauche comme le reste de l'écran, et trois lignes fantômes
/// qui s'estompent — la promesse des cartes à venir, sans
/// masse, sans animation permanente, Touch Grid en fond.
struct EmptyState: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                Image(systemName: "sparkle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.accent)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .foregroundStyle(DS.ink)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(DS.inkSecondary)
                    .lineSpacing(3)
                    .frame(maxWidth: 320, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: DS.Space.sm + 2) {
                ghostRow(titleWidth: 172, metaWidth: 104)
                    .opacity(0.85)
                ghostRow(titleWidth: 138, metaWidth: 88)
                    .opacity(0.5)
                ghostRow(titleWidth: 196, metaWidth: 118)
                    .opacity(0.26)
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, DS.Space.xl)
        .accessibilityElement(children: .combine)
    }

    /// Carte fantôme : même géométrie qu'une vraie carte, contenu
    /// réduit à un anneau et deux barres de squelette.
    private func ghostRow(titleWidth: CGFloat, metaWidth: CGFloat) -> some View {
        HStack(alignment: .top, spacing: DS.Space.md) {
            Circle()
                .strokeBorder(DS.ink.opacity(0.16), lineWidth: 1.5)
                .frame(width: 24, height: 24)
                .frame(width: 36, height: 36, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 7) {
                Capsule()
                    .fill(DS.ink.opacity(0.10))
                    .frame(width: titleWidth, height: 11)
                Capsule()
                    .fill(DS.ink.opacity(0.06))
                    .frame(width: metaWidth, height: 8)
            }
            .padding(.top, 3)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, DS.Space.lg)
        .softCard(fill: DS.surface.opacity(0.55))
    }
}


/// Actions VoiceOver d'une ligne : seulement celles qui
/// existent vraiment pour cette carte, jamais d'action morte.
struct RowAccessibilityActions: ViewModifier {
    var onDelete: (() -> Void)?
    var onSnooze: (() -> Void)?
    var completeLabel: String?
    var onComplete: () -> Void

    func body(content: Content) -> some View {
        content
            .modifier(CompleteAction(
                label: onDelete == nil ? nil : "Supprimer",
                action: { onDelete?() }
            ))
            .modifier(SnoozeAction(action: onSnooze))
            .modifier(CompleteAction(
                label: completeLabel, action: onComplete
            ))
    }

    private struct SnoozeAction: ViewModifier {
        var action: (() -> Void)?
        func body(content: Content) -> some View {
            if let action {
                content.accessibilityAction(
                    named: "Reporter à demain"
                ) { action() }
            } else {
                content
            }
        }
    }

    private struct CompleteAction: ViewModifier {
        var label: String?
        var action: () -> Void
        func body(content: Content) -> some View {
            if let label {
                content.accessibilityAction(named: label) { action() }
            } else {
                content
            }
        }
    }
}

/// Coche dessinée au trait, tracée par `trim` à la complétion.
struct CheckMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.06,
                              y: rect.minY + rect.height * 0.55))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.38,
                                 y: rect.minY + rect.height * 0.88))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.96,
                                 y: rect.minY + rect.height * 0.12))
        return path
    }
}

/// Swipe v18, revu après le retour de l'utilisateur (vidéo v17)
/// (« l'animation n'est pas correcte, le bouton pour la
/// supprimer se superpose »). Causes v16 corrigées :
/// - les bulles fixes vivaient derrière la carte et restaient
///   recouvertes pendant le geste : superposition visible ;
/// - la carte revenait à sa place avant de se dissoudre,
///   pendant que les bulles disparaissaient d'un coup ;
/// - les grains naissaient sur une autre courbe que le front.
/// V17 : panneau d'actions propre, dessiné uniquement dans
/// l'espace libéré par le swipe (clippé à cet espace, jamais
/// sous ni sur la carte), boutons pleine hauteur lisibles ;
/// à la suppression, le panneau s'efface pendant que la carte
/// se recentre en se consumant, grains synchronisés au front.
/// Swipe droite : même panneau à gauche, coche Terminer.
struct SwipeToDeleteRow<Content: View>: View {
    let rowID: UUID
    @Binding var openRowID: UUID?
    var hapticsEnabled: Bool
    var canComplete: Bool
    var isDone: Bool
    var onComplete: () -> Void
    var onSnooze: (() -> Void)?
    var onDelete: () -> Void
    @ViewBuilder var content: () -> Content

    @Environment(DisintegrationCoordinator.self) private var disintegration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var offsetX: CGFloat = 0
    @State private var revealed = false
    @State private var engaged = false
    @State private var crossedFull = false
    @State private var crossedComplete = false
    @State private var dissolving = false
    @State private var actionsFaded = false
    @State private var vanishing = false
    @State private var frame: CGRect = .zero

    private let actionWidth: CGFloat = 68
    private let actionGap: CGFloat = 8
    private var revealWidth: CGFloat {
        onSnooze == nil
            ? actionWidth + actionGap
            : actionWidth * 2 + actionGap * 2
    }
    private var fullThreshold: CGFloat { revealWidth + 64 }
    private let completeThreshold: CGFloat = 96

    var body: some View {
        ZStack(alignment: .topLeading) {
            trailingActions
            leadingAction
            // v18, cause des boutons morts : l'overlay « toucher
            // pour refermer » était appliqué APRÈS .offset, donc
            // son cadre restait à la position d'origine de la
            // carte et recouvrait Reporter/Supprimer, avalant
            // tous les taps. Il vit maintenant AVANT l'offset :
            // il voyage avec la carte et ne couvre qu'elle.
            content()
                .overlay {
                    if revealed, !dissolving {
                        Color.clear
                            .contentShape(.rect)
                            .onTapGesture { close() }
                    }
                }
                .opacity(vanishing ? 0 : 1)
                .scaleEffect(vanishing && !reduceMotion ? 0.985 : 1)
                .blur(radius: vanishing && !reduceMotion ? 3 : 0)
                .offset(x: offsetX, y: vanishing && !reduceMotion ? 4 : 0)
        }
        .background(
            GeometryReader { geometry in
                Color.clear
                    .onAppear { frame = geometry.frame(in: .global) }
                    .onChange(of: geometry.frame(in: .global)) { _, new in
                        frame = new
                    }
            }
        )
        .simultaneousGesture(dragGesture)
        .onChange(of: openRowID) { _, open in
            if open != rowID, revealed, !dissolving { close() }
        }
    }

    // MARK: Panneaux d'actions (espace libéré uniquement)

    /// Panneau droit : clippé à la largeur libérée par le swipe,
    /// ancré au bord droit. Rien ne déborde sous la carte, rien
    /// ne la recouvre : Supprimer apparaît d'abord, Reporter
    /// ensuite, comme les actions système. Au cran de swipe
    /// complet, Supprimer prend toute la largeur libérée en
    /// jaune plein et Reporter s'efface.
    @ViewBuilder
    private var trailingActions: some View {
        let freed = min(max(-offsetX, 0), frame.width)
        if frame.width > 0, freed > 1 {
            let armed = offsetX < -fullThreshold
            HStack(spacing: actionGap) {
                Color.clear.frame(width: 0)
                if let onSnooze, !armed {
                    actionButton(
                        symbol: "clock.arrow.circlepath",
                        label: "Reporter",
                        fill: DS.surfaceSecondary,
                        foreground: DS.ink,
                        width: actionWidth
                    ) { snooze(onSnooze) }
                    .transition(.opacity)
                }
                actionButton(
                    symbol: "trash",
                    label: "Supprimer",
                    fill: armed ? DS.accent : DS.ink,
                    foreground: armed ? DS.primaryLabel : DS.background,
                    width: armed
                        ? max(freed - actionGap, actionWidth)
                        : actionWidth
                ) { delete() }
            }
            .frame(
                width: armed ? freed : revealWidth,
                alignment: .trailing
            )
            .frame(width: freed, alignment: .trailing)
            .clipped()
            .frame(maxWidth: .infinity, alignment: .trailing)
            .opacity(actionsFaded ? 0 : 1)
            .animation(DS.Motion.responsive, value: armed)
            .allowsHitTesting(revealed && !dissolving)
            .accessibilityHidden(true)
        }
    }

    /// Panneau gauche (Terminer / Rouvrir), même principe.
    @ViewBuilder
    private var leadingAction: some View {
        let freed = min(max(offsetX, 0), frame.width)
        if frame.width > 0, freed > 1, canComplete {
            let armed = offsetX > completeThreshold
            actionButton(
                symbol: isDone ? "arrow.uturn.backward" : "checkmark",
                label: isDone ? "Rouvrir" : "Terminer",
                fill: armed ? DS.accent : DS.surfaceSecondary,
                foreground: armed ? DS.primaryLabel : DS.ink,
                width: armed
                    ? max(freed - actionGap, actionWidth)
                    : actionWidth
            ) { complete() }
            .frame(
                width: armed ? freed : actionWidth + actionGap,
                alignment: .leading
            )
            .frame(width: freed, alignment: .leading)
            .clipped()
            .opacity(actionsFaded ? 0 : 1)
            .animation(DS.Motion.responsive, value: armed)
            .allowsHitTesting(revealed && !dissolving)
            .accessibilityHidden(true)
        }
    }

    private func actionButton(
        symbol: String, label: String, fill: Color,
        foreground: Color, width: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(foreground)
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .background(
                fill,
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
            .contentShape(.rect)
        }
        .buttonStyle(CadencePressStyle())
    }

    // MARK: Geste

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                guard !dissolving else { return }
                let dx = value.translation.width
                let dy = value.translation.height
                if !engaged {
                    guard abs(dx) > abs(dy) * 1.4 else { return }
                    engaged = true
                }
                let base: CGFloat = revealed ? (offsetX > 0 ? actionWidth + actionGap : -revealWidth) : 0
                var proposed = base + dx
                if proposed > 0 {
                    if canComplete {
                        let cap = completeThreshold + 40
                        if proposed > cap {
                            proposed = cap + (proposed - cap) * 0.3
                        }
                    } else {
                        proposed = min(proposed * 0.35, 54)
                    }
                }
                if proposed < -fullThreshold - 48 {
                    proposed = -fullThreshold - 48
                        + (proposed + fullThreshold + 48) * 0.32
                }
                offsetX = proposed
                let crossed = offsetX < -fullThreshold
                if crossed != crossedFull {
                    crossedFull = crossed
                    if crossed, hapticsEnabled {
                        UIImpactFeedbackGenerator(style: .rigid)
                            .impactOccurred(intensity: 0.8)
                    }
                }
                let crossedC = canComplete && offsetX > completeThreshold
                if crossedC != crossedComplete {
                    crossedComplete = crossedC
                    if crossedC, hapticsEnabled {
                        UIImpactFeedbackGenerator(style: .rigid)
                            .impactOccurred(intensity: 0.8)
                    }
                }
            }
            .onEnded { value in
                defer {
                    engaged = false
                    crossedFull = false
                    crossedComplete = false
                }
                guard engaged, !dissolving else { return }
                let predicted = value.predictedEndTranslation.width
                    + (revealed && offsetX < 0 ? -revealWidth : 0)
                if canComplete, offsetX > completeThreshold {
                    complete()
                } else if canComplete, offsetX > 44 {
                    withAnimation(
                        reduceMotion ? DS.Motion.fade : DS.Motion.responsive
                    ) {
                        offsetX = actionWidth + actionGap
                        revealed = true
                    }
                    openRowID = rowID
                } else if offsetX < -fullThreshold || predicted < -300 {
                    delete()
                } else if offsetX < -44 {
                    withAnimation(
                        reduceMotion ? DS.Motion.fade : DS.Motion.responsive
                    ) {
                        offsetX = -revealWidth
                        revealed = true
                    }
                    openRowID = rowID
                } else {
                    close()
                }
            }
    }

    private func close() {
        withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.responsive) {
            offsetX = 0
            revealed = false
        }
        if openRowID == rowID { openRowID = nil }
    }

    private func complete() {
        // Le panneau s'efface, la carte se recentre, puis la
        // séquence de complétion (flash, coche, dissolution
        // vers l'Archive) joue à sa place, sans superposition.
        withAnimation(DS.Motion.fade) { actionsFaded = true }
        withAnimation(
            reduceMotion ? DS.Motion.fade : DS.Motion.responsive
        ) {
            offsetX = 0
            revealed = false
        }
        if openRowID == rowID { openRowID = nil }
        if hapticsEnabled {
            UINotificationFeedbackGenerator()
                .notificationOccurred(.success)
        }
        Task {
            try? await Task.sleep(for: .milliseconds(180))
            onComplete()
            actionsFaded = false
        }
    }

    private func snooze(_ action: @escaping () -> Void) {
        close()
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        Task {
            try? await Task.sleep(for: .milliseconds(160))
            action()
        }
    }

    /// Suppression v17 : une seule chorégraphie. Le panneau
    /// s'efface en fondu pendant que la carte se recentre, et
    /// la dissolution démarre aussitôt, grains synchronisés au
    /// front (même courbe, même durée, même rectangle). La
    /// liste se referme, l'île propose l'annulation.
    private func delete() {
        guard !dissolving else { return }
        dissolving = true
        revealed = false
        if openRowID == rowID { openRowID = nil }
        if reduceMotion {
            withAnimation(DS.Motion.fade) {
                offsetX = 0
                actionsFaded = true
            }
            Task {
                try? await Task.sleep(for: .milliseconds(200))
                onDelete()
            }
            return
        }
        withAnimation(.easeOut(duration: 0.18)) { actionsFaded = true }
        withAnimation(.easeOut(duration: 0.24)) { offsetX = 0 }
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            disintegration.beginThanos(
                rect: frame,
                fromRight: true,
                haptics: hapticsEnabled,
                reduceMotion: reduceMotion
            )
            withAnimation(.easeInOut(duration: 0.55)) {
                vanishing = true
            }
            try? await Task.sleep(for: .milliseconds(620))
            onDelete()
        }
    }
}
