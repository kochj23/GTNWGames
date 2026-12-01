//
//  WOPRTerminal.swift
//  GTNW Games
//
//  The launch screen, an homage to the WOPR terminal: the logon intro video, then a green-phosphor terminal
//  that lists the games in the film's order (plus MORE GAMES), with the ones nobody knows the rules of marked
//  COMING SOON. Pick with the arrows + Return, a click, or type a command (LIST GAMES, HELP GAMES, PLAY CHESS,
//  JOSHUA, a game's name). GLOBAL THERMONUCLEAR WAR opens the GTNW app. Tic-tac-toe with zero players plays
//  itself to the film's conclusion.
//

import AVKit
import SwiftUI

// MARK: - Catalogue

struct WOPRGame: Identifiable, Equatable {
    enum Action: Equatable { case chess, board(String), gtnw, comingSoon }
    let title: String
    let action: Action
    var id: String { title }

    /// Board games resolve by rawValue, so a card game lights up as soon as its engine is in BoardGameKind.
    var kind: BoardGameKind? { if case .board(let raw) = action { return BoardGameKind(rawValue: raw) } else { return nil } }
    var playable: Bool {
        switch action {
        case .chess, .gtnw: return true
        case .board: return kind != nil
        case .comingSoon: return false
        }
    }
}

enum WOPRCatalog {
    /// The film's list, in its order.
    static let classic: [WOPRGame] = [
        .init(title: "FALKEN'S MAZE", action: .comingSoon),
        .init(title: "BLACK JACK", action: .board("blackjack")),
        .init(title: "GIN RUMMY", action: .board("ginRummy")),
        .init(title: "HEARTS", action: .board("hearts")),
        .init(title: "BRIDGE", action: .board("bridge")),
        .init(title: "CHECKERS", action: .board("checkers")),
        .init(title: "CHESS", action: .chess),
        .init(title: "POKER", action: .board("poker")),
        .init(title: "FIGHTER COMBAT", action: .comingSoon),
        .init(title: "GUERRILLA ENGAGEMENT", action: .comingSoon),
        .init(title: "DESERT WARFARE", action: .comingSoon),
        .init(title: "AIR-TO-GROUND ACTIONS", action: .comingSoon),
        .init(title: "THEATERWIDE TACTICAL WARFARE", action: .comingSoon),
        .init(title: "THEATERWIDE BIOTOXIC AND CHEMICAL WARFARE", action: .comingSoon),
        .init(title: "GLOBAL THERMONUCLEAR WAR", action: .gtnw),
    ]
    /// Everything else this machine can play.
    static let more: [WOPRGame] = [
        ("REVERSI", "reversi"), ("CONNECT FOUR", "connectFour"), ("CHINESE CHECKERS", "chineseCheckers"),
        ("GO", "go"), ("BACKGAMMON", "backgammon"), ("BATTLESHIP", "battleship"), ("GLOBAL CONQUEST", "conquest"),
        ("HEX", "hex"), ("GOMOKU", "gomoku"), ("MANCALA", "mancala"), ("NINE MEN'S MORRIS", "nineMensMorris"),
        ("DOTS AND BOXES", "dotsAndBoxes"), ("TIC-TAC-TOE", "ticTacToe"),
    ].map { WOPRGame(title: $0.0, action: .board($0.1)) }
    static var all: [WOPRGame] { classic + more }

    static func normalize(_ s: String) -> String {
        s.uppercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "-", with: " ").filter { $0.isLetter || $0.isNumber || $0 == " " }
            .split(separator: " ").joined(separator: " ")
    }
    /// A typed name to a game: exact, then a unique prefix/contains match ("BLACKJACK", "TTT" excepted).
    static func find(_ typed: String) -> WOPRGame? {
        let t = normalize(typed).replacingOccurrences(of: "BLACKJACK", with: "BLACK JACK")
            .replacingOccurrences(of: "TICTACTOE", with: "TIC TAC TOE")
        guard !t.isEmpty else { return nil }
        let pairs = all.map { (normalize($0.title), $0) }
        if let e = pairs.first(where: { $0.0 == t }) { return e.1 }
        let hits = pairs.filter { $0.0.hasPrefix(t) || $0.0.contains(t) }
        return hits.count == 1 ? hits[0].1 : nil
    }
}

