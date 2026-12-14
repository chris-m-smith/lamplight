import SwiftUI

/// The artwork is the color in this app. The interface around it stays in five quiet tones.
enum Palette {
    static let ink = Color(red: 0x10 / 255, green: 0x13 / 255, blue: 0x1A / 255)
    static let slate = Color(red: 0x1B / 255, green: 0x20 / 255, blue: 0x29 / 255)
    static let mist = Color(red: 0xAE / 255, green: 0xB6 / 255, blue: 0xC2 / 255)
    static let paper = Color(red: 0xF2 / 255, green: 0xEE / 255, blue: 0xE6 / 255)
    static let lamp = Color(red: 0xF2 / 255, green: 0xB4 / 255, blue: 0x5C / 255)
}

/// Barlow for reading, and its condensed cut for titles, the way a film poster sets a name.
enum Lettering {
    static func text(_ size: CGFloat) -> Font {
        .custom("Barlow-Regular", size: size)
    }

    static func strong(_ size: CGFloat) -> Font {
        .custom("Barlow-Medium", size: size)
    }

    static func title(_ size: CGFloat) -> Font {
        .custom("BarlowCondensed-SemiBold", size: size)
    }
}

enum Layout {
    static let edge: CGFloat = 32
    static let posterWidth: CGFloat = 150
    static let wideWidth: CGFloat = 264
    static let corner: CGFloat = 10
    static let textColumn: CGFloat = 620
}

/// A rounded button. The one that matters most on a screen is filled with lamp yellow.
struct PillButtonStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Lettering.strong(17))
            .lineLimit(1)
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .foregroundStyle(primary ? Palette.ink : Palette.paper)
            .background(primary ? Palette.lamp : Palette.slate, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A chip that is either on or off.
struct ToggleChip: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ChipLabel(text: label, selected: selected)
        }
        .buttonStyle(.plain)
    }
}

struct ChipLabel: View {
    let text: String
    let selected: Bool

    var body: some View {
        Text(text)
            .font(Lettering.strong(15))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(selected ? Palette.ink : Palette.paper)
            .background(selected ? Palette.lamp : Palette.slate, in: Capsule())
    }
}

/// A chip that opens a list to choose from. The current value is nil while the default is in
/// effect, and picking the default entry reports nil.
struct PickerChip<Value>: View {
    let label: String
    let current: String?
    let defaultLabel: String
    let options: [(String, Value)]
    let onPick: (Value?) -> Void

    var body: some View {
        Menu {
            Button(defaultLabel) { onPick(nil) }
            ForEach(Array(options.enumerated()), id: \.offset) { entry in
                Button(entry.element.0) { onPick(entry.element.1) }
            }
        } label: {
            ChipLabel(text: "\(label): \(current ?? defaultLabel)", selected: current != nil)
        }
    }
}
