import AppIntents
import CadenceShared
import SwiftUI
import WidgetKit

// MARK: - Widgets Cadence (v20)
//
// Une vraie liste, pas un résumé : grand et moyen affichent
// les tâches du jour et à venir avec leurs dates, cases
// interactives pour terminer une tâche sans ouvrir l'app, et
// la prise de notes en trois gestes — Écrire, Dicter, Photo —
// qui ouvrent la capture directement dans le bon mode. Petit :
// prochaine échéance + Capturer. Écran verrouillé : propre et
// lisible. Aperçu galerie sur données d'exemple élégantes.
//
// Données : instantané App Group écrit par l'app, groupe résolu
// après réécriture SideStore (voir CadenceShared). Terminer
// depuis le widget dépose une action en attente dans le groupe
// et retire la ligne tout de suite ; l'app applique et
// republie la vérité à sa prochaine ouverture.
// Identité noir/blanc/jaune, sombre et clair, Dynamic Type.

/// Ancre de liaison : sans elle, le lieur élimine tout le
/// code du widget (bibliothèque statique non référencée par
/// le stub d'extension xtool) et l'appex part vide.
@used
let cadenceWidgetAnchor: [Any.Type] = [
    CadenceWidgetBundle.self,
    CadenceHomeWidget.self,
    CadenceCaptureControl.self,
    OpenCaptureControlIntent.self,
    CompleteFromWidgetIntent.self,
]

@main
struct CadenceWidgetBundle: WidgetBundle {
    var body: some Widget {
        CadenceHomeWidget()
        CadenceCaptureControl()
    }
}

// MARK: Entrée et timeline

struct CadenceEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot?
}

struct CadenceProvider: TimelineProvider {
    func placeholder(in context: Context) -> CadenceEntry {
        // Galerie : la vraie liste, sur données d'exemple.
        CadenceEntry(date: Date(), snapshot: .sample)
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (CadenceEntry) -> Void
    ) {
        if context.isPreview {
            completion(CadenceEntry(date: Date(), snapshot: .sample))
        } else {
            completion(CadenceEntry(
                date: Date(), snapshot: WidgetSnapshot.read()
            ))
        }
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<CadenceEntry>) -> Void
    ) {
        let snapshot = WidgetSnapshot.read()
        let now = Date()
        // Rechargement à la prochaine échéance datée, à minuit
        // (la liste change de jour), ou dans une heure au plus
        // tard. L'app recharge aussi à chaque sauvegarde.
        var refresh = now.addingTimeInterval(3600)
        let nextDates = (snapshot?.todayItems ?? [])
            + (snapshot?.upcomingItems ?? [])
        if let nextDate = nextDates.compactMap(\.date)
            .filter({ $0 > now }).min(), nextDate < refresh {
            refresh = nextDate
        }
        if let midnight = Calendar.current.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0),
            matchingPolicy: .nextTime
        ), midnight < refresh {
            refresh = midnight
        }
        completion(Timeline(
            entries: [CadenceEntry(date: now, snapshot: snapshot)],
            policy: .after(refresh)
        ))
    }
}

// MARK: Widget principal

struct CadenceHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: CadenceShared.widgetKind,
            provider: CadenceProvider()
        ) { entry in
            CadenceWidgetView(entry: entry)
        }
        .configurationDisplayName("Cadence")
        .description(
            "Votre liste du jour et à venir, cases à cocher, "
                + "et capture Écrire, Dicter ou Photo."
        )
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryRectangular, .accessoryInline,
        ])
    }
}