// MARK: - Terminal model

@MainActor
final class WOPRTerminal: ObservableObject {
    enum Phase { case intro, terminal }
    enum Launch: Equatable { case chess, board(BoardGameKind), gtnw }

    @Published var phase: Phase
    @Published private(set) var lines: [String] = []
    @Published var input = ""
    @Published var selection = 6   // CHESS, as the film offers it
    @Published private(set) var typing = false
    var launch: (Launch) -> Void = { _ in }

    private var queue: [String] = []
    private var timer: Timer?
    private var offeredChess = false
    let charDelay: TimeInterval

    init(playIntro: Bool, charDelay: TimeInterval = 0.022) {
        self.charDelay = charDelay
        phase = playIntro && Self.introURL != nil ? .intro : .terminal
        if phase == .terminal { greet() }
    }

    static var introURL: URL? {
        Bundle.main.url(forResource: "wopr-intro", withExtension: "mp4")
            ?? Bundle.main.url(forResource: "wopr-intro", withExtension: "mp4", subdirectory: "Intro")
    }

    func introFinished() {
        guard phase == .intro else { return }
        phase = .terminal
        greet()
    }

    private func greet() {
        lines = []
        say(["GREETINGS PROFESSOR FALKEN.", "", "SHALL WE PLAY A GAME?", ""])
    }

