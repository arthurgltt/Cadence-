import SwiftUI

/// Composants partagés v25 — le strict nécessaire, partagé par
/// Notes et le détail : la case, le glyphe de type, le surlignage
/// du passage source, le libellé d'échéance relative. Tout le
/// reste vit dans sa page.

// MARK: - Case

/// Coche dessinée au trait, tracée par `trim` à la complétion.
struct CheckMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(
            x: rect.minX + rect.width * 0.06,
            y: rect.minY + rect.height * 0.55
        ))
        path.addLine(to: CGPoint(
            x: rect.minX + rect.width * 0.38,
            y: rect.minY + rect.height * 0.88
        ))
        path.addLine(to: CGPoint(
            x: rect.minX + rect.width * 0.96,
            y: rect.minY + rect.height * 0.12
        ))
        return path
    }
}

/// La case : anneau gris au repos ; cochée, le disque d'encre
/// naît au centre et la coche inversée se dessine au trait.
/// Réservée aux tâches et listes datées (et aux terminées, où elle
/// dit l'état) — un événement n'a pas de case.
struct CadenceCheck: View {
    var isChecked: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(DS.inkSecondary, lineWidth: 1.5)
                .frame(width: 22, height: 22)
            if isChecked {
                Circle()
                    .fill(DS.ink)
                    .frame(width: 22, height: 22)
                    .transition(
                        .scale(scale: reduceMotion ? 1 : 0.4)
                            .combined(with: .opacity)
                    )
            }
            CheckMarkShape()
                .trim(from: 0, to: isChecked ? 1 : 0)
                .stroke(
                    DS.paper,
                    style: StrokeStyle(
                        lineWidth: 2.2, lineCap: .round, lineJoin: .round
                    )
                )
                .frame(width: 12, height: 9)
                .animation(
                    reduceMotion ? DS.Motion.fade : DS.Motion.check,
                    value: isChecked
                )
        }
        .animation(
            reduceMotion ? DS.Motion.fade : DS.Motion.responsive,
            value: isChecked
        )
        .accessibilityHidden(true)
    }
}

// MARK: - Glyphe de type

/// Type dit sans étiquette : un glyphe discret dans la colonne de
/// tête, à la place de la case quand il n'y en a pas.
/// Idée = ampoule, liste sans date = puces, événement = calendrier,
/// tâche sans date = anneau en pointillés (une case en attente
/// d'échéance, pas cochable), note = simple trait d'encre.
struct KindGlyph: View {
    var kind: ItemKind

    var body: some View {
        Group {
            switch kind {
            case .idea:
                Image(systemName: "lightbulb")
                    .font(.system(size: 14, weight: .regular))
            case .list:
                Image(systemName: "list.bullet")
                    .font(.system(size: 13, weight: .regular))
            case .event:
                Image(systemName: "calendar")
                    .font(.system(size: 13, weight: .regular))
            case .task:
                Circle()
                    .strokeBorder(
                        DS.inkSecondary,
                        style: StrokeStyle(lineWidth: 1.2, dash: [3, 3])
                    )
                    .frame(width: 20, height: 20)
            case .note:
                Rectangle()
                    .fill(DS.inkSecondary)
                    .frame(width: 12, height: 1.5)
            }
        }
        .foregroundStyle(DS.inkSecondary)
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

// MARK: - Surlignage du passage source

/// Texte avec passages surlignés en lueur : le tri sur la page
/// d'écriture et la source dans le détail partagent exactement ce
/// rendu. Recherche exacte d'abord, puis insensible à la casse et
/// aux accents — l'extrait du modèle peut différer d'un accent.
/// Un passage introuvable est simplement ignoré, jamais inventé.
enum HighlightedText {
    /// Plages des passages dans le texte, triées, sans chevauchement.
    static func ranges(of excerpts: [String], in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for excerpt in excerpts {
            let needle = excerpt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard needle.count >= 2 else { continue }
            let range = text.range(of: needle)
                ?? text.range(
                    of: needle,
                    options: [.caseInsensitive, .diacriticInsensitive]
                )
            guard let range,
                  !found.contains(where: { $0.overlaps(range) })
            else { continue }
            found.append(range)
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }
    }

    /// Texte attribué : passages sur fond gris 14 %, soulignés
    /// d'un filet d'encre — la fine coupure avant le détachement.
    static func attributed(
        _ text: String,
        highlighting excerpts: [String],
        underlined: Bool = true
    ) -> AttributedString {
        var result = AttributedString(text)
        for range in ranges(of: excerpts, in: text) {
            guard let lower = AttributedString.Index(
                      range.lowerBound, within: result
                  ),
                  let upper = AttributedString.Index(
                      range.upperBound, within: result
                  )
            else { continue }
            result[lower..<upper].backgroundColor = DS.highlight
            if underlined {
                result[lower..<upper].underlineStyle = Text.LineStyle(
                    pattern: .solid, color: DS.ink
                )
            }
        }
        return result
    }
}

// MARK: - Échéance relative

/// Libellé d'échéance à droite de la ligne : « 14:30 » aujourd'hui
/// avec heure, « aujourd'hui », « demain », « jeu. », « 18 déc. »,
/// l'heure ajoutée seulement si elle a été dite (`hasTime`) —
/// Cadence n'invente pas d'heure.
enum DeadlineLabel {
    static func text(date: Date, hasTime: Bool, now: Date = Date()) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) {
            return hasTime ? time : "aujourd'hui"
        }
        if calendar.isDateInTomorrow(date) {
            return hasTime ? "demain \(time)" : "demain"
        }
        if calendar.isDateInYesterday(date) {
            return hasTime ? "hier \(time)" : "hier"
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
            return hasTime ? "\(weekday) \(time)" : weekday
        }
        let day = date.formatted(
            .dateTime.day().month(.abbreviated)
                .locale(Locale(identifier: "fr_FR"))
        )
        return hasTime ? "\(day) \(time)" : day
    }

    /// En retard : jour passé, ou heure passée aujourd'hui.
    static func isOverdue(date: Date, hasTime: Bool, now: Date = Date()) -> Bool {
        if hasTime { return date < now }
        return date < Calendar.current.startOfDay(for: now)
    }

    /// Libellé VoiceOver complet, sans abréviation.
    static func accessibilityText(date: Date, hasTime: Bool) -> String {
        let day = date.formatted(
            .dateTime.weekday(.wide).day().month(.wide)
                .locale(Locale(identifier: "fr_FR"))
        )
        guard hasTime else { return day }
        return "\(day) à \(date.formatted(date: .omitted, time: .shortened))"
    }
}