struct CadenceWidgetView: View {
    var entry: CadenceEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }
    private var background: Color {
        isDark ? Color(red: 0.04, green: 0.04, blue: 0.04) : .white
    }
    private var ink: Color { isDark ? .white : .black }
    private var inkSecondary: Color {
        isDark ? .white.opacity(0.62) : .black.opacity(0.58)
    }
    private var hairline: Color {
        isDark ? .white.opacity(0.10) : .black.opacity(0.08)
    }
    private var buttonFill: Color {
        isDark ? .white.opacity(0.10) : .black.opacity(0.06)
    }
    private var accent: Color {
        Color(red: 1.0, green: 0.78, blue: 0.16)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                inlineView
            case .accessoryRectangular:
                rectangularView
            case .systemLarge:
                largeView
            case .systemMedium:
                mediumView
            default:
                smallView
            }
        }
        .containerBackground(background, for: .widget)
        .widgetURL(CadenceShared.DeepLink.today.url)
    }

    // MARK: Petit — prochaine échéance + Capturer

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if let snapshot = entry.snapshot {
                if let first = snapshot.todayItems.first
                    ?? snapshot.upcomingItems.first {
                    Text(first.title)
                        .font(.headline)
                        .foregroundStyle(ink)
                        .lineLimit(3)
                        .minimumScaleFactor(0.85)
                    Text(dateText(first))
                        .font(.caption)
                        .foregroundStyle(inkSecondary)
                        .lineLimit(1)
                    if snapshot.todayCount > 1 {
                        Text("et \(snapshot.todayCount - 1) de plus aujourd'hui")
                            .font(.caption2)
                            .foregroundStyle(inkSecondary)
                    }
                } else {
                    Text("Journée dégagée.")
                        .font(.headline)
                        .foregroundStyle(ink)
                    Text("Déchargez une pensée, Cadence la trie.")
                        .font(.caption)
                        .foregroundStyle(inkSecondary)
                        .lineLimit(2)
                }
            } else {
                welcomeText
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                capturePill(
                    label: "Capturer",
                    symbol: "plus",
                    link: .captureWrite,
                    prominent: true
                )
                iconLink(
                    symbol: "mic.fill",
                    link: .captureDictate,
                    label: "Dicter dans Cadence"
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Moyen — liste du jour + prise de notes

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, 7)
            if let snapshot = entry.snapshot {
                if !snapshot.todayItems.isEmpty {
                    listRows(
                        Array(snapshot.todayItems.prefix(3)),
                        titleLines: 1
                    )
                    if snapshot.todayCount > 3 {
                        Text("et \(snapshot.todayCount - 3) de plus aujourd'hui")
                            .font(.caption2)
                            .foregroundStyle(inkSecondary)
                            .padding(.top, 3)
                    }
                } else if !snapshot.upcomingItems.isEmpty {
                    sectionLabel("À venir")
                    listRows(
                        Array(snapshot.upcomingItems.prefix(2)),
                        titleLines: 1
                    )
                } else {
                    Text("Journée dégagée.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ink)
                    Text("Déchargez une pensée, Cadence la trie.")
                        .font(.caption)
                        .foregroundStyle(inkSecondary)
                }
            } else {
                welcomeText
            }
            Spacer(minLength: 4)
            captureBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Grand — aujourd'hui et à venir, en liste

    private var largeView: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, 9)
            if let snapshot = entry.snapshot {
                if snapshot.todayItems.isEmpty
                    && snapshot.upcomingItems.isEmpty {
                    Text("Journée dégagée.")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(ink)
                    Text(
                        "Déchargez une pensée en vrac : Cadence la "
                            + "trie en tâches et rendez-vous datés."
                    )
                    .font(.subheadline)
                    .foregroundStyle(inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                } else {
                    if !snapshot.todayItems.isEmpty {
                        sectionLabel("Aujourd'hui")
                        listRows(
                            Array(snapshot.todayItems.prefix(5)),
                            titleLines: 2
                        )
                        if snapshot.todayCount > 5 {
                            Text(
                                "et \(snapshot.todayCount - 5) de plus "
                                    + "aujourd'hui"
                            )
                            .font(.caption2)
                            .foregroundStyle(inkSecondary)
                            .padding(.top, 3)
                        }
                    }
                    if !snapshot.upcomingItems.isEmpty {
                        sectionLabel("À venir")
                            .padding(.top, snapshot.todayItems.isEmpty ? 0 : 11)
                        listRows(
                            Array(snapshot.upcomingItems.prefix(4)),
                            titleLines: 1
                        )
                    }
                }
            } else {
                welcomeText
            }
            Spacer(minLength: 8)
            captureBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Écran verrouillé

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(.caption2.weight(.bold))
                Text("Cadence")
                    .font(.caption.weight(.semibold))
                if let count = entry.snapshot?.todayCount, count > 0 {
                    Text("· \(count) aujourd'hui")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if let snapshot = entry.snapshot,
               let first = snapshot.todayItems.first
                ?? snapshot.upcomingItems.first {
                Text(first.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Text(dateText(first))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if entry.snapshot != nil {
                Text("Journée dégagée.")
                    .font(.subheadline.weight(.semibold))
            } else {
                Text("Touchez pour capturer.")
                    .font(.subheadline.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetAccentable()
    }

    private var inlineView: some View {
        Group {
            if let snapshot = entry.snapshot,
               let first = snapshot.todayItems.first
                ?? snapshot.upcomingItems.first {
                Text("Cadence · \(first.title)")
            } else {
                Text("Cadence · journée dégagée")
            }
        }
    }

    // MARK: Morceaux

    private var header: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(accent)
                .frame(width: 7, height: 7)
            Text("CADENCE")
                .font(.caption2.weight(.bold))
                .tracking(1.4)
                .foregroundStyle(inkSecondary)
            Spacer(minLength: 0)
            Text(
                Date().formatted(
                    .dateTime.weekday(.abbreviated).day()
                        .locale(Locale(identifier: "fr_FR"))
                )
            )
            .font(.caption2.weight(.semibold))
            .foregroundStyle(inkSecondary)
            if let count = entry.snapshot?.todayCount, count > 0 {
                Text("\(count)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(accent, in: .capsule)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Cadence")
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption2.weight(.bold))
            .tracking(1.1)
            .foregroundStyle(inkSecondary)
            .padding(.bottom, 4)
    }

    private func listRows(_ items: [WidgetItem], titleLines: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(hairline)
                        .frame(height: 1)
                        .padding(.leading, 27)
                }
                itemRow(item, titleLines: titleLines)
            }
        }
    }

    private func itemRow(_ item: WidgetItem, titleLines: Int) -> some View {
        HStack(alignment: .center, spacing: 8) {
            if item.isEvent {
                Image(systemName: "calendar")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(width: 19, height: 19)
                    .accessibilityHidden(true)
            } else {
                // Case interactive : termine la tâche depuis le
                // widget, sans ouvrir l'app.
                Button(intent: CompleteFromWidgetIntent(itemID: item.id)) {
                    Image(
                        systemName: item.isHighPriority
                            ? "exclamationmark.circle" : "circle"
                    )
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(
                        item.isHighPriority ? accent : inkSecondary
                    )
                    .frame(width: 19, height: 19)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Terminer : \(item.title)")
            }
            Text(item.title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(ink)
                .lineLimit(titleLines)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 6)
            Text(shortDateText(item))
                .font(.caption2.weight(.medium))
                .foregroundStyle(inkSecondary)
                .lineLimit(1)
                .layoutPriority(1)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title), \(dateText(item))")
    }

    /// Prise de notes : Écrire, Dicter, Photo — chaque bouton
    /// ouvre la capture directement dans le bon mode.
    private var captureBar: some View {
        HStack(spacing: 6) {
            capturePill(
                label: "Écrire",
                symbol: "keyboard",
                link: .captureWrite,
                prominent: true
            )
            capturePill(
                label: "Dicter",
                symbol: "mic.fill",
                link: .captureDictate,
                prominent: false
            )
            capturePill(
                label: "Photo",
                symbol: "camera.fill",
                link: .capturePhoto,
                prominent: false
            )
        }
    }

    private func capturePill(
        label: String,
        symbol: String,
        link: CadenceShared.DeepLink,
        prominent: Bool
    ) -> some View {
        Link(destination: link.url) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.caption.weight(.bold))
                Text(label)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(prominent ? .black : ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                prominent ? accent : buttonFill,
                in: .capsule
            )
        }
        .accessibilityLabel("\(label) dans Cadence")
    }

    private func iconLink(
        symbol: String,
        link: CadenceShared.DeepLink,
        label: String
    ) -> some View {
        Link(destination: link.url) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(ink)
                .frame(width: 30, height: 30)
                .background(buttonFill, in: .circle)
        }
        .accessibilityLabel(label)
    }

    private var welcomeText: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Votre journée, triée ici.")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("Ouvrez Cadence une fois pour synchroniser la liste.")
                .font(.caption)
                .foregroundStyle(inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Dates

    private func dateText(_ item: WidgetItem) -> String {
        guard let date = item.date else { return item.kindLabel }
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(date) {
            day = "Aujourd'hui"
        } else if calendar.isDateInTomorrow(date) {
            day = "Demain"
        } else {
            day = date.formatted(
                .dateTime.weekday(.abbreviated).day().month(.abbreviated)
                    .locale(Locale(identifier: "fr_FR"))
            )
        }
        if item.hasTime {
            return "\(item.kindLabel) · \(day) · "
                + date.formatted(date: .omitted, time: .shortened)
        }
        return "\(item.kindLabel) · \(day)"
    }

    /// Date courte en bout de ligne : heure si aujourd'hui,
    /// jour sinon. Jamais d'heure inventée.
    private func shortDateText(_ item: WidgetItem) -> String {
        guard let date = item.date else { return "" }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return item.hasTime
                ? date.formatted(date: .omitted, time: .shortened)
                : "Auj."
        }
        if calendar.isDateInTomorrow(date) {
            return item.hasTime
                ? "Dem. " + date.formatted(date: .omitted, time: .shortened)
                : "Demain"
        }
        let day = date.formatted(
            .dateTime.weekday(.abbreviated).day()
                .locale(Locale(identifier: "fr_FR"))
        )
        return item.hasTime
            ? day + " · " + date.formatted(date: .omitted, time: .shortened)
            : day
    }
}