    /// Queues lines to print at teletype speed.
    func say(_ new: [String]) {
        queue += new
        guard timer == nil else { return }
        typing = true
        lines.append("")
        timer = Timer.scheduledTimer(withTimeInterval: charDelay, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard !queue.isEmpty else { timer?.invalidate(); timer = nil; typing = false; lines.removeLast(); return }
        let target = queue[0], shown = lines[lines.count - 1]
        if shown.count < target.count {
            lines[lines.count - 1] = String(target.prefix(shown.count + 1))
            if shown.count % 2 == 0 { SoundPlayer.shared.play(.click) }
        } else {
            queue.removeFirst()
            lines.append("")
        }
    }

    /// Prints everything still queued at once (any key while typing).
    func flush() {
        guard typing else { return }
        timer?.invalidate(); timer = nil
        lines.removeLast()
        lines += queue
        queue = []
        typing = false
    }

    func move(_ d: Int) {
        let n = WOPRCatalog.all.count
        selection = (selection + d + n) % n
    }

    /// Return: run the typed command, or launch the highlighted game when nothing is typed.
    func submit() {
        let typed = input.trimmingCharacters(in: .whitespaces)
        input = ""
        if typed.isEmpty { choose(WOPRCatalog.all[selection]); return }
        lines.append("> " + typed.uppercased())
        run(typed)
    }

    func run(_ typed: String) {
        let t = WOPRCatalog.normalize(typed)
        switch t {
        case "LIST GAMES", "LIST":
            say(["SEE LIST ABOVE. ARROWS AND RETURN, A CLICK, OR TYPE A NAME."])
        case "HELP GAMES":
            say(["GAMES: MODELS AND SIMULATIONS WITH TACTICAL AND STRATEGIC USES.",
                 "TYPE A GAME'S NAME, OR PLAY <NAME>. COMING SOON ENTRIES ARE STILL CLASSIFIED."])
        case "HELP", "?":
            say(["COMMANDS: LIST GAMES, HELP GAMES, PLAY <GAME>, LOGON, JOSHUA.",
                 "TIC-TAC-TOE 0 PLAYERS RUNS A SIMULATION."])
        case "JOSHUA", "LOGON", "LOGON JOSHUA":
            if Self.introURL != nil { phase = .intro } else { greet() }
        case _ where t.contains("TIC TAC TOE") && (t.contains(" 0") || t.contains("ZERO")):
            simulateTicTacToe()
        case "HELLO", "HI":
            say(["HELLO. THE GAMES ARE READY WHEN YOU ARE."])
        default:
            let name = t.hasPrefix("PLAY ") ? String(t.dropFirst(5)) : t
            if let g = WOPRCatalog.find(name) { choose(g) } else { say(["COMMAND NOT RECOGNIZED. TYPE HELP."]) }
        }
    }

    func choose(_ g: WOPRGame) {
        if let i = WOPRCatalog.all.firstIndex(of: g) { selection = i }
        switch g.action {
        case .comingSoon:
            say(["\(g.title): COMING SOON. FILE STILL CLASSIFIED."])
        case .gtnw:
            if !offeredChess {
                offeredChess = true
                say(["WOULDN'T YOU PREFER A GOOD GAME OF CHESS?", "(SELECT IT AGAIN TO CONFIRM.)"])
            } else {
                offeredChess = false
                say(["FINE.", "OPENING GLOBAL THERMONUCLEAR WAR."])
                launch(.gtnw)
            }
        case .chess:
            say(["CHESS. YOUR MOVE."]); launch(.chess)
        case .board:
            guard let k = g.kind else { say(["\(g.title): COMING SOON. FILE STILL CLASSIFIED."]); return }
            say(["\(g.title). LOADING."]); launch(.board(k))
        }
    }

    // MARK: Zero-player tic-tac-toe

    /// Perfect play from every opening, printed as fast boards, then the conclusion.
    func simulateTicTacToe() {
        var out: [String] = ["SIMULATION: TIC-TAC-TOE, 0 PLAYERS."]
        for opening in 0..<9 {
            var b = [Character](repeating: " ", count: 9)
            b[opening] = "X"
            var p: Character = "O"
            while TicTac.winner(b) == nil && b.contains(" ") {
                b[TicTac.best(b, p)] = p
                p = p == "X" ? "O" : "X"
            }
            let w = TicTac.winner(b)
            out.append(stride(from: 0, to: 9, by: 3).map { String(b[$0..<$0 + 3]).replacingOccurrences(of: " ", with: ".") }
                .joined(separator: "|") + "   WINNER: " + (w.map { String($0) } ?? "NONE"))
        }
        out += ["", "A STRANGE GAME.", "THE ONLY WINNING MOVE IS NOT TO PLAY.", "", "HOW ABOUT A NICE GAME OF CHESS?"]
        say(out)
    }
}

/// A tiny perfect tic-tac-toe player for the terminal's simulation.
enum TicTac {
    static let wins = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]]
    static func winner(_ b: [Character]) -> Character? {
        for w in wins where b[w[0]] != " " && b[w[0]] == b[w[1]] && b[w[1]] == b[w[2]] { return b[w[0]] }
        return nil
    }
    static func score(_ b: [Character], _ p: Character, _ me: Character) -> Int {
        if let w = winner(b) { return w == me ? 1 : -1 }
        if !b.contains(" ") { return 0 }
        let other: Character = p == "X" ? "O" : "X"
        let scores = b.indices.filter { b[$0] == " " }.map { i -> Int in var c = b; c[i] = p; return score(c, other, me) }
        return p == me ? scores.max()! : scores.min()!
    }
    static func best(_ b: [Character], _ p: Character) -> Int {
        let other: Character = p == "X" ? "O" : "X"
        return b.indices.filter { b[$0] == " " }.max { i, j in
            var x = b; x[i] = p; var y = b; y[j] = p
            return score(x, other, p) < score(y, other, p)
        }!
    }
}

// MARK: - View

struct WOPRTerminalView: View {
    @ObservedObject var t: WOPRTerminal
    @FocusState private var focused: Bool
    static let green = Color(red: 0.2, green: 1, blue: 0.4)

