import AppKit
import SwiftUI

/// The store page's colours: old machine-tool green, steel and brass.
enum Look {
    static let field = pair(0x9CC3AF, 0x2B5648)
    static let fieldInk = pair(0x12362C, 0xE6F1EA)
    static let page = pair(0xF3F7F4, 0x14291F)
    static let ink = pair(0x17372E, 0xE2ECE6)
    static let soft = pair(0x4A6A5F, 0x9DB8AB)
    static let line = pair(0xCDDBD3, 0x2A4639)
    static let ghost = pair(0xA9BFB4, 0x3F6050)
    static let hover = pair(0xE4EDE7, 0x1C362A)
    static let red = pair(0xB23A2B, 0xF08A7C)
    static let brass = Color(hex: 0xEDB93A)
    static let brassSide = Color(hex: 0xB58114)
    static let brassInk = Color(hex: 0x2B1F02)

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(Color(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light))
        })
    }

    /// What a gear is made of: the face and the side seen below it.
    struct Material {
        var face: Color
        var side: Color
    }

    private static let steel = Material(face: pair(0xDCE6E0, 0xC3D1C9), side: pair(0xA5B9AE, 0x7F958A))
    private static let brassGear = Material(face: brass, side: brassSide)
    private static let bottle = Material(face: pair(0x1F4F43, 0x2F6A59), side: pair(0x113229, 0x1A4237))
    private static let redGear = Material(face: Color(hex: 0xD9503F), side: Color(hex: 0x9B2F22))

    /// Neighbours always differ.
    static func material(_ index: Int) -> Material { [steel, brassGear, bottle, steel, redGear][index % 5] }

    /// Archivo, as on the store page. Chinese falls through to PingFang.
    static func title(_ size: CGFloat, weight: CGFloat = 650, width: CGFloat = 108) -> Font {
        let axes: [NSNumber: NSNumber] = [
            NSNumber(value: 0x7767_6874): NSNumber(value: weight), // wght
            NSNumber(value: 0x7764_7468): NSNumber(value: width), // wdth
        ]
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: "Archivo", NSFontDescriptor.AttributeName(kCTFontVariationAttribute as String): axes,
        ])
        guard let font = NSFont(descriptor: descriptor, size: size), font.familyName == "Archivo" else {
            return .system(size: size, weight: .semibold)
        }
        return Font(font)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// A key on the machine: brass and raised for the thing to do, flat for the rest.
struct KeyStyle: ButtonStyle {
    var isMain = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let depth: CGFloat = isMain ? 2 : 0
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 13, weight: isMain ? .semibold : .medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(minWidth: 76, minHeight: 28)
            .foregroundStyle(isMain ? Look.brassInk : Look.ink)
            .background(isMain ? Look.brass : Look.hover, in: .rect(cornerRadius: 7))
            .overlay { if !isMain { RoundedRectangle(cornerRadius: 7).strokeBorder(Look.line) } }
            .offset(y: pressed ? depth : 0)
            .background(alignment: .bottom) {
                if isMain { RoundedRectangle(cornerRadius: 7).fill(Look.brassSide).offset(y: depth) }
            }
            .brightness(pressed && !isMain ? -0.05 : 0)
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(.rect)
    }
}
