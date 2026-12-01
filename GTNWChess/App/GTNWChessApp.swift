//
//  GTNWChessApp.swift
//  GTNW Chess
//
//  App entry: one restorable main window, the Settings window, and the native menus (New Game, Open/Save PGN,
//  Undo, Flip Board, 2D/3D, Full Screen, LAN, hints). Headless flags: --setup-credentials, --selftest, --wopr (one Slack/Signal turn; see WOPRCLI).
//

import NovaAIKit
import SwiftUI

extension Notification.Name {
    static let gtnwCommand = Notification.Name("GTNWChess.command")
}

func post(_ cmd: String) { NotificationCenter.default.post(name: .gtnwCommand, object: cmd) }

@MainActor
enum AppLaunch {
    static var controller: GameController?

    static func shouldOfferSignIn(_ c: GameController) -> Bool {
        guard !RuntimeEnv.underXCTest, !RuntimeEnv.demo, !CommandLine.arguments.contains("--no-signin") else { return false }
        guard hasPlayHistoryServer() else { return false }
        if c.outbox.sink is PGPlaySink { return false }
        return !c.site.isConfigured && !UserDefaults.standard.bool(forKey: Prefs.siteSkipped)
    }

    /// A release from tools/release.sh ships without the Nova Games CA certificates, so it has no play-history server
    /// to sign in to.
    nonisolated static func hasPlayHistoryServer(_ bundle: Bundle = .main) -> Bool {
        !GamesSiteClient.bundledCA(bundle).isEmpty || !PGConfig.bundledCA(bundle).isEmpty
    }

    static let gtnwBundleID = "com.wopr.gtnw.macos"
    /// Flags that set up a chess game go straight to the chess window.
    static var wantsChess: Bool {
        let a = CommandLine.arguments
        return ["--vs-nova", "--lan-host", "--lan-join", "--fen", "--pgn", "--auto-moves", "--2d", "--chess"].contains(where: a.contains)
    }
    static var skipsIntro: Bool {
        RuntimeEnv.underXCTest || RuntimeEnv.demo || wantsChess || CommandLine.arguments.contains("--skip-intro")
            || RuntimeEnv.argument(after: "--board-game") != nil
    }

    /// Launch arguments used for screenshots, QA and the two-instance LAN test.
    static func applyLaunchArguments(_ c: GameController) {
        let a = CommandLine.arguments
        if let fen = RuntimeEnv.argument(after: "--fen") { try? c.loadFEN(fen) }
        if let pgnPath = RuntimeEnv.argument(after: "--pgn"), let text = try? String(contentsOfFile: pgnPath, encoding: .utf8) { try? c.importPGN(text) }
        if a.contains("--2d") { c.is3D = false }
        if let lvl = RuntimeEnv.argument(after: "--vs-nova").flatMap(Int.init).flatMap(EngineLevel.init(rawValue:)) {
            var cfg = NewGameConfig(); cfg.level = lvl; cfg.playerName = Prefs.playerDisplayName; c.newGame(cfg)
        }
        if let code = RuntimeEnv.argument(after: "--lan-host") {
            _ = try? c.hostLAN(name: RuntimeEnv.argument(after: "--name") ?? Prefs.playerDisplayName, side: "white", clock: nil,
                               code: LANSecurity.isValidCode(code) ? code : nil)
        }
        if let addr = RuntimeEnv.argument(after: "--lan-join"), let code = RuntimeEnv.argument(after: "--code") {
            try? c.joinLAN(nil, address: addr, code: code, name: RuntimeEnv.argument(after: "--name") ?? Prefs.playerDisplayName)
        }
        if let script = RuntimeEnv.argument(after: "--auto-moves") {
            AutoPlayer.shared.run(script.split(separator: ",").map(String.init), controller: c)
        }
    }
}

/// Plays a scripted list of SAN moves for this Mac's side (two-instance LAN test, demos).
@MainActor
final class AutoPlayer {
    static let shared = AutoPlayer()
    private var timer: Timer?

    func run(_ sans: [String], controller c: GameController) {
        var queue = sans
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard !queue.isEmpty else { self?.timer?.invalidate(); return }
                guard c.canInteract, let m = c.game.position.move(san: queue[0]) else { return }
                queue.removeFirst()
                c.commit(m, source: .local)
            }
        }
    }
}

/// Entry point. Flag values like `--board-game checkers` are not files: unless AppKit is told so before it starts,
/// it sends an open-documents event for "checkers" instead of a plain launch and SwiftUI presents no window at all.
@main
enum Main {
    static func main() {
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        GTNWChessApp.main()
    }
}