// MARK: Terminer depuis le widget

/// Case interactive de la liste : dépose l'action dans le
/// groupe partagé, retire la ligne de l'instantané tout de
/// suite, recharge les timelines. L'app applique à sa
/// prochaine ouverture et republie la vérité. Si le groupe
/// n'est pas accordé, rien ne bouge — pas de fausse coche.
struct CompleteFromWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Terminer depuis le widget"
    static let isDiscoverable = false

    @Parameter(title: "Élément")
    var itemID: String

    init() {
        itemID = ""
    }

    init(itemID: UUID) {
        self.itemID = itemID.uuidString
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: itemID) else { return .result() }
        let action = PendingWidgetAction(kind: .complete, itemID: id)
        if action.enqueue(), var snapshot = WidgetSnapshot.read() {
            snapshot.removeItem(id: id)
            WidgetCenter.shared.reloadAllTimelines()
        }
        return .result()
    }
}

// MARK: Contrôle Centre de l'iPhone et bouton Action

/// Intent du contrôle : ouvre Cadence directement sur la
/// capture. Vit dans l'extension, comme l'exige le système.
struct OpenCaptureControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Capturer dans Cadence"
    static let openAppWhenRun = true
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        // L'ouverture se fait par lien profond côté app ; le
        // contrôle demande l'écran de capture via les
        // préférences du groupe résolu (v20), consommées au
        // premier plan.
        CadenceShared.sharedDefaults?
            .set("capture", forKey: "cadence.pendingDestination")
        return .result()
    }
}

struct CadenceCaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: CadenceShared.controlKind) {
            ControlWidgetButton(action: OpenCaptureControlIntent()) {
                Label("Capturer", systemImage: "plus.circle.fill")
            }
        }
        .displayName("Capturer dans Cadence")
        .description("Déchargez une pensée en vrac, Cadence la trie sur l'appareil.")
    }
}
