//
//  ArcadeController.swift
//  GTNW Chess — drives the Board Games window: seats (human / AI / LAN peer), clicks, AI turns, undo,
//  Nova commentary, play recording and two-Mac LAN play, for every BoardGameKind through AnyBoardGame.
//
//  Chess keeps GameController. This controller shares its services (outbox, NovaAI, sound, LAN transport)
//  and never touches the chess game.
//

import Foundation
import NovaAIKit
import SwiftUI

enum SeatControl: Hashable, Codable, Sendable {
    case human
    case ai(level: Int)   // 0 Easy, 1 Medium, 2 Hard, 3 Nova
    case remote           // the LAN peer

    static let levelNames = ["Easy", "Medium", "Hard", "Nova"]
    var label: String {
        switch self {
        case .human: return "Human"
        case .ai(let l): return "AI · \(Self.levelNames[min(3, max(0, l))])"
        case .remote: return "LAN opponent"
        }
    }
}

struct ArcadeFeedItem: Identifiable, Equatable {
    enum Kind { case move, nova, system }
    let id = UUID()
    var kind: Kind
    var text: String
    var source: String = ""
}

@MainActor
final class ArcadeController: ObservableObject {
    @Published private(set) var game: AnyBoardGame
    @Published private(set) var kind: BoardGameKind
    @Published private(set) var seats: [SeatControl]
    @Published private(set) var selected: Cell?
    @Published private(set) var lastMove: MoveShape?
    @Published private(set) var thinking = false
    @Published private(set) var feed: [ArcadeFeedItem] = []
    @Published private(set) var novaBusy = false
    @Published private(set) var lanStatus: String?
    @Published private(set) var lanCode: String?
    @Published var commentaryOn = true
    /// A move (and any battle) is animating on the 3D board: input waits, AI and LAN moves queue until it ends.
    @Published private(set) var animating = false
    /// Set by the 3D board when it's on screen: every played move then locks input until it calls
    /// `animationFinished()` (a watchdog unlocks after `animationWatchdog` seconds in case the view goes away).
    var animatesMoves = false
    var animationWatchdog: Double = 45
    /// Asks the board to skip the running animation (wired by the 3D board).
    var onSkipAnimation: (() -> Void)?
    private var animationToken = 0
    private var pendingAI: (token: Int, index: Int)?
    private var pendingLAN: [LANMessage] = []

    let outbox: PlayOutbox?
    let ai: NovaAI
    let lan = LANSession()
    var playerName: String
    /// Delay before an AI move lands, so a human can follow it. Tests set 0.
    var aiPacing: Double = 0.45
    private var generation = 0          // bumps on new game / undo / resync: stale AI or Nova replies are dropped
    private var sessionID = UUID()
    private var startedAt = Date()
    private var seq = 0
    private var hostSeat = 0
    private let log = Log.app

    init(outbox: PlayOutbox?, ai: NovaAI, playerName: String = "Player") {
        self.outbox = outbox
        self.ai = ai
        self.playerName = playerName
        kind = .checkers
        game = BoardGameKind.checkers.make()
        seats = [.human, .ai(level: 1)]
        lan.onMessage = { [weak self] m in self?.handleLAN(m) }
        lan.onConnected = { [weak self] in self?.lanConnected() }
        lan.onDisconnected = { [weak self] in self?.lanStatus = "Opponent disconnected — waiting for them to reconnect" }
    }

    // MARK: - Derived state

    var shapes: [MoveShape] { game.shapes() }
    /// Display names come from the theme (GTNW forces), not the rules engine.
    var seatNames: [String] { ArcadeTheme.seatNames(players) }
    /// The seat the DEFCON chip and win/loss speak for: the first local human (else seat 0).
    var perspective: Int { seats.firstIndex(of: .human) ?? 0 }
    var defcon: Int {
        let scale = kind.defconScale
        let won = game.winner.map { $0 == perspective }
        // Me vs the strongest rival, halved: 0 when level for every game and table size (2-player evals are zero-sum).
        let others = (0..<players).filter { $0 != perspective }.map { game.evaluate(for: $0) }
        let e = (game.evaluate(for: perspective) - (others.max() ?? 0)) / 2
        return ArcadeTheme.defcon(evaluation: e, scale: scale, over: game.isOver, won: won)
    }
    var players: Int { game.playerCount }
    var isLAN: Bool { seats.contains(.remote) }
    var currentSeatControl: SeatControl { seats[game.current] }
    var canHumanMove: Bool { !game.isOver && !thinking && !animating && currentSeatControl == .human }
    var canUndo: Bool { !isLAN && !game.history.isEmpty && seats.contains(.human) && !thinking && !animating }
    /// Whose eyes the board is drawn through (hidden information): the only local human, else everything.
    var viewer: Int? { seats.filter { $0 == .human }.count == 1 ? perspective : nil }
    /// Non-board actions the human can take now (PASS, END ATTACKS…), as indices into `shapes`.
    var actions: [(index: Int, text: String)] {
        canHumanMove ? shapes.enumerated().filter { $0.element.path.isEmpty }.map { ($0.offset, $0.element.text) } : []
    }