struct GTNWChessApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var controller: GameController
    @StateObject private var ai: NovaAI
    @StateObject private var arcade: ArcadeController
    @StateObject private var terminal: WOPRTerminal
    // Remappable gameplay shortcuts (Settings › Keys); reading them here rebuilds the menus when one changes.
    @AppStorage(GameKey.hint.prefKey) private var hintKey = GameKey.hint.defaultCombo.stored
    @AppStorage(GameKey.undo.prefKey) private var undoKey = GameKey.undo.defaultCombo.stored
    @AppStorage(GameKey.flip.prefKey) private var flipKey = GameKey.flip.defaultCombo.stored
    @AppStorage(GameKey.toggle3D.prefKey) private var toggle3DKey = GameKey.toggle3D.defaultCombo.stored
    @AppStorage(GameKey.resetCamera.prefKey) private var resetCameraKey = GameKey.resetCamera.defaultCombo.stored
    @AppStorage(GameKey.skipBattle.prefKey) private var skipKey = GameKey.skipBattle.defaultCombo.stored

    private func shortcut(_ k: GameKey, _ stored: String) -> KeyboardShortcut { (KeyCombo(stored) ?? k.defaultCombo).shortcut }

    init() {
        CLI.runIfRequested()
        Prefs.register()
        let c = GameController()
        _controller = StateObject(wrappedValue: c)
        _ai = StateObject(wrappedValue: AppAI.shared)
        let arcade = ArcadeController(outbox: c.outbox, ai: AppAI.shared, playerName: Prefs.playerDisplayName)
        if let k = RuntimeEnv.argument(after: "--board-game").flatMap(BoardGameKind.init(rawValue:)) {
            let n = RuntimeEnv.argument(after: "--players").flatMap(Int.init) ?? 2
            arcade.newGame(k, players: n, seats: ArcadeController.defaultSeats(players: n))
        }
        _arcade = StateObject(wrappedValue: arcade)
        _terminal = StateObject(wrappedValue: WOPRTerminal(playIntro: !AppLaunch.skipsIntro))
        AppLaunch.controller = c
        SoundPlayer.shared.enabled = UserDefaults.standard.bool(forKey: Prefs.sound)
        SoundPlayer.shared.volume = Float(UserDefaults.standard.double(forKey: Prefs.volume))
        if !RuntimeEnv.underXCTest {
            if CommandLine.arguments.contains("--fresh") || !c.resumeSaved() {
                var cfg = NewGameConfig()
                cfg.playerName = Prefs.playerDisplayName
                c.newGame(cfg)
            }
            AppLaunch.applyLaunchArguments(c)
            c.outbox.flush()
            Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in Task { @MainActor in c.outbox.flush() } }
        }
    }

    var body: some Scene {
        // The first scene opens at launch: the WOPR terminal, where you choose the game (as in the film).
        Window("GTNW Games", id: "wopr") {
            WOPRLauncher(terminal: terminal, arcade: arcade)
                .frame(minWidth: 980, minHeight: 640)
        }
        .defaultSize(width: 1280, height: 800)
        .launch(.presented)
        Window("Chess", id: "main") {
            ContentView(controller: controller, ai: ai)
                .frame(minWidth: 920, minHeight: 600)
        }
        .defaultSize(width: 1280, height: 800)
        .launch(.suppressed)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Game…") { post("new") }.keyboardShortcut("n")
                Button("Open PGN…") { post("open") }.keyboardShortcut("o")
                Button("Save PGN…") { post("save") }.keyboardShortcut("s")
                Divider()
                Button("Host LAN Game…") { post("host") }.keyboardShortcut("h", modifiers: [.command, .shift])
                Button("Join LAN Game…") { post("join") }.keyboardShortcut("j", modifiers: [.command, .shift])
                Divider()
                Button("Set Up Position (FEN)…") { post("fen") }
                Button("Copy FEN") { post("copyfen") }.keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Copy PGN") { post("copypgn") }
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo Move (Takeback)") { post("undo") }.keyboardShortcut(shortcut(.undo, undoKey))
            }
            CommandGroup(after: .toolbar) {
                Button("Flip Board") { post("flip") }.keyboardShortcut(shortcut(.flip, flipKey))
                Button("Toggle 2D / 3D") { post("toggle3d") }.keyboardShortcut(shortcut(.toggle3D, toggle3DKey))
                Button("Reset Camera") { post("resetcam") }.keyboardShortcut(shortcut(.resetCamera, resetCameraKey))
                Button("Skip Battle") { post("skip") }.keyboardShortcut(shortcut(.skipBattle, skipKey))
                Divider()
                Button("Toggle Full Screen") { NSApp.keyWindow?.toggleFullScreen(nil) }.keyboardShortcut("f", modifiers: [.command, .control])
            }
            CommandMenu("Game") {
                Button("Hint") { post("hint") }.keyboardShortcut(shortcut(.hint, hintKey))
                Button("Offer Draw") { post("draw") }
                Button("Resign…") { post("resign") }
                Divider()
                Button("Sign In to Nova Games…") { post("signin") }
            }
            CommandMenu("Games") { WOPRMenuButton(); BoardGamesMenuButton(); ChessMenuButton() }
        }
        Window(ArcadeTheme.windowTitle, id: "boardgames") {
            ArcadeView(c: arcade)
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1360, height: 820)
        .launch(.suppressed)
        Settings {
            SettingsView(controller: controller, ai: ai)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppLaunch.controller?.autosave()
            AppLaunch.controller?.lan.stop()
        }
        let engine = MainActor.assumeIsolated { AppLaunch.controller?.engine }
        let done = DispatchSemaphore(value: 0)
        Task.detached { await engine?.shutdown(); done.signal() }
        _ = done.wait(timeout: .now() + 1.5)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}

