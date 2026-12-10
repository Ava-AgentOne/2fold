import SwiftUI

/// The name "2fold" drawn as a logo: the letters printed on a paper strip folded like a
/// leaflet ("C · Folded strip", picked 2026-12-09 over a crease and a corner badge). It is
/// drawn by code, not a picture, so it is sharp at any size, and its colours follow light and
/// dark mode, in the app icon's coral and deep blue.
struct Wordmark: View {
    /// Letter size in points.
    var size: CGFloat = 36
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }
    private var coral: Color { dark ? Color(red: 1.0, green: 0.47, blue: 0.35) : Color(red: 1.0, green: 0.40, blue: 0.27) }
    private var coralShade: Color { dark ? Color(red: 0.86, green: 0.36, blue: 0.27) : Color(red: 0.80, green: 0.29, blue: 0.19) }
    private var ink: Color { dark ? Color(red: 0.95, green: 0.96, blue: 0.99) : Color(red: 0.11, green: 0.15, blue: 0.36) }
    private var inkShade: Color { dark ? Color(red: 0.70, green: 0.74, blue: 0.84) : Color(red: 0.25, green: 0.31, blue: 0.56) }
    private var font: Font { .system(size: size, weight: .black, design: .rounded) }

    /// One panel of the folded strip: its letters, their colour, and which way it leans.
    private struct Panel { let text: String; let coral: Bool; let up: Bool }

    var body: some View {
        let panels = [Panel(text: "2", coral: true, up: true),
                      Panel(text: "fo", coral: false, up: false),
                      Panel(text: "ld", coral: false, up: true)]
        let tilt: CGFloat = 0.10           // how steeply each panel leans
        let padding = size * 0.07
        let height = size * 1.12
        let nsFont = Wordmark.roundedBlack(size)
        let widths = panels.map { ($0.text as NSString).size(withAttributes: [.font: nsFont]).width + padding * 2 }
        // Where each fold sits, so the drawing is sized to the whole zigzag.
        var ys: [CGFloat] = [0]
        for (i, p) in panels.enumerated() { ys.append(ys[i] + (p.up ? -tilt : tilt) * widths[i]) }
        let top = (ys.min() ?? 0) - height / 2, bottom = (ys.max() ?? 0) + height / 2
        let shadowRoom = size * 0.12
        let lit = dark ? Color(red: 0.24, green: 0.27, blue: 0.40) : Color.white
        let shaded = dark ? Color(red: 0.17, green: 0.19, blue: 0.30) : Color(red: 0.91, green: 0.89, blue: 0.85)
        let edge = dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)

        return Canvas { ctx, _ in
            var x: CGFloat = 0
            for (i, p) in panels.enumerated() {
                let s = p.up ? -tilt : tilt
                var c = ctx
                c.translateBy(x: x, y: ys[i] - top)
                c.concatenate(CGAffineTransform(a: 1, b: s, c: 0, d: 1, tx: 0, ty: 0))
                let rect = CGRect(x: 0, y: -height / 2, width: widths[i], height: height)
                var shadow = c
                shadow.addFilter(.shadow(color: .black.opacity(dark ? 0.45 : 0.16), radius: size * 0.08, x: 0, y: size * 0.05))
                shadow.fill(Path(rect), with: .color(p.up ? lit : shaded))
                c.fill(Path(rect), with: .color(p.up ? lit : shaded))
                c.stroke(Path(rect), with: .color(edge), lineWidth: 0.5)
                let colour = p.coral ? (p.up ? coral : coralShade) : (p.up ? ink : inkShade)
                c.draw(Text(p.text).font(font).foregroundColor(colour),
                       at: CGPoint(x: widths[i] / 2, y: size * 0.03), anchor: .center)
                x += widths[i]
            }
        }
        .frame(width: widths.reduce(0, +), height: bottom - top + shadowRoom)
        .accessibilityElement()
        .accessibilityLabel("2fold")
    }

    static func roundedBlack(_ size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .black)
        return NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: size) ?? base
    }
}

/// Help ▸ About 2fold: the icon, the name logo, the version.
struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Wordmark(size: 30)
            Text(version)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Text("Reads and edits Markdown, entirely on your Mac.\nNo ads, no account; online only for updates.")
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)   // the window grows to fit every line
                .padding(.top, 2)
            Button("Open-Source Licences") { (NSApp.delegate as? AppDelegate)?.showLicenses(nil) }
                .buttonStyle(.link)
                .font(.system(size: 12))
        }
        .padding(.horizontal, 28)
        .padding(.top, 30)
        .padding(.bottom, 24)
        .frame(width: 360)
    }
}

/// `2fold --render-wordmarks <folder>`: pictures of the name logo, drawn by the same code
/// the app uses: light and dark versions (for the README) and the welcome window's look.
enum WordmarkRenderer {
    @MainActor
    static func run(into folder: String) {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for scheme in [ColorScheme.light, .dark] {
            save(Wordmark(size: 120).padding(24).environment(\.colorScheme, scheme),
                 to: folder + "/wordmark-\(scheme == .dark ? "dark" : "light").png")
        }
        save(HStack(spacing: 24) { card(.light); card(.dark) }.padding(24).background(Color(white: 0.97)),
             to: folder + "/welcome-check.png")
        print("wrote pictures to \(folder)")
    }

    /// The left half of the welcome window, at its real size.
    @MainActor
    private static func card(_ scheme: ColorScheme) -> some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 104, height: 104)
            Wordmark(size: 36)
            Text("Read and write Markdown")
                .font(.system(size: 13))
                .foregroundColor(scheme == .dark ? Color.white.opacity(0.55) : Color.black.opacity(0.5))
        }
        .frame(width: 330, height: 250)
        .background(scheme == .dark ? Color(red: 0.16, green: 0.16, blue: 0.17) : Color(red: 0.93, green: 0.93, blue: 0.93))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, scheme)
    }

    @MainActor
    private static func save<V: View>(_ view: V, to path: String) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("could not draw \(path)")
            return
        }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
