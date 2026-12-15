import SwiftUI

/// Affiche un long texte officiel sous forme de points courts, chacun avec une icône
/// (supprimé, remplacement, horaires, info). Voir `ReadableText` pour le tri des phrases.
struct ReadableDetailsView: View {
    let text: String
    /// La cause est déjà affichée au-dessus (ex. « Travaux ») : on ne la répète pas.
    var knownCause = false
    var font: Font = .subheadline
    var textColor: Color = .white.opacity(0.85)

    private var points: [ReadableText.Point] { ReadableText.points(from: text, knownCause: knownCause) }

    var body: some View {
        let points = points
        if points.isEmpty {
            // Rien de reconnu : on garde le texte d'origine plutôt que de ne rien montrer.
            Text(text).font(font).foregroundStyle(textColor)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(points) { point in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: symbol(point.kind))
                            .font(font.weight(.semibold))
                            .foregroundStyle(color(point.kind))
                            .frame(width: 20)
                            .accessibilityHidden(true)
                        Text(point.text)
                            .font(point.kind == .impact ? font.weight(.semibold) : font)
                            .foregroundStyle(point.kind == .impact ? Color.white : textColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func symbol(_ kind: ReadableText.Point.Kind) -> String {
        switch kind {
        case .impact: return "xmark.octagon.fill"
        case .replacement: return "bus.fill"
        case .schedule: return "calendar"
        case .cause: return "info.circle.fill"
        case .info: return "info.circle"
        }
    }

    private func color(_ kind: ReadableText.Point.Kind) -> Color {
        switch kind {
        case .impact: return Theme.redText
        case .replacement: return Theme.yellow
        default: return .secondary
        }
    }
}