    /// Cells the side to move can pick up (multi-cell moves) — the UI glows them.
    var movableCells: Set<Cell> { canHumanMove ? Set(shapes.filter { $0.path.count >= 2 }.map { $0.path[0] }) : [] }
    /// Where the selected piece (or a placement) can go.
    var targetCells: Set<Cell> {
        guard canHumanMove else { return [] }
        if let s = selected { return Set(shapes.filter { $0.path.count >= 2 && $0.path[0] == s }.map { $0.path.last! }) }
        return Set(shapes.filter { $0.path.count == 1 }.map { $0.path[0] })
    }

    var statusLine: String {
        if game.isOver {
            guard let w = game.winner else { return ArcadeTheme.drawLine() }
            return "\(seatNames[w]) WINS. \(ArcadeTheme.again)"
        }
        let who = seatNames[game.current]
        if let note = game.statusNote { return "\(who) · \(note.uppercased())" + (currentSeatControl == .human ? "" : " · \(currentSeatControl == .remote ? "LAN" : ArcadeTheme.thinking)") }
        switch currentSeatControl {
        case .human: return players == 2 && seats.filter({ $0 == .human }).count == 1 ? "YOUR MOVE, \(who)." : "\(who) TO MOVE."
        case .ai: return "\(who): \(ArcadeTheme.thinking)"
        case .remote: return "AWAITING \(who) (LAN LINK)…"
        }
    }

    // MARK: - New game / seats

    func newGame(_ kind: BoardGameKind, players: Int, seats newSeats: [SeatControl]) {
        endLAN()
        var seats = newSeats
        // Blackjack's seat 1 is the house: it only ever has the dealer's forced move, so a machine always deals.
        if kind == .blackjack, seats.count > 1 { seats[1] = .ai(level: 3) }
        start(kind, players: players, seats: seats)
    }

    private func start(_ kind: BoardGameKind, players: Int, seats newSeats: [SeatControl], moves: [Int] = [],
                       seed: UInt64 = .random(in: 1 ... .max)) {
        generation += 1
        self.kind = kind
        game = AnyBoardGame.replay(kind, players: players, seed: seed, moves) ?? kind.make(players: players, seed: seed)
        let n = game.playerCount
        seats = (0..<n).map { $0 < newSeats.count ? newSeats[$0] : .ai(level: 1) }
        selected = nil
        lastMove = nil
        thinking = false
        resetAnimationLock()
        feed = [ArcadeFeedItem(kind: .system, text: ArcadeTheme.greeting),
                ArcadeFeedItem(kind: .system, text: "\(kind.title.uppercased()): \(kind.blurb)")]
        beginRecording()
        scheduleAI()
    }

    static func defaultSeats(players: Int) -> [SeatControl] { [.human] + Array(repeating: .ai(level: 1), count: max(1, players - 1)) }

    // MARK: - Input

    func click(_ cell: Cell) {
        guard canHumanMove else { return }
        let all = shapes
        if let i = all.firstIndex(where: { $0.path.count == 1 && $0.hot.contains(cell) }) { play(i, local: true); return }
        if let s = selected {
            if let i = all.firstIndex(where: { $0.path.count >= 2 && $0.path[0] == s && $0.path.last == cell }) {
                // ponytail: two routes to the same square (rare checkers double-capture forks) take the first.
                play(i, local: true); return
            }
            if s == cell { selected = nil; return }
        }
        selected = all.contains { $0.path.count >= 2 && $0.path[0] == cell } ? cell : nil
        if selected != nil { SoundPlayer.shared.play(.select) }
    }

    /// Keyboard/VoiceOver path: play a move picked from the list.
    func playListed(_ index: Int) { if canHumanMove { play(index, local: true) } }

