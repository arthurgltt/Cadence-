import AppIntents
import CadenceShared
import SwiftUI
import WidgetKit

// MARK: - Widgets Cadence v25 — monochrome
//
// La même liste sobre que l'app : titre SF, échéance
// à droite en gris, case interactive seulement pour une
// tâche ou liste datée. En bas, Écrire en aplat d'encre, Dicter et
// Photo en icônes — liens profonds cadence://write (et modes
// dictée/photo). Toucher le widget ouvre les Notes
// (cadence://notes). Petit : prochaine échéance + Écrire.
// Verrouillé : propre, titre protégé quand l'appareil est verrouillé.
//
// Données : instantané App Group écrit par l'app, relu et re-trié
// à la date de chaque entrée de timeline. Terminer depuis le
// widget dépose une action en attente dans le groupe et retire la
// ligne tout de suite ; l'app applique et republie la vérité.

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
    var relevance: TimelineEntryRelevance?
}

struct CadenceProvider: TimelineProvider {
    func placeholder(in context: Context) -> CadenceEntry {
        CadenceEntry(date: Date(), snapshot: .sample)
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (CadenceEntry) -> Void
    ) {
        let now = Date()
        if context.isPreview {
            completion(CadenceEntry(date: now, snapshot: .sample))
        } else {
            completion(CadenceEntry(
                date: now,
                snapshot: WidgetSnapshot.read()?.normalized(for: now)
            ))
        }
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<CadenceEntry>) -> Void
    ) {
        let now = Date()
        let raw = WidgetSnapshot.read()
        // Entrées aux heures qui comptent : maintenant, chaque
        // échéance datée des prochaines 18 h, minuit.
        var dates: [Date] = [now]
        if let raw {
            let horizon = now.addingTimeInterval(18 * 3600)
            let itemDates = (raw.todayItems + raw.upcomingItems)
                .compactMap(\.date)
                .filter { $0 > now && $0 <= horizon }
                .sorted()
            dates += itemDates.prefix(5)
        }
        if let midnight = Calendar.current.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0),
            matchingPolicy: .nextTime
        ) {
            dates.append(midnight)
        }
        dates = Array(Set(dates)).sorted()

        let entries = dates.map { date in
            CadenceEntry(
                date: date,
                snapshot: raw?.normalized(for: date),
                relevance: relevance(of: raw, at: date)
            )
        }
        let lastEntry = dates.last ?? now
        let refresh = min(
            lastEntry.addingTimeInterval(1800),
            now.addingTimeInterval(12 * 3600)
        )
        completion(Timeline(
            entries: entries,
            policy: .after(max(refresh, now.addingTimeInterval(900)))
        ))
    }

    /// Smart Stack : le widget remonte quand une échéance approche.
    private func relevance(
        of snapshot: WidgetSnapshot?, at date: Date
    ) -> TimelineEntryRelevance? {
        guard let snapshot = snapshot?.normalized(for: date) else {
            return TimelineEntryRelevance(score: 0.1)
        }
        if let next = snapshot.nextDeadline(at: date),
           let nextDate = next.date, next.hasTime,
           nextDate.timeIntervalSince(date) < 3600 {
            return TimelineEntryRelevance(
                score: 0.9,
                duration: max(60, nextDate.timeIntervalSince(date))
            )
        }
        return TimelineEntryRelevance(
            score: snapshot.todayCount > 0 ? 0.5 : 0.2
        )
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
            "Vos notes du jour et à venir, cases à cocher, "
                + "Écrire, Dicter ou Photo."
        )
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryRectangular, .accessoryCircular,
            .accessoryInline,
        ])
    }
}

// MARK: Palette — miroir du design system de l'app

/// Noir #0A0A0A / blanc #FFFFFF, encre #FAFAFA / #0A0A0A, gris
/// dérivés, aucune couleur. En mode teinté, vibrant ou fond retiré,
/// on rend la main au système : encre sémantique, fond
/// transparent, seuls les éléments `widgetAccentable` prennent
/// la teinte.
private struct Palette {
    var background: Color
    var ink: Color
    var inkSecondary: Color
    var hairline: Color
    var accent: Color
    var accentText: Color
    var onAccent: Color
    var buttonFill: Color