    var body: some View {
        ZStack {
            Color(red: 0.01, green: 0.03, blue: 0.015).ignoresSafeArea()
            switch t.phase {
            case .intro:
                IntroPlayer(url: WOPRTerminal.introURL) { t.introFinished() }
                    .overlay(alignment: .bottomTrailing) {
                        Button("SKIP ▸") { t.introFinished() }
                            .buttonStyle(.plain).font(.system(.callout, design: .monospaced)).foregroundStyle(Self.green.opacity(0.7))
                            .padding(18).keyboardShortcut(.cancelAction)
                    }
            case .terminal:
                terminal
            }
            Scanlines().allowsHitTesting(false)
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { focused = true }
        .onKeyPress(phases: .down) { key in handle(key) }
    }

    private var terminal: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(WOPRCatalog.all.enumerated()), id: \.element.id) { i, g in
                    if i == WOPRCatalog.classic.count {
                        Text("").padding(.top, 6)
                        Text("MORE GAMES:").opacity(0.75)
                    }
                    row(g, index: i)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(t.lines.enumerated()), id: \.offset) { _, l in Text(l.isEmpty ? " " : l) }
                        Text("> " + t.input + (t.typing ? "" : "█")).id("prompt")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: t.lines) { proxy.scrollTo("prompt", anchor: .bottom) }
            }
        }
        .font(.system(size: 17, weight: .medium, design: .monospaced))
        .foregroundStyle(Self.green)
        .shadow(color: Self.green.opacity(0.75), radius: 6)
        .padding(48)
        .accessibilityElement(children: .contain)
    }

    private func row(_ g: WOPRGame, index i: Int) -> some View {
        let selected = i == t.selection
        return Button { t.choose(g) } label: {
            HStack(spacing: 10) {
                Text(selected ? "▶" : " ")
                Text(g.title)
                if !g.playable { Text("(COMING SOON)").opacity(0.55) }
            }
            .opacity(g.playable ? 1 : 0.5)
            .padding(.horizontal, 4)
            .background(selected ? Self.green.opacity(0.18) : .clear)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(g.title + (g.playable ? "" : ", coming soon"))
    }

    private func handle(_ key: KeyPress) -> KeyPress.Result {
        if t.phase == .intro { t.introFinished(); return .handled }
        if t.typing { t.flush() }
        switch key.key {
        case .upArrow: t.move(-1)
        case .downArrow: t.move(1)
        case .return: t.submit()
        case .delete: if !t.input.isEmpty { t.input.removeLast() }
        case .escape: t.input = ""
        default:
            guard let c = key.characters.first, c.isLetter || c.isNumber || c == " " || c == "-" || c == "'" || c == "?",
                  key.modifiers.subtracting(.shift).isEmpty else { return .ignored }
            t.input.append(contentsOf: key.characters.uppercased())
            SoundPlayer.shared.play(.click)
        }
        return .handled
    }
}

/// CRT scanlines over everything.
struct Scanlines: View {
    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = 0
            while y < size.height {
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(0.28)))
                y += 3
            }
        }
        .ignoresSafeArea()
    }
}

/// Plays the intro video once, without controls, and reports the end.
struct IntroPlayer: NSViewRepresentable {
    let url: URL?
    let done: () -> Void

    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.controlsStyle = .none
        v.videoGravity = .resizeAspect
        guard let url else { DispatchQueue.main.async { done() }; return v }
        let p = AVPlayer(url: url)
        v.player = p
        context.coordinator.token = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: p.currentItem, queue: .main) { _ in done() }
        p.play()
        return v
    }

    func updateNSView(_ v: AVPlayerView, context: Context) {}

    static func dismantleNSView(_ v: AVPlayerView, coordinator: Coordinator) {
        v.player?.pause()
        if let t = coordinator.token { NotificationCenter.default.removeObserver(t) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var token: NSObjectProtocol? }
}