    func undo() {
        guard canUndo else { return }
        var h = game.history
        // Take back to the last time a human was to move, undoing at least one human move.
        repeat {
            h.removeLast()
            guard let g = AnyBoardGame.replay(kind, players: players, seed: game.seed, h) else { return }
            if seats[g.current] == .human { break }
        } while !h.isEmpty
        generation += 1
        game = AnyBoardGame.replay(kind, players: players, seed: game.seed, h) ?? game
        selected = nil
        lastMove = nil
        thinking = false
        resetAnimationLock()
        say(.system, "Took back to move \(h.count + 1).")
        record("undo", ["ply": h.count])
        scheduleAI()
    }

    // MARK: - Animation lock

    private func lockForAnimation() {
        animating = true
        animationToken += 1
        let t = animationToken, wait = animationWatchdog
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
            guard let self, self.animating, self.animationToken == t else { return }
            self.log.error("arcade animation watchdog fired")
            self.animationFinished()
        }
    }

    private func resetAnimationLock() {
        animating = false
        animationToken += 1
        pendingAI = nil
        pendingLAN = []
    }

    /// The board finished animating the last move (and its battles): unlock, then play anything that queued.
    func animationFinished() {
        guard animating else { return }
        animating = false
        animationToken += 1
        if let p = pendingAI {
            pendingAI = nil
            if p.token == generation { play(p.index, local: true); return }
        }
        if !pendingLAN.isEmpty {
            let m = pendingLAN.removeFirst()
            handleLAN(m)
        }
    }

    /// Skip the running move animation / battle (click, Space or Esc on the board).
    func skipAnimation() { if animating { onSkipAnimation?() } }

    // MARK: - Turns

    private func play(_ index: Int, local: Bool) {
        let shape = shapes.indices.contains(index) ? shapes[index] : nil
        let seat = game.current
        let ply = game.history.count
        guard let shape, game.play(index: index) else { return }
        selected = nil
        lastMove = shape
        if animatesMoves { lockForAnimation() } else { SoundPlayer.shared.play(shape.isCapture ? .capture : .move) }
        say(.move, "\(ply + 1). \(seatNames[seat]): \(shape.text)")
        record("move", ["ply": ply + 1, "seat": seat, "seatName": seatNames[seat], "move": shape.text, "index": index,
                        "by": seats[seat].label])
        if local, isLAN, lan.isConnected { lan.send(.bgMove(ply: ply, index: index)) }
        if game.isOver { finish() } else {
            if commentaryOn, isNotable(shape) { comment(on: shape, by: seat) }
            scheduleAI()
        }
    }

    private func scheduleAI() {
        guard !game.isOver, case .ai(let level) = currentSeatControl else { return }
        thinking = true
        let g = game, token = generation, pacing = aiPacing
        Task.detached(priority: .userInitiated) {
            let t0 = Date()
            let i = g.aiIndex(level: level)
            let wait = pacing - Date().timeIntervalSince(t0)
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
            await MainActor.run { [weak self] in
                guard let self, token == self.generation else { return }
                self.thinking = false
                guard let i else { return }
                if self.animating { self.pendingAI = (token, i) } else { self.play(i, local: true) }
            }
        }
    }

    private func finish() {
        let w = game.winner
        let human = seats.firstIndex(of: .human)
        SoundPlayer.shared.play(w == nil ? .draw : (w == human || human == nil ? .victory : .defeat))
        say(.system, statusLine)
        let outcome = w == nil ? "draw" : (human == nil ? "win" : (w == human ? "win" : "loss"))
        endRecording(outcome: outcome)
        if commentaryOn { recap() }
    }

    private func isNotable(_ s: MoveShape) -> Bool {
        (s.isCapture && s.path.count >= 3) || (kind == .chineseCheckers && s.path.count >= 4) || game.history.count == 1
            || (s.isCapture && kind.capturesAreRoutine && Int.random(in: 0..<3) == 0)
    }

    // MARK: - Nova

    nonisolated static let persona = """
        You are Nova (she/her), the dry, sardonic commentator of GTNW, Global Thermal Nuclear War, watching a board \
        game on the WOPR. The sides are military forces (BLUE FORCE, RED FORCE, ...). Hard rules: ONE sentence of at \
        most 25 words, use only the facts given, never invent a move or a position, no lists, no markdown, no emoji, \
        no quotation marks. Roast the moves, never the people.
        """

    func facts() -> String {
        let seatsLine = (0..<players).map { "\(seatNames[$0]) (\(seats[$0].label)): \(kind.scoreNoun) \(game.score(of: $0))" }
            .joined(separator: "; ")
        let lead = (0..<players).max { game.evaluate(for: $0) < game.evaluate(for: $1) }.map { seatNames[$0] } ?? "nobody"
        var f = "Game: \(kind.title). Rules: \(kind.blurb) Move \(game.history.count). \(seatsLine). Engine says \(lead) is ahead."
        if let m = lastMove { f += " Last move: \(m.text), \(m.isCapture ? "a capture" : "not a capture")." }
        if let note = game.statusNote { f += " State: \(note)." }
        if game.isOver { f += " Game over: \(statusLine)" } else {
            let caps = shapes.filter(\.isCapture).count
            f += " \(seatNames[game.current]) to move with \(shapes.count) legal moves, \(caps) of them captures."
        }
        return f
    }

    /// The reply must be about this game: plain, short, not an apology, and mention a seat or the game.
    nonisolated static func validate(_ raw: String, names: [String], game: String) throws -> String {
        guard let cleaned = NovaAIText.clean(raw) else { throw NovaAIValidationError("empty reply") }
        let text = NovaAIText.plain(cleaned, max: 400)
        guard text.count >= 8 else { throw NovaAIValidationError("too short") }
        if ChessMentionValidator.boilerplateRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
            throw NovaAIValidationError("error or apology text")
        }
        let lower = text.lowercased()
        let anchors = names.map { $0.lowercased() } + [game.lowercased(), "move", "board", "piece", "disc", "marble", "king", "jump", "hop", "stone", "ship", "fleet",
                                                         "army", "armies", "territor", "seed", "store", "checker", "dice", "roll", "line",
                                                         "box", "mill", "man", "men", "capture", "group", "pass", "theatre", "theater"]
        guard anchors.contains(where: lower.contains) else { throw NovaAIValidationError("doesn't talk about the game") }
        return text
    }

    func askNova() { comment(on: lastMove, by: nil, ask: "Give a quick read of the position and one concrete tip for the side to move.") }

    private func comment(on shape: MoveShape?, by seat: Int?, ask: String = "React to the last move.") {
        guard !novaBusy else { return }
        novaBusy = true
        let token = generation
        let names = seatNames, title = kind.title
        let scripted: String = {
            if let s = shape, let seat {
                return s.isCapture ? "\(names[seat]) takes \(s.text). Somebody's casualty report just got longer." : "\(names[seat]) commits to \(s.text). Bold, in the way silos are bold."
            }
            return "\(names[game.current]) to move. The board is quiet, which in my experience is when people make their worst decisions."
        }()
        let req = NovaAIRequest(prompt: facts() + "\n" + ask, system: Self.persona, temperature: 0.6, maxTokens: 140)
        Task { [weak self] in
            guard let self else { return }
            let r = await self.ai.text(req, validate: { try Self.validate($0, names: names, game: title) }, fallback: { scripted })
            self.novaBusy = false
            guard token == self.generation else { return }
            self.say(.nova, r.value, source: r.source.label)
        }
    }

    private func recap() {
        comment(on: lastMove, by: nil, ask: "The game just ended. Give a one-sentence recap of how it was won or lost.")
    }

    private func say(_ kind: ArcadeFeedItem.Kind, _ text: String, source: String = "") {
        feed.append(ArcadeFeedItem(kind: kind, text: text, source: source))
        if feed.count > 200 { feed.removeFirst(feed.count - 200) }
    }

    // MARK: - Play recording (same outbox and play.sessions table as chess; the variant rides in the events)

    private func beginRecording() {
        sessionID = UUID(); startedAt = Date(); seq = 0
        guard let outbox else { return }
        outbox.enqueue(.start(id: sessionID, startedAt: startedAt, player: seats.contains(.human) ? nil : "AI vs AI"))
        record("start", ["variant": kind.rawValue, "players": players, "seats": seats.map(\.label), "seed": String(game.seed)])
    }

    private func record(_ k: String, _ detail: [String: Any]) {
        guard let outbox else { return }
        var d = detail
        d["variant"] = kind.rawValue
        seq += 1
        let data = PlayReport.json(d)
        outbox.enqueue(.events(id: sessionID, events: [PlayEventRecord(seq: seq, kind: "bg_\(k)", detail: data, ts: Date())],
                               actions: game.history.count))
    }

    private func endRecording(outcome: String) {
        guard let outbox else { return }
        let summary: [String: Any] = ["variant": kind.rawValue, "title": kind.title, "players": players,
                                      "seats": (0..<players).map { ["name": seatNames[$0], "control": seats[$0].label] },
                                      "winner": game.winner.map { seatNames[$0] } ?? NSNull(), "moves": game.history.count,
                                      "scores": (0..<players).map { game.score(of: $0) }, "seed": String(game.seed),
                                      "history": game.history]
        outbox.enqueue(.end(id: sessionID, startedAt: startedAt,
                            end: PlaySessionEnd(outcome: outcome, score: nil, actions: game.history.count, summary: PlayReport.json(summary),
                                                endedAt: Date(), player: seats.contains(.human) ? nil : "AI vs AI")))
    }

    // MARK: - LAN (two players: host is seat 0 unless they pick otherwise)

    func hostLAN(kind: BoardGameKind, hostSeat: Int = 0) throws {
        guard kind.playerOptions.contains(2) else { return }
        let code = String(format: "%06d", Int.random(in: 0...999_999))
        try lan.host(code: code, serviceName: "\(playerName) — \(kind.title)")
        lanCode = code
        self.hostSeat = hostSeat
        var s: [SeatControl] = [.remote, .remote]
        s[hostSeat] = .human
        start(kind, players: 2, seats: s)
        lanStatus = "Hosting \(kind.title). Pairing code \(code) — waiting for an opponent"
        say(.system, lanStatus!)
    }

    func joinLAN(_ endpoint: LANSession.Found?, address: String?, code: String) throws {
        endLAN()
        if let endpoint { try lan.join(endpoint.endpoint, code: code) } else if let address {
            let parts = address.split(separator: ":")
            try lan.join(host: String(parts[0]), port: parts.count > 1 ? UInt16(parts[1]) ?? 0 : 0, code: code)
        }
        lanStatus = "Connecting…"
    }

    func endLAN() {
        if lan.role != nil || lanCode != nil { lan.stop() }
        lanCode = nil
        lanStatus = nil
    }

    private func lanConnected() {
        if lan.role == .guest { lan.send(.bgHello(proto: LANCodec.protocolVersion, name: playerName, kind: kind.rawValue)) }
        lanStatus = "Connected"
    }

    func handleLAN(_ m: LANMessage) {
        switch m {
        case .bgHello(let proto, let name, _):
            guard lan.role == .host else { return }
            guard proto == LANCodec.protocolVersion else { lan.send(.reject(reason: "protocol", ply: 0)); return }
            lan.send(.bgWelcome(kind: kind.rawValue, players: 2, hostSeat: hostSeat, hostName: playerName, moves: game.history, seed: game.seed))
            lanStatus = "Playing \(name) over LAN"
            say(.system, "\(name) joined.")
            scheduleAI()
        case .bgWelcome(let k, let n, let hs, let hostName, let moves, let seed):
            guard lan.role == .guest, let kind = BoardGameKind(rawValue: k), AnyBoardGame.replay(kind, players: n, seed: seed ?? 0, moves) != nil else {
                lan.send(.reject(reason: "bad welcome", ply: 0)); return
            }
            var s: [SeatControl] = [.human, .human]
            s[hs] = .remote
            start(kind, players: n, seats: s, moves: moves, seed: seed ?? 0)
            lanStatus = "Playing \(hostName) over LAN"
            say(.system, "Joined \(hostName)'s \(kind.title). You are \(seatNames[1 - hs]).")
        case .bgMove(let ply, let index):
            if animating { pendingLAN.append(m); return }
            guard isLAN, currentSeatControl == .remote, ply == game.history.count, shapes.indices.contains(index) else {
                lan.send(.reject(reason: "illegal or out-of-turn move", ply: game.history.count)); return
            }
            play(index, local: false)
        case .reject(let reason, _):
            lanStatus = "Rejected: \(reason)"
            say(.system, "LAN: \(reason)")
        case .hello:
            lan.send(.reject(reason: "This Mac is hosting \(kind.title), not chess", ply: 0))
        case .bye:
            lanStatus = "Opponent left"
            say(.system, "Your LAN opponent left the game.")
        default:
            break
        }
    }
}
