//
//  ArcadeTheme.swift
//  GTNW Chess — the ONE place the Board Games window takes its look from: the GTNW (Global Thermal Nuclear War)
//  command-centre skin. Values are GTNW's own (Shared/Models/ModernDesignSystem.swift, Design/Theme.swift,
//  Views/SituationRoom/VectorWorldMap.swift): WOPR terminal greens/ambers, neon cyan vector lines, DEFCON chips,
//  glass panels, scanlines, everything monospaced and UPPERCASE.
//

import AppKit
import SwiftUI

enum ArcadeTheme {
    // MARK: GTNW palette
    static let terminalGreen = NSColor(red: 0, green: 1, blue: 0, alpha: 1)
    static let terminalAmber = NSColor(red: 1, green: 0.75, blue: 0, alpha: 1)
    static let terminalRed = NSColor(red: 1, green: 0.2, blue: 0.2, alpha: 1)        // map "hostile"
    static let neonCyan = NSColor(red: 0, green: 0.9, blue: 1, alpha: 1)
    static let neonPurple = NSColor(red: 0.7, green: 0.3, blue: 1, alpha: 1)
    static let neonPink = NSColor(red: 1, green: 0.3, blue: 0.6, alpha: 1)
    static let friendlyGreen = NSColor(red: 0.25, green: 0.95, blue: 0.4, alpha: 1)  // map "friendly"
    static let selection = NSColor(red: 1, green: 0.85, blue: 0.25, alpha: 1)        // map selection gold
    static let ocean = NSColor(red: 0.02, green: 0.06, blue: 0.14, alpha: 1)

    /// Forces, GTNW wargame style. 2-player games are BLUE vs RED; Chinese checkers adds four more commands.
    static let seat: [NSColor] = [neonCyan, terminalRed, terminalAmber, friendlyGreen, neonPurple, neonPink]
    static let seatNamesAll = ["BLUE FORCE", "RED FORCE", "AMBER FORCE", "GREEN FORCE", "VIOLET FORCE", "PINK FORCE"]
    static func seatColor(_ i: Int) -> NSColor { seat[((i % seat.count) + seat.count) % seat.count] }
    static func seatNames(_ n: Int) -> [String] { Array(seatNamesAll.prefix(max(1, n))) }

    // 3D board
    static let table = NSColor(red: 0.0, green: 0.0, blue: 0.03, alpha: 1)
    static let boardLight = NSColor(red: 0.04, green: 0.10, blue: 0.20, alpha: 1)
    static let boardDark = ocean
    static let grid = neonCyan.withAlphaComponent(0.45)
    static let hole = NSColor(red: 0.0, green: 0.02, blue: 0.05, alpha: 1)
    static let highlight = terminalGreen
    static let lastMove = selection

    // MARK: SwiftUI
    static let background = LinearGradient(colors: [Color(red: 0.05, green: 0.05, blue: 0.1), .black], startPoint: .top, endPoint: .bottom)
    static let text = Color(nsColor: terminalGreen)
    static let header = Color(nsColor: terminalAmber)
    static let accent = Color(nsColor: neonCyan)
    static let alert = Color(nsColor: terminalRed)
    static let dim = Color(nsColor: neonCyan).opacity(0.55)

    static func title(_ s: CGFloat = 22) -> Font { .system(size: s, weight: .bold, design: .monospaced) }
    static func body(_ s: CGFloat = 13) -> Font { .system(size: s, weight: .regular, design: .monospaced) }
    static func mono(_ s: CGFloat = 12, _ w: Font.Weight = .medium) -> Font { .system(size: s, weight: w, design: .monospaced) }

    // MARK: Copy (WOPR)
    static let windowTitle = "WOPR BOARD GAMES"
    static let greeting = "SHALL WE PLAY A GAME?"
    static let thinking = "WOPR COMPUTING…"
    static func drawLine() -> String { "A STRANGE GAME. THE ONLY WINNING MOVE IS NOT TO PLAY." }
    static let again = "SHALL WE PLAY ANOTHER GAME?"

    /// DEFCON for the human's side: 5 calm ... 1 about to lose. From the engine's evaluation and game end.
    static func defcon(evaluation: Double, scale: Double, over: Bool, won: Bool?) -> Int {
        if over { return won == true ? 5 : 1 }
        let x = evaluation / max(0.0001, scale)       // ~ -1 (losing) ... +1 (winning)
        switch x {
        case 0.5...: return 5
        case 0.1..<0.5: return 4
        case -0.1..<0.1: return 3
        case -0.5 ..< -0.1: return 2
        default: return 1
        }
    }
    static func defconColor(_ level: Int) -> Color {
        switch level { case 5: return .blue; case 4: return Color(nsColor: friendlyGreen); case 3: return Color(nsColor: terminalAmber)
        case 2: return .orange; default: return Color(nsColor: terminalRed) }
    }
}

// MARK: - GTNW components (ported: themedPanel, ThemedButtonStyle, ScanlineOverlay)

struct GTNWPanel: ViewModifier {
    var accent: Color = ArcadeTheme.accent
    func body(content: Content) -> some View {
        content.padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(accent.opacity(0.35), lineWidth: 1))
    }
}

extension View {
    func gtnwPanel(_ accent: Color = ArcadeTheme.accent) -> some View { modifier(GTNWPanel(accent: accent)) }
    /// GTNW's neon glow: stacked shadows.
    func neonGlow(_ c: Color, radius: CGFloat = 6) -> some View {
        shadow(color: c.opacity(0.8), radius: radius).shadow(color: c.opacity(0.4), radius: radius * 2)
    }
}

struct GTNWButtonStyle: ButtonStyle {
    var color: Color = ArcadeTheme.accent
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(ArcadeTheme.mono(12, .bold))
            .textCase(.uppercase)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(prominent ? Color.black : color)
            .background(RoundedRectangle(cornerRadius: 8).fill(prominent ? color : color.opacity(configuration.isPressed ? 0.3 : 0.12)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.6), lineWidth: 1))
    }
}

/// 2 pt faint rows every 6 pt drifting down — GTNW's CRT scanlines. Honours Reduce Motion.
struct ScanlineOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0
    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                var y = phase
                while y < size.height {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 2)), with: .color(.white.opacity(0.02)))
                    y += 6
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 2).repeatForever(autoreverses: false)) { phase = 6 }
        }
    }
}

/// GTNW's DEFCON chip: black text on the level's colour; the dot pulses at DEFCON 2 and 1.
struct DefconChip: View {
    let level: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Color.black).frame(width: 8, height: 8)
                .scaleEffect(pulse && level <= 2 ? 1.5 : 1).opacity(pulse && level <= 2 ? 0.3 : 1)
            Text("DEFCON \(level)").font(ArcadeTheme.mono(13, .bold)).foregroundStyle(.black)
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(ArcadeTheme.defconColor(level)))
        .neonGlow(ArcadeTheme.defconColor(level), radius: level <= 2 ? 6 : 2)
        .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { pulse = true } } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("DEFCON \(level)")
    }
}