    static func make(
        colorScheme: ColorScheme,
        renderingMode: WidgetRenderingMode,
        showsBackground: Bool
    ) -> Palette {
        guard renderingMode == .fullColor, showsBackground else {
            return Palette(
                background: .clear,
                ink: .primary,
                inkSecondary: .secondary,
                hairline: .primary.opacity(0.16),
                accent: .primary,
                accentText: .primary,
                onAccent: colorScheme == .dark ? .black : .white,
                buttonFill: .primary.opacity(0.12)
            )
        }
        let isDark = colorScheme == .dark
        func hex(_ value: UInt32) -> Color {
            Color(
                red: Double((value >> 16) & 0xFF) / 255,
                green: Double((value >> 8) & 0xFF) / 255,
                blue: Double(value & 0xFF) / 255
            )
        }
        let ink = isDark ? hex(0xFAFAFA) : hex(0x0A0A0A)
        return Palette(
            background: isDark ? hex(0x0A0A0A) : hex(0xFFFFFF),
            ink: ink,
            inkSecondary: ink.opacity(0.55),
            hairline: ink.opacity(0.10),
            accent: ink,
            accentText: ink.opacity(0.55),
            onAccent: isDark ? hex(0x0A0A0A) : hex(0xFFFFFF),
            buttonFill: ink.opacity(0.06)
        )
    }
}

// MARK: Vue

