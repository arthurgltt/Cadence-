import SwiftUI

/// Premier lancement : promesse, principe, moteur Apple intégré
/// quand il est disponible. Le modèle local téléchargeable n'est
/// qu'un secours optionnel, jamais un passage obligé (v12.3).
struct OnboardingView: View {
    @Environment(AppStore.self) private var store
    @Environment(ModelManager.self) private var modelManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var page = 0
    @State private var appleStatus = AppleModelService.status

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                welcomePage.tag(0)
                principlePage.tag(1)
                modelPage.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .cadenceAnimation(DS.Motion.standard, value: page, reduceMotion: reduceMotion)

            pageIndicator
                .padding(.bottom, 20)

            footer
                .padding(.horizontal, DS.pageMargin)
                .padding(.bottom, 24)
        }
        .background(DS.background)
        .onAppear {
            appleStatus = AppleModelService.status
            if appleStatus.isAvailable { AppleModelService.prewarm() }
            if store.data.hasCompletedOnboarding { page = 2 }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            appleStatus = AppleModelService.status
            if appleStatus.isAvailable { AppleModelService.prewarm() }
        }
    }

    // MARK: - Pages

    private var welcomePage: some View {
        onboardingPage(
            eyebrow: "CADENCE",
            title: "Déchargez.\nCadence range.",
            message: "Voix, texte, photo, en vrac, en deux secondes. Cadence organise, date et prépare — sans validation, sans attente."
        )
    }

    private var principlePage: some View {
        onboardingPage(
            eyebrow: "CONFIDENTIALITÉ",
            title: "100 % local.\nRien ne quitte l'iPhone.",
            message: "L'intelligence tourne entièrement sur votre appareil. Aucun compte, aucun serveur, aucun abonnement. Vos données restent les vôtres."
        )
    }

    private var modelPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer()
            SwarmOrbView(
                mode: isDownloading ? .processing : .idle,
                size: 64
            )
            .padding(.leading, -22)
            Text(appleStatus.isAvailable ? "Prêt, sans téléchargement." : "Un dernier pas, facultatif.")
                .font(DS.display(32))
                .foregroundStyle(DS.ink)
            Text(appleStatus.isAvailable
                ? "\(appleStatus.title). Cadence peut trier immédiatement, même hors de chez vous. Le modèle local téléchargeable reste disponible plus tard dans les Réglages, comme secours optionnel."
                : "\(appleStatus.title). \(appleStatus.explanation)")
                .font(.body)
                .foregroundStyle(DS.inkSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if !appleStatus.isAvailable {
                downloadBlock
            }

            Spacer()
        }
        .padding(.horizontal, DS.pageMargin)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func onboardingPage(eyebrow: String, title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer()
            SwarmOrbView(mode: .idle, size: 64)
                .padding(.leading, -22)
            Text(eyebrow)
                .font(DS.eyebrow)
                .tracking(1.6)
                .foregroundStyle(DS.inkTertiary)
            Text(title)
                .font(DS.display(34))
                .foregroundStyle(DS.ink)
                .lineSpacing(2)
            Text(message)
                .font(.body)
                .foregroundStyle(DS.inkSecondary)
                .lineSpacing(3)
                .frame(maxWidth: 330, alignment: .leading)
            Spacer()
        }
        .padding(.horizontal, DS.pageMargin)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Téléchargement

    private var isDownloading: Bool {
        if case .downloading = modelManager.state { return true }
        return false
    }

    @ViewBuilder
    private var downloadBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            Hairline()
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    // (v8.1) priorité de mise en page : le sous-titre
                    // « 1,1 Go · Wi-Fi recommandé » ne se coupe plus
                    // en « Wi- / Fi » sous la pression du bouton.
                    Text("Secours local optionnel")
                        .font(.headline)
                        .foregroundStyle(DS.ink)
                    Text(downloadSubtitle)
                        .font(.footnote)
                        .foregroundStyle(DS.inkTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .contentTransition(.numericText())
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                downloadAccessory
            }

            if case .downloading(let progress, _) = modelManager.state {
                // Barre hairline : la progression comme une ligne de cadence.
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(DS.hairline)
                        Rectangle()
                            .fill(DS.ink)
                            .frame(width: geometry.size.width * progress)
                    }
                }
                .frame(height: 2)
                .cadenceAnimation(DS.Motion.standard, value: progress, reduceMotion: reduceMotion)
                .accessibilityLabel("Téléchargement en cours")
                .accessibilityValue("\(Int(progress * 100)) %")
            }

            if case .failed(let message) = modelManager.state {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(DS.inkSecondary)
            }
            Hairline()
        }
    }

    private var downloadSubtitle: String {
        switch modelManager.state {
        case .missing, .updateAvailable:
            "\(ModelSpec.expectedSizeText) · Wi‑Fi recommandé"
        case .downloading(_, let bytes):
            "\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) sur \(ModelSpec.expectedSizeText)"
        case .paused(_, let bytes):
            bytes > 0
                ? "En pause · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) téléchargés"
                : "En pause · reprise possible"
        case .ready(let size):
            "Prêt · \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) sur l'appareil"
        case .failed:
            "\(ModelSpec.expectedSizeText) · Wi‑Fi recommandé"
        }
    }

    @ViewBuilder
    private var downloadAccessory: some View {
        switch modelManager.state {
        case .missing, .failed, .updateAvailable:
            primaryButton("Télécharger") { modelManager.startDownload() }
        case .downloading:
            secondaryButton("Pause") { modelManager.pauseDownload() }
        case .paused:
            primaryButton("Reprendre") { modelManager.startDownload() }
        case .ready:
            Image(systemName: "checkmark")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(DS.ink)
                .frame(width: 44, height: 44)
                .background(DS.surfaceSecondary, in: .circle)
                .accessibilityLabel("Prêt")
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DS.primaryLabel)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(DS.primaryFill, in: .capsule)
        }
        .buttonStyle(CadencePressStyle())
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DS.ink)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(DS.surfaceSecondary, in: .capsule)
        }
        .buttonStyle(CadencePressStyle())
    }

    // MARK: - Pied de page

    private var pageIndicator: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(index == page ? DS.ink : DS.hairline)
                    .frame(width: index == page ? 24 : 8, height: 4)
            }
        }
        .cadenceAnimation(DS.Motion.responsive, value: page, reduceMotion: reduceMotion)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var footer: some View {
        if page < 2 {
            Button {
                page += 1
            } label: {
                Text("Continuer")
                    .font(.headline)
                    .foregroundStyle(DS.primaryLabel)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(DS.primaryFill, in: .capsule)
            }
            .buttonStyle(CadencePressStyle())
        } else {
            // v12.3 : aucun téléchargement imposé. Si le moteur
            // Apple intégré est prêt, on commence directement ;
            // sinon l'analyse locale trie déjà et le secours local
            // pourra être pris plus tard dans les Réglages.
            VStack(spacing: 10) {
                Button {
                    store.completeOnboarding()
                } label: {
                    Text(appleStatus.isAvailable || modelManager.isReady
                         ? "Commencer"
                         : "Continuer sans télécharger")
                        .font(.headline)
                        .foregroundStyle(DS.primaryLabel)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(DS.primaryFill, in: .capsule)
                }
                .buttonStyle(CadencePressStyle())
                if !appleStatus.isAvailable, !modelManager.isReady {
                    Text("Le secours local pourra être téléchargé plus tard, depuis les Réglages.")
                        .font(.footnote)
                        .foregroundStyle(DS.inkTertiary)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }
}