/// Headless commands (exit without showing UI).
enum CLI {
    static func runIfRequested() {
        let a = CommandLine.arguments
        if a.contains("--setup-credentials") {
            do { print("GTNW Chess play-history credentials: \(try PlayCredentials.setupFromCore3())") ; exit(0) }
            catch {
                Log.app.error("--setup-credentials failed: \(error.localizedDescription, privacy: .public)")
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
        }
        if a.contains("--wopr") { WOPRCLI.run() }
        if a.contains("--selftest") {
            let p = Position.start
            let move = UCIEngine.locate().flatMap(selftestMove)
            let ok = p.perft(3) == 8902 && move != nil
            print("selftest perft(3)=\(p.perft(3)) stockfish=\(UCIEngine.locate()?.path ?? "missing") bestmove=\(move ?? "none")")
            exit(ok ? 0 : 1)
        }
    }

    /// Launches Stockfish as a subprocess and asks for one legal move (proves the engine runs under this signature).
    static func selftestMove(_ url: URL) -> String? {
        let done = DispatchSemaphore(value: 0)
        let box = SelftestBox()
        Task.detached {
            let e = UCIEngine(url: url, timeout: 15)
            box.move = try? await e.bestMove(fen: Position.startFEN, moves: [], level: .cadet)
            await e.shutdown()
            done.signal()
        }
        guard done.wait(timeout: .now() + 20) == .success, let m = box.move else { return nil }
        var g = Game()
        return (try? g.play(uci: m)) != nil ? m : nil
    }
}

private final class SelftestBox: @unchecked Sendable { var move: String? }

/// Games ▸ WOPR Terminal: back to the game list.
struct WOPRMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("WOPR Terminal") { openWindow(id: "wopr") }.keyboardShortcut("0", modifiers: [.command])
    }
}

/// Games ▸ Chess.
struct ChessMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Chess") { openWindow(id: "main") }.keyboardShortcut("c", modifiers: [.command, .option])
    }
}

/// The terminal window: launches what the player picks into the chess or board-games window, or opens GTNW.
struct WOPRLauncher: View {
    @ObservedObject var terminal: WOPRTerminal
    @ObservedObject var arcade: ArcadeController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        WOPRTerminalView(t: terminal)
            .onAppear {
                terminal.launch = { launch($0) }
                // QA/video capture: --terminal-script "help games;tic tac toe 0 players" types commands in turn.
                if let script = RuntimeEnv.argument(after: "--terminal-script") {
                    for (i, cmd) in script.split(separator: ";").enumerated() {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 + Double(i) * 4) {
                            terminal.flush(); terminal.input = cmd.uppercased(); terminal.submit()
                        }
                    }
                }
                // Launch flags for a specific game skip the terminal step (screenshots, LAN tests, QA).
                if AppLaunch.wantsChess { openWindow(id: "main") }
                if RuntimeEnv.argument(after: "--board-game") != nil { openWindow(id: "boardgames") }
            }
    }

    private func launch(_ l: WOPRTerminal.Launch) {
        switch l {
        case .chess:
            openWindow(id: "main")
        case .board(let k):
            let n = k.rawValue == "poker" && k.playerOptions.contains(4) ? 4 : k.playerOptions[0]
            arcade.newGame(k, players: n, seats: ArcadeController.defaultSeats(players: n))
            openWindow(id: "boardgames")
        case .gtnw:
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: AppLaunch.gtnwBundleID) {
                NSWorkspace.shared.openApplication(at: url, configuration: .init())
            } else {
                terminal.say(["GTNW IS NOT INSTALLED ON THIS MACHINE.", "HOW ABOUT A NICE GAME OF CHESS?"])
            }
        }
    }
}

/// Games ▸ Board Games… in their own window.
struct BoardGamesMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Board Games…") { openWindow(id: "boardgames") }.keyboardShortcut("b", modifiers: [.command, .shift])
    }
}

enum LaunchPresence { case presented, suppressed }

extension Scene {
    /// Every launch starts at the WOPR terminal (as in the film): it always opens, and the game windows are neither
    /// opened nor restored on their own (macOS 15+; on 14 the first scene opens and restoration applies).
    func launch(_ p: LaunchPresence) -> some Scene {
        if #available(macOS 15, *) {
            return self.defaultLaunchBehavior(p == .presented ? .presented : .suppressed).restorationBehavior(.disabled)
        } else {
            return self
        }
    }
}