struct CadenceWidgetView: View {
    var entry: CadenceEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground)
    private var showsBackground
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var palette: Palette {
        Palette.make(
            colorScheme: colorScheme,
            renderingMode: renderingMode,
            showsBackground: showsBackground
        )
    }
    private var now: Date { entry.date }
    private var snapshot: WidgetSnapshot? { entry.snapshot }
    private var isAccessibilitySize: Bool {
        dynamicTypeSize.isAccessibilitySize
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                inlineView
            case .accessoryCircular:
                circularView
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
        .containerBackground(palette.background, for: .widget)
        .widgetURL(CadenceShared.DeepLink.notes.url)
    }

    // MARK: Petit — prochaine échéance + Écrire

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 5) {
            header
            Spacer(minLength: 2)
            if let snapshot {
                if let next = snapshot.nextDeadline(at: now) {
                    Text(next.title)
                        .font(.system(.title3).weight(.semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    Text(relativeText(next))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            next.isOverdue(at: now)
                                ? palette.ink : palette.inkSecondary
                        )
                        .lineLimit(1)
                        .invalidatableContent()
                    if snapshot.todayCount > 1 {
                        Text("\(snapshot.todayCount) choses aujourd'hui")
                            .font(.caption2)
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(1)
                    }
                } else {
                    emptyTitle
                }
            } else {
                welcomeTitle
            }
            Spacer(minLength: 2)
            HStack(spacing: 6) {
                writePill
                iconLink(
                    symbol: "mic",
                    link: .captureDictate,
                    label: "Dicter dans Cadence"
                )
                iconLink(
                    symbol: "camera",
                    link: .capturePhoto,
                    label: "Photographier dans Cadence"
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Moyen — la liste du jour + Écrire

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, 6)
            if let snapshot {
                if !snapshot.todayItems.isEmpty {
                    listRows(
                        snapshot.todayItems,
                        limit: isAccessibilitySize ? 2 : 3,
                        totalCount: snapshot.todayCount
                    )
                } else if !snapshot.upcomingItems.isEmpty {
                    sectionLabel("À venir")
                    listRows(
                        snapshot.upcomingItems,
                        limit: isAccessibilitySize ? 2 : 3,
                        totalCount: snapshot.upcomingCount
                    )
                } else {
                    emptyTitle
                }
            } else {
                welcomeTitle
            }
            Spacer(minLength: 4)
            captureBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Grand — aujourd'hui, à venir

    private var largeView: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, 7)
            if let snapshot {
                if snapshot.todayItems.isEmpty
                    && snapshot.upcomingItems.isEmpty {
                    emptyTitle
                } else {
                    if !snapshot.todayItems.isEmpty {
                        sectionLabel("Aujourd'hui")
                        listRows(
                            snapshot.todayItems,
                            limit: isAccessibilitySize ? 2 : 4,
                            totalCount: snapshot.todayCount
                        )
                    }
                    if !snapshot.upcomingItems.isEmpty {
                        sectionLabel("À venir")
                            .padding(
                                .top,
                                snapshot.todayItems.isEmpty ? 0 : 10
                            )
                        listRows(
                            snapshot.upcomingItems,
                            limit: isAccessibilitySize ? 2 : 3,
                            totalCount: snapshot.upcomingCount
                        )
                    }
                }
            } else {
                welcomeTitle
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
                Image(systemName: "square.and.pencil")
                    .font(.caption2.weight(.bold))
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text("Cadence")
                    .font(.caption.weight(.semibold))
                if let count = snapshot?.todayCount, count > 0 {
                    Text("· \(count) aujourd'hui")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .invalidatableContent()
                }
            }
            if let snapshot, let next = snapshot.nextDeadline(at: now) {
                Text(next.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .privacySensitive()
                Text(relativeText(next))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .invalidatableContent()
            } else if snapshot != nil {
                Text("Rien aujourd'hui.")
                    .font(.subheadline.weight(.semibold))
            } else {
                Text("Touchez pour écrire.")
                    .font(.subheadline.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var circularView: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let count = snapshot?.todayCount, count > 0 {
                VStack(spacing: 0) {
                    Text("\(count)")
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .widgetAccentable()
                        .invalidatableContent()
                    Text("à faire")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: "checkmark")
                    .font(.headline.weight(.bold))
                    .widgetAccentable()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            (snapshot?.todayCount ?? 0) > 0
                ? "Cadence, \(snapshot?.todayCount ?? 0) choses aujourd'hui"
                : "Cadence, rien aujourd'hui"
        )
    }

    private var inlineView: some View {
        Group {
            if let snapshot, let next = snapshot.nextDeadline(at: now) {
                Text("Cadence · \(next.title)")
                    .privacySensitive()
            } else {
                Text("Cadence · rien aujourd'hui")
            }
        }
    }

    // MARK: Morceaux

    private var header: some View {
        HStack(spacing: 5) {
            Text("Cadence")
                .font(.system(.caption).weight(.semibold))
                .foregroundStyle(palette.inkSecondary)
            Spacer(minLength: 0)
            Text(dayLabel)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.inkSecondary)
                .invalidatableContent()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(headerAccessibilityLabel)
    }

    private var headerAccessibilityLabel: String {
        let day = now.formatted(
            .dateTime.weekday(.wide).day().month(.wide)
                .locale(Locale(identifier: "fr_FR"))
        )
        if let count = snapshot?.todayCount, count > 0 {
            return "Cadence, \(day), \(count) choses aujourd'hui"
        }
        return "Cadence, \(day)"
    }

    private var dayLabel: String {
        now.formatted(
            .dateTime.weekday(.abbreviated).day()
                .locale(Locale(identifier: "fr_FR"))
        )
    }

    private var emptyTitle: some View {
        Text("Rien aujourd'hui.")
            .font(.system(.title3).weight(.semibold))
            .foregroundStyle(palette.ink)
    }

    private var welcomeTitle: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Vos notes, ici.")
                .font(.system(.title3).weight(.semibold))
                .foregroundStyle(palette.ink)
            Text("Ouvrez Cadence une fois.")
                .font(.caption)
                .foregroundStyle(palette.inkSecondary)
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(palette.inkSecondary)
            .padding(.bottom, 3)
            .accessibilityAddTraits(.isHeader)
    }

    private func listRows(
        _ items: [WidgetItem], limit: Int, totalCount: Int
    ) -> some View {
        let shown = Array(items.prefix(limit))
        let hidden = max(0, totalCount - shown.count)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                itemRow(item, isLast: index == shown.count - 1 && hidden == 0)
            }
            if hidden > 0 {
                Text("et \(hidden) de plus")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.leading, 30)
                    .padding(.top, 2)
            }
        }
    }

    /// Ligne sobre, miroir de la page Notes : case si tâche/liste
    /// datée, glyphe sinon, titre SF, échéance grise à droite.
    private func itemRow(_ item: WidgetItem, isLast: Bool) -> some View {
        let overdue = item.isOverdue(at: now)
        return HStack(alignment: .center, spacing: 8) {
            leadingControl(item, overdue: overdue)
                .frame(width: 22)
            Text(item.title)
                .font(.system(.footnote).weight(.medium))
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(rowAccessibilityLabel(item))
            if let date = item.date {
                Text(deadlineText(item, date: date))
                    .font(
                        .caption2.weight(
                            overdue || Calendar.current.isDateInToday(date)
                                ? .semibold : .regular
                        )
                    )
                    .foregroundStyle(
                        overdue || Calendar.current.isDateInToday(date)
                            ? palette.ink : palette.inkSecondary
                    )
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 30)
        .overlay(alignment: .bottom) {
            if !isLast {
                Rectangle()
                    .fill(palette.hairline)
                    .frame(height: 1)
                    .padding(.leading, 30)
            }
        }
    }

    @ViewBuilder
    private func leadingControl(_ item: WidgetItem, overdue: Bool) -> some View {
        if !item.isEvent, item.date != nil {
            // Case interactive : termine sans ouvrir l'app.
            // Point d'encre au centre si prioritaire.
            Button(intent: CompleteFromWidgetIntent(itemID: item.id)) {
                ZStack {
                    Circle()
                        .strokeBorder(
                            overdue ? palette.ink : palette.inkSecondary,
                            lineWidth: 1.6
                        )
                        .frame(width: 19, height: 19)
                    if item.isHighPriority {
                        Circle()
                            .fill(palette.accent)
                            .frame(width: 7, height: 7)
                            .widgetAccentable()
                    }
                }
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Terminer : \(item.title)")
        } else {
            Image(systemName: glyphSymbol(item))
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(palette.inkSecondary)
                .accessibilityHidden(true)
        }
    }

    private func glyphSymbol(_ item: WidgetItem) -> String {
        switch item.kindLabel {
        case "Événement": "calendar"
        case "Idée": "lightbulb"
        case "Liste": "list.bullet"
        case "Note": "text.alignleft"
        default: "circle.dashed"
        }
    }

    private func rowAccessibilityLabel(_ item: WidgetItem) -> String {
        var parts = [item.title, item.kindLabel]
        if let date = item.date {
            parts.append(dayText(date))
            if item.hasTime {
                parts.append(
                    date.formatted(date: .omitted, time: .shortened)
                )
            }
        }
        if item.isOverdue(at: now) { parts.append("en retard") }
        return parts.joined(separator: ", ")
    }

    // MARK: Écrire, Dicter, Photo

    private var captureBar: some View {
        HStack(spacing: 6) {
            writePill
            capturePill(
                label: "Dicter",
                symbol: "mic",
                link: .captureDictate
            )
            capturePill(
                label: "Photo",
                symbol: "camera",
                link: .capturePhoto
            )
        }
    }

    private var writePill: some View {
        Link(destination: CadenceShared.DeepLink.write.url) {
            HStack(spacing: 4) {
                Image(systemName: "square.and.pencil")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
                if !isAccessibilitySize {
                    Text("Écrire")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(palette.onAccent)
            .frame(maxWidth: .infinity)
            .frame(height: isAccessibilitySize ? 38 : 32)
            .background(palette.accent, in: .capsule)
            .widgetAccentable()
        }
        .accessibilityLabel("Écrire dans Cadence")
    }

    private func capturePill(
        label: String,
        symbol: String,
        link: CadenceShared.DeepLink
    ) -> some View {
        Link(destination: link.url) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
                if !isAccessibilitySize {
                    Text(label)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(palette.ink)
            .frame(maxWidth: .infinity)
            .frame(height: isAccessibilitySize ? 38 : 32)
            .background(palette.buttonFill, in: .capsule)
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
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.ink)
                .frame(width: 32, height: 32)
                .background(palette.buttonFill, in: .circle)
                .accessibilityHidden(true)
        }
        .accessibilityLabel(label)
    }

    // MARK: Dates

    /// Échéance à droite, même règle que l'app : heure seulement
    /// si elle a été dite.
    private func deadlineText(_ item: WidgetItem, date: Date) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) {
            return item.hasTime ? time : "aujourd'hui"
        }
        if isTomorrow(date) {
            return item.hasTime ? "demain \(time)" : "demain"
        }
        if calendar.isDateInYesterday(date) {
            return item.hasTime ? "hier \(time)" : "hier"
        }
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: date)
        ).day ?? 0
        if days > 1, days < 7 {
            let weekday = date.formatted(
                .dateTime.weekday(.abbreviated)
                    .locale(Locale(identifier: "fr_FR"))
            )
            return item.hasTime ? "\(weekday) \(time)" : weekday
        }
        let day = date.formatted(
            .dateTime.day().month(.abbreviated)
                .locale(Locale(identifier: "fr_FR"))
        )
        return item.hasTime ? "\(day) \(time)" : day
    }

    private func relativeText(_ item: WidgetItem) -> String {
        guard let date = item.date else { return item.kindLabel }
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if item.isOverdue(at: now) {
            return item.hasTime
                ? "En retard · \(dayText(date)) \(time)"
                : "En retard · \(dayText(date))"
        }
        if item.hasTime {
            let minutes = Int(date.timeIntervalSince(now) / 60)
            if minutes >= 0, minutes < 90 {
                return minutes <= 1
                    ? "Maintenant · \(time)"
                    : "Dans \(minutes) min · \(time)"
            }
        }
        if calendar.isDate(date, inSameDayAs: now) {
            return item.hasTime ? "Aujourd'hui · \(time)" : "Aujourd'hui"
        }
        if isTomorrow(date) {
            return item.hasTime ? "Demain · \(time)" : "Demain"
        }
        return item.hasTime ? "\(dayText(date)) · \(time)" : dayText(date)
    }

    private func isTomorrow(_ date: Date) -> Bool {
        let calendar = Calendar.current
        guard let tomorrow = calendar.date(
            byAdding: .day, value: 1, to: now
        ) else { return false }
        return calendar.isDate(date, inSameDayAs: tomorrow)
    }

    private func dayText(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "Aujourd'hui" }
        if isTomorrow(date) { return "Demain" }
        if let yesterday = calendar.date(
            byAdding: .day, value: -1, to: now
        ), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Hier"
        }
        return date.formatted(
            .dateTime.weekday(.abbreviated).day().month(.abbreviated)
                .locale(Locale(identifier: "fr_FR"))
        )
    }
}

