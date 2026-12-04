import SwiftUI

/// Soft, Normal, or Loud for the next spoken message. Loud never goes past a hearing cap.
enum MessageVolumeLevel: String, CaseIterable, Identifiable, Sendable {
    case soft
    case normal
    case loud

    var id: String { rawValue }

    var title: String {
        switch self {
        case .soft: return "Soft"
        case .normal: return "Normal"
        case .loud: return "Loud"
        }
    }

    var symbol: String {
        switch self {
        case .soft: return "speaker.fill"
        case .normal: return "speaker.wave.1.fill"
        case .loud: return "speaker.wave.3.fill"
        }
    }

    /// Output 0...1. Soft is quieter than today; Normal is a clear middle; Loud is the cap.
    var output: Float {
        switch self {
        case .soft: return 0.30
        case .normal: return 0.70
        case .loud: return Self.hearingCap
        }
    }

    /// Hearing protection: never louder than the device player's maximum.
    nonisolated static let hearingCap: Float = 1.0

    nonisolated static func clamped(_ value: Float) -> Float {
        min(max(value, 0), hearingCap)
    }

    func iconSize(compact: Bool) -> CGFloat {
        switch self {
        case .soft: return compact ? 12 : 16
        case .normal: return compact ? 16 : 22
        case .loud: return compact ? 22 : 30
        }
    }
}

/// Three increasing speaker icons next to Speak. No numbers.
struct MessageVolumePicker: View {
    @Binding var level: MessageVolumeLevel
    var isCompact: Bool

    var body: some View {
        HStack(spacing: isCompact ? 8 : 14) {
            Text("Next message")
                .font(.system(size: isCompact ? 13 : 16, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            ForEach(MessageVolumeLevel.allCases) { item in
                Button {
                    level = item
                } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: item.iconSize(compact: isCompact), weight: .bold))
                        .foregroundStyle(level == item ? Theme.cream : Theme.ink)
                        .frame(width: isCompact ? 44 : 56, height: isCompact ? 36 : 44)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(level == item ? Theme.coral : Theme.cardFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Theme.ink.opacity(level == item ? 0 : 0.35), lineWidth: 1.5)
                        )
                }
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(level == item ? .isSelected : [])
                .accessibilityIdentifier("messageVolume-\(item.rawValue)")
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("messageVolumePicker")
        .accessibilityLabel("Volume for the next message")
    }
}
