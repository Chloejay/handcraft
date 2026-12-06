import SwiftUI

enum Palette {
    static let parchment = Color(red: 0.957, green: 0.937, blue: 0.894)
    static let vellum = Color(red: 0.984, green: 0.972, blue: 0.944)
    static let forest = Color(red: 0.169, green: 0.278, blue: 0.224)
    static let sepia = Color(red: 0.396, green: 0.345, blue: 0.286)
    static let hairline = Color(red: 0.396, green: 0.345, blue: 0.286).opacity(0.22)
    static let cognac = Color(red: 0.604, green: 0.365, blue: 0.180)
}

/// A cord colour with a deeper shade for its edge and twist, so strands read as material, not lines.
struct CordColor: Identifiable, Equatable {
    let name: String
    let base: Color
    let shade: Color
    var id: String { name }
    var title: LocalizedStringKey { LocalizedStringKey(name) }

    static let all = [
        CordColor(name: "Burgundy", base: Color(red: 0.494, green: 0.165, blue: 0.231), shade: Color(red: 0.298, green: 0.082, blue: 0.129)),
        CordColor(name: "Forest", base: Color(red: 0.231, green: 0.376, blue: 0.290), shade: Color(red: 0.122, green: 0.212, blue: 0.161)),
        CordColor(name: "Cognac", base: Color(red: 0.690, green: 0.431, blue: 0.220), shade: Color(red: 0.451, green: 0.255, blue: 0.106)),
        CordColor(name: "Muted blue", base: Color(red: 0.420, green: 0.537, blue: 0.639), shade: Color(red: 0.239, green: 0.333, blue: 0.424)),
    ]
}

extension Font {
    static let overline = Font.caption.weight(.semibold)
    static func serif(_ style: Font.TextStyle) -> Font { .system(style, design: .serif) }
}

struct Overline: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View {
        Text(text).textCase(.uppercase).font(.overline).tracking(1.6).foregroundStyle(Palette.sepia)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.vellum, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
    }
}