// MARK: Terminer depuis le widget

/// Case interactive : dépose l'action dans le groupe partagé,
/// retire la ligne de l'instantané tout de suite, recharge les
/// timelines. L'app applique à sa prochaine ouverture et
/// republie la vérité. Si le groupe n'est pas accordé, rien ne
/// bouge — pas de fausse coche.
struct CompleteFromWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Terminer depuis le widget"
    static let description = IntentDescription(
        "Termine une tâche depuis la liste du widget Cadence.",
        categoryName: "Tâches"
    )
    static let isDiscoverable = false

    @Parameter(title: "Élément")
    var itemID: String

    static var parameterSummary: some ParameterSummary {
        Summary("Terminer une tâche depuis le widget")
    }

    init() {
        itemID = ""
    }

    init(itemID: UUID) {
        self.itemID = itemID.uuidString
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: itemID) else { return .result() }
        let action = PendingWidgetAction(kind: .complete, itemID: id)
        guard action.enqueue() else { return .result() }
        if var snapshot = WidgetSnapshot.read() {
            snapshot.removeItem(id: id)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: Contrôle Centre de l'iPhone et bouton Action

/// Intent du contrôle : ouvre Cadence directement sur la page
/// Écrire. Vit dans l'extension, comme l'exige le système. La
/// destination passe par les préférences du groupe partagé,
/// consommée par l'app au premier plan.
struct OpenCaptureControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Écrire dans Cadence"
    static let description = IntentDescription(
        "Ouvre Cadence directement sur la page Écrire.",
        categoryName: "Capture"
    )
    static let openAppWhenRun = true
    static let isDiscoverable = false

    static var parameterSummary: some ParameterSummary {
        Summary("Écrire dans Cadence")
    }

    func perform() async throws -> some IntentResult {
        CadenceShared.requestCaptureDestination()
        return .result()
    }
}

struct CadenceCaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: CadenceShared.controlKind) {
            ControlWidgetButton(action: OpenCaptureControlIntent()) {
                Label("Écrire", systemImage: "square.and.pencil")
            }
        }
        .displayName("Écrire dans Cadence")
        .description(
            "Ouvre la page Écrire : déchargez en vrac, Cadence trie sur l'appareil."
        )
    }
}

// MARK: Aperçus

#Preview(as: .systemSmall) {
    CadenceHomeWidget()
} timeline: {
    CadenceEntry(date: .now, snapshot: .sample)
}

#Preview(as: .systemMedium) {
    CadenceHomeWidget()
} timeline: {
    CadenceEntry(date: .now, snapshot: .sample)
}

#Preview(as: .systemLarge) {
    CadenceHomeWidget()
} timeline: {
    CadenceEntry(date: .now, snapshot: .sample)
}

#Preview(as: .accessoryRectangular) {
    CadenceHomeWidget()
} timeline: {
    CadenceEntry(date: .now, snapshot: .sample)
}
