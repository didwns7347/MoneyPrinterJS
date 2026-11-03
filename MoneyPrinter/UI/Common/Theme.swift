/* Hallmark · checked: 2026-11-04 · genre: modern-minimal
 * shape: app screen · theme: Cobalt (by request) · redesign: restyle
 * posture: restrained · built: the project · v2.0.0
 * waive: keycaps — native SwiftUI controls; app screen keeps platform patterns
 */
import SwiftUI

enum Theme {
    // Cobalt oklch → sRGB. paper 98.6/0.005/250, accent 52/0.19/258.
    static let background = srgb(0.9723, 0.9832, 0.9951)
    static let card = srgb(0.9359, 0.9525, 0.9718)
    static let surfaceMuted = srgb(0.8891, 0.9117, 0.9380)
    static let border = srgb(0.8541, 0.8724, 0.8937)
    static let foreground = srgb(0.0674, 0.0953, 0.1461)
    static let muted = srgb(0.3646, 0.3912, 0.4304)
    static let accent = srgb(0.0160, 0.3858, 0.8275)
    static let accentWash = srgb(0.8886, 0.9403, 1.0000)
    static let accentInk = srgb(0.9723, 0.9832, 0.9951)
    static let graphite = srgb(0.0715, 0.0956, 0.1390)
    static let graphiteInk = srgb(0.8901, 0.9117, 0.9350)
    static let positive = srgb(0.6755, 0.0976, 0.1345)
    static let negative = srgb(0.0000, 0.3137, 0.5761)
    static let danger = srgb(0.6896, 0.0396, 0.1149)

    static let heroFont = Font.system(.title2, design: .default).weight(.semibold)
    static let headlineFont = Font.system(.headline, design: .default).weight(.semibold)
    static let metricFont = Font.system(.body, design: .monospaced).weight(.medium)
    static let captionMetricFont = Font.system(.caption, design: .monospaced)

    static let radiusCard: CGFloat = 8

    private static func srgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

extension View {
    func dashboardList() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.background)
            .listRowSeparatorTint(Theme.border)
    }

    func dashboardScreen() -> some View {
        background(Theme.background)
            .toolbarBackground(Theme.background, for: .automatic)
    }
}
