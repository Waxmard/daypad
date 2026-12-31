import SwiftUI

#if os(macOS)
private typealias Native = NSColor
#else
private typealias Native = UIColor
#endif

enum Theme {
    static let hueNames = ["Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple"]
    #if os(macOS)
    static let touch = false
    static var size: CGFloat {
        let saved = UserDefaults.standard.double(forKey: "textSize")
        return saved == 0 ? 18 : min(max(saved, 12), 30)
    }
    static var scale: CGFloat { size / 14 }
    static var titleGap: CGFloat { 12 * scale }
    static let bg = dynamic(0xFDF6E3, 0x2D353B)
    static let surface = dynamic(0xF4F0D9, 0x343F44)
    static let row = Color.clear
    static let fg = dynamic(0x586670, 0xD3C6AA)
    static let muted = dynamic(0x5F6A62, 0xA0ABA3)
    static let hues = [
        dynamic(0xD51D19, 0xE99092), dynamic(0xAE520C, 0xE69875), dynamic(0x8C6500, 0xDBBC7F),
        dynamic(0x647300, 0xA7C080), dynamic(0x257A5A, 0x83C092), dynamic(0x2D7399, 0x7FBBB3),
        dynamic(0xBC3290, 0xD699B6),
    ]
    static let red = hues[0]
    static let accent = hues[4]
    static let wash = 0.08
    static let rim = 0.7
    #else
    static let touch = true
    static let scale: CGFloat = 1
    static let titleGap: CGFloat = 24
    static let bg = Color(uiColor: .systemBackground)
    static let surface = Color(uiColor: .secondarySystemBackground)
    static let row = surface
    static let fg = dynamic(0x100F0F, 0xCECDC3)
    static let muted = dynamic(0x6F6E69, 0x9A9892)
    static let hues = [
        dynamic(0xAF3029, 0xD14D41), dynamic(0xBC5215, 0xDA702C), dynamic(0xAD8301, 0xD0A215),
        dynamic(0x66800B, 0x879A39), dynamic(0x24837B, 0x3AA99F), dynamic(0x205EA6, 0x4385BE),
        dynamic(0x5E409D, 0x8B7EC8),
    ]
    static let red = dynamic(0xAF3029, 0xE5746A)
    static let accent = dynamic(0x217A72, 0x3AA99F)
    static let wash = 0.35
    static let rim = 0.0
    #endif

    #if os(macOS)
    private static let sizes: [Font.TextStyle: CGFloat] = [
        .largeTitle: 22, .title: 20, .title3: 16, .headline: 14, .body: 14, .subheadline: 13, .footnote: 12, .caption: 12, .caption2: 11,
    ]

    static func face(_ size: CGFloat, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "BlexMonoNFM-Bold" : "BlexMonoNFM-Medium", size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: bold ? .bold : .medium)
    }

    static func native(_ style: Font.TextStyle, _ weight: Font.Weight? = nil) -> NSFont {
        face((sizes[style] ?? 14) * scale, bold: weight != nil || style == .headline)
    }

    static func type(_ style: Font.TextStyle, _ weight: Font.Weight? = nil) -> Font { Font(native(style, weight)) }
    #else
    static func type(_ style: Font.TextStyle, _ weight: Font.Weight? = nil) -> Font { .system(style, weight: weight) }
    #endif

    @MainActor static func motion(_ animation: Animation) -> Animation? {
        #if os(macOS)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : animation
        #else
        UIAccessibility.isReduceMotionEnabled ? nil : animation
        #endif
    }

    private static func dynamic(_ l: UInt32, _ d: UInt32) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(hex: d) : NSColor(hex: l) })
        #else
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: d) : UIColor(hex: l) })
        #endif
    }
}

private extension Native {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Prefs {
    func color(_ section: String) -> Color { Theme.hues[hue(section)] }
}

extension EnvironmentValues {
    @Entry var prefs = Prefs()
}

extension View {
    func themed(_ prefs: Prefs) -> some View {
        environment(\.prefs, prefs).font(Theme.type(.body)).tint(Theme.accent).foregroundStyle(Theme.fg)
    }
    func washed(_ color: Color, on: Bool = true, in shape: some InsettableShape) -> some View {
        background(color.opacity(on ? Theme.wash : 0), in: shape)
            .overlay { shape.strokeBorder(color.opacity(on ? Theme.rim : 0)).allowsHitTesting(false) }
    }
    func paper() -> some View {
        scrollContentBackground(.hidden).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.bg)
    }
}

#if os(macOS)
extension View {
    func inlineTitle() -> some View { self }
    func sized() -> some View { font(Theme.type(.body)) }
    func listHeader() -> some View { font(Theme.type(.headline)) }
    func staysOpen() -> some View { self }
    func swell(_ x: CGFloat, _ y: CGFloat) -> some View { self }
    func spacedRows() -> some View { self }
    func sheetSized() -> some View { formStyle(.grouped).frame(minWidth: 440 * Theme.scale, minHeight: min(420 * Theme.scale, 640)) }
    func column(_ width: CGFloat = 680) -> some View { frame(maxWidth: width * Theme.scale).frame(maxWidth: .infinity) }
    func fitted() -> some View { self }
}
#else
extension View {
    func inlineTitle() -> some View { navigationBarTitleDisplayMode(.inline) }
    func reordering() -> some View { environment(\.editMode, .constant(.active)) }
    func sized() -> some View { self }
    func listHeader() -> some View { self }
    func staysOpen() -> some View { menuActionDismissBehavior(.disabled) }
    func swell(_ x: CGFloat, _ y: CGFloat) -> some View { padding(.horizontal, x).padding(.vertical, y) }
    func spacedRows() -> some View { listRowSpacing(8) }
    func sheetSized() -> some View { self }
    func column(_ width: CGFloat = 680) -> some View { self }
    func fitted() -> some View {
        GeometryReader { space in
            ScrollView { frame(maxWidth: .infinity, minHeight: space.size.height) }.scrollBounceBehavior(.basedOnSize)
        }
    }
}
#endif
