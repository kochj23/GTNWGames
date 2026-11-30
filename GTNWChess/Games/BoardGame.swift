//
//  BoardGame.swift
//  GTNW Chess — game-agnostic core for the multi-game expansion (checkers, Reversi, Connect Four, Chinese checkers).
//
//  Chess keeps its own specialised engine (Position/Game). NEW games implement BoardGame so they share one
//  renderer, AI harness, LAN layer, recorder and Nova commentary without the 8x8/two-side chess model.
//

import Foundation

/// 0-based player. Two-player games use 0 (Solar) and 1 (Void), matching chess's white/black faction skin.
public typealias PlayerIndex = Int

/// A board cell. Grid games use (col,row); irregular boards (Chinese checkers) still map to a (col,row) index.
public struct Cell: Hashable, Codable, Sendable {
    public var col: Int
    public var row: Int
    public init(_ col: Int, _ row: Int) { self.col = col; self.row = row }
}

/// Geometry a generic renderer can draw: logical size plus the concrete set of playable cells.
public struct BoardLayout: Sendable {
    public var cols: Int
    public var rows: Int
    public var cells: [Cell]
    public init(cols: Int, rows: Int, cells: [Cell]? = nil) {
        self.cols = cols
        self.rows = rows
        self.cells = cells ?? (0..<rows).flatMap { r in (0..<cols).map { Cell($0, r) } }
    }
}

/// How a move looks to the UI: the cells it touches and its notation.
/// path.count == 1 is a placement (Reversi, Connect Four): clicking any `hot` cell plays it.
/// path.count >= 2 is from -> ... -> to (checkers, Chinese checkers): click the first cell, then the last.
public struct MoveShape: Hashable, Sendable {
    public var path: [Cell]
    public var hot: [Cell]
    public var text: String
    public var isCapture: Bool
    public init(path: [Cell], hot: [Cell]? = nil, text: String, isCapture: Bool = false) {
        self.path = path; self.hot = hot ?? (path.count == 1 ? path : []); self.text = text; self.isCapture = isCapture
    }
}

/// A playable board game: enough for a generic UI to render it and drive turns, and for the AI to search it.
public protocol BoardGame: Sendable {
    associatedtype Move: Hashable & Sendable
    var name: String { get }
    var playerCount: Int { get }
    var current: PlayerIndex { get }
    var isOver: Bool { get }
    /// Valid only when isOver; nil together with isOver means a draw.
    var winner: PlayerIndex? { get }
    var layout: BoardLayout { get }
    /// Occupant of a cell, or nil if empty.
    func occupant(_ cell: Cell) -> PlayerIndex?
    func legalMoves() -> [Move]
    /// Precondition: move is legal. Advances the game (and `current`) and may set isOver/winner.
    mutating func apply(_ move: Move)
    /// UI description of a legal move.
    func shape(of move: Move) -> MoveShape
    /// Where a cell sits on the table, in cell units, y growing toward seat 0 (the bottom). Default: the grid.
    func point(_ cell: Cell) -> (x: Double, y: Double)
    /// A badge on the piece in a cell (checkers king = "K"). Default: none.
    func marker(_ cell: Cell) -> String?
    /// Display name per seat. Default: Solar / Void.
    var seatNames: [String] { get }
}

public extension BoardGame {
    func point(_ cell: Cell) -> (x: Double, y: Double) { (Double(cell.col), Double(cell.row)) }
    func marker(_ cell: Cell) -> String? { nil }
    var seatNames: [String] { ["Solar", "Void", "Crimson", "Verdant", "Azure", "Ivory"].prefix(playerCount).map { $0 } }
    func pieces(of p: PlayerIndex) -> Int { layout.cells.filter { occupant($0) == p }.count }
}

/// A two-player zero-sum game that can be driven by the built-in alpha-beta AI.
public protocol HeuristicGame: BoardGame {
    /// Static evaluation from `player`'s perspective; larger is better for `player`. Need not handle terminals.
    func evaluate(for player: PlayerIndex) -> Double
}

/// Depth-limited negamax with alpha-beta pruning over any value-type HeuristicGame (two players).
public struct AlphaBetaAI<G: HeuristicGame> {
    public var maxDepth: Int
    public init(maxDepth: Int) { self.maxDepth = max(1, maxDepth) }

    private let win = 1_000_000.0

    /// Best move for the player to move, or nil if there are none.
    public func bestMove(_ game: G) -> G.Move? {
        var best: G.Move?
        var alpha = -Double.infinity
        let beta = Double.infinity
        var bestScore = -Double.infinity
        for m in game.legalMoves() {
            var child = game
            child.apply(m)
            let score = -negamax(child, depth: maxDepth - 1, alpha: -beta, beta: -alpha)
            if score > bestScore { bestScore = score; best = m }
            alpha = Swift.max(alpha, score)
        }
        return best
    }

    private func negamax(_ g: G, depth: Int, alpha: Double, beta: Double) -> Double {
        if g.isOver {
            if let w = g.winner {
                // Perspective is the player to move at this (terminal) node. +depth prefers quicker wins.
                return w == g.current ? win + Double(depth) : -(win + Double(depth))
            }
            return 0   // draw
        }
        if depth <= 0 { return g.evaluate(for: g.current) }
        var a = alpha
        var value = -Double.infinity
        for m in g.legalMoves() {
            var child = g
            child.apply(m)
            value = Swift.max(value, -negamax(child, depth: depth - 1, alpha: -beta, beta: -a))
            a = Swift.max(a, value)
            if a >= beta { break }
        }
        return value
    }
}

/// Paranoid search: the root player maximises, EVERY other player is assumed to minimise the root's score.
/// For two players this is plain minimax/alpha-beta; for 3-6 (Chinese checkers) it is the standard cheap
/// multi-player search (Sturtevant & Korf). Alpha-beta stays valid because the game collapses to two coalitions.
/// ponytail: no move ordering or transposition table; depths in BoardGameKind are sized so Hard answers in ~1-2 s.
public struct ParanoidAI<G: HeuristicGame> {
    public var maxDepth: Int
    /// 0...1: chance of picking a random move from the better half instead of the best (Easy/Medium feel human).
    public var blunder: Double
    public init(maxDepth: Int, blunder: Double = 0) { self.maxDepth = max(1, maxDepth); self.blunder = blunder }

    private let win = 1_000_000.0

    /// Index into `game.legalMoves()` of the chosen move, or nil if there are none.
    public func bestIndex<R: RandomNumberGenerator>(_ game: G, using rng: inout R) -> Int? {
        let moves = game.legalMoves()
        guard !moves.isEmpty else { return nil }
        if moves.count == 1 { return 0 }
        let root = game.current
        var scored: [(Int, Double)] = []
        var alpha = -Double.infinity
        for (i, m) in moves.enumerated() {
            var child = game
            child.apply(m)
            // With blunder > 0 we need honest scores for every move, so no root cutoff then.
            let s = search(child, depth: maxDepth - 1, alpha: blunder > 0 ? -Double.infinity : alpha, beta: .infinity, root: root)
            scored.append((i, s))
            alpha = Swift.max(alpha, s)
        }
        scored.sort { $0.1 > $1.1 }
        if blunder > 0, Double.random(in: 0..<1, using: &rng) < blunder {
            let half = Swift.max(1, scored.count / 2)
            return scored[Int.random(in: 0..<half, using: &rng)].0
        }
        // Ties: random among equal best, so the AI doesn't play the same game every time.
        let top = scored.prefix { $0.1 == scored[0].1 }
        return top.randomElement(using: &rng)!.0
    }

    public func bestIndex(_ game: G) -> Int? {
        var g = SystemRandomNumberGenerator()
        return bestIndex(game, using: &g)
    }

    public func bestMove(_ game: G) -> G.Move? { bestIndex(game).map { game.legalMoves()[$0] } }

    private func search(_ g: G, depth: Int, alpha: Double, beta: Double, root: PlayerIndex) -> Double {
        if g.isOver {
            guard let w = g.winner else { return 0 }
            return w == root ? win + Double(depth) : -(win + Double(depth))
        }
        if depth <= 0 { return g.evaluate(for: root) }
        var a = alpha, b = beta
        let maximise = g.current == root
        var value = maximise ? -Double.infinity : Double.infinity
        for m in g.legalMoves() {
            var child = g
            child.apply(m)
            let s = search(child, depth: depth - 1, alpha: a, beta: b, root: root)
            if maximise { value = Swift.max(value, s); a = Swift.max(a, value) } else { value = Swift.min(value, s); b = Swift.min(b, value) }
            if a >= b { break }
        }
        return value
    }
}

// MARK: - Type erasure (one UI / AI / LAN / recorder path for every game)

public extension HeuristicGame {
    func shapes() -> [MoveShape] { legalMoves().map(shape(of:)) }
    func erasedApplying(_ index: Int) -> any HeuristicGame {
        var c = self
        c.apply(legalMoves()[index])
        return c
    }
    func erasedAIIndex(depth: Int, blunder: Double) -> Int? { ParanoidAI<Self>(maxDepth: depth, blunder: blunder).bestIndex(self) }
    func erasedEvaluate(_ p: PlayerIndex) -> Double { evaluate(for: p) }
}

/// The games the Board Games window offers. Chess keeps its own engine and window.
public enum BoardGameKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case checkers, reversi, connectFour, chineseCheckers
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .checkers: return "Checkers"
        case .reversi: return "Reversi"
        case .connectFour: return "Connect Four"
        case .chineseCheckers: return "Chinese Checkers"
        }
    }

    public var blurb: String {
        switch self {
        case .checkers: return "Diagonal moves, captures are mandatory, chain multi-jumps, reach the far row to crown a king."
        case .reversi: return "Place a disc to outflank a line of the enemy's; everything you trap flips. Most discs wins."
        case .connectFour: return "Drop discs into columns. Four in a row, any direction, wins."
        case .chineseCheckers: return "Race all ten marbles into the opposite point of the star. Step, or chain hops over any marble."
        }
    }

    /// Seat counts this game supports.
    public var playerOptions: [Int] { self == .chineseCheckers ? [2, 3, 4, 6] : [2] }

    public func make(players: Int = 2) -> AnyBoardGame {
        switch self {
        case .checkers: return AnyBoardGame(Checkers(), kind: self)
        case .reversi: return AnyBoardGame(Reversi(), kind: self)
        case .connectFour: return AnyBoardGame(ConnectFour(), kind: self)
        case .chineseCheckers: return AnyBoardGame(ChineseCheckers(players: playerOptions.contains(players) ? players : 2), kind: self)
        }
    }

    /// Search depth + blunder rate per difficulty (0 Easy ... 3 Nova). Sized from the swiftc benchmark in tools/games-harness.
    public func ai(level: Int, players: Int) -> (depth: Int, blunder: Double) {
        let l = Swift.min(3, Swift.max(0, level))
        let blunder = [0.4, 0.12, 0.0, 0.0][l]
        switch self {
        case .connectFour: return ([2, 4, 7, 8][l], blunder)
        case .reversi: return ([1, 3, 5, 6][l], blunder)
        case .checkers: return ([2, 4, 7, 8][l], blunder)
        case .chineseCheckers: return (players == 2 ? [1, 2, 3, 3][l] : [1, 1, 2, 3][l], blunder)
        }
    }
}

/// Any game, driven by move INDEX into legalMoves() (deterministic per position, so it is also the LAN wire format).
public struct AnyBoardGame: Sendable {
    public private(set) var base: any HeuristicGame
    public let kind: BoardGameKind
    public private(set) var history: [Int] = []

    public init<G: HeuristicGame>(_ g: G, kind: BoardGameKind) { base = g; self.kind = kind }

    public var name: String { base.name }
    public var playerCount: Int { base.playerCount }
    public var current: PlayerIndex { base.current }
    public var isOver: Bool { base.isOver }
    public var winner: PlayerIndex? { base.winner }
    public var layout: BoardLayout { base.layout }
    public var seatNames: [String] { base.seatNames }
    public func occupant(_ c: Cell) -> PlayerIndex? { base.occupant(c) }
    public func point(_ c: Cell) -> (x: Double, y: Double) { base.point(c) }
    public func marker(_ c: Cell) -> String? { base.marker(c) }
    public func pieces(of p: PlayerIndex) -> Int { base.pieces(of: p) }
    public func shapes() -> [MoveShape] { base.shapes() }
    public func evaluate(for p: PlayerIndex) -> Double { base.erasedEvaluate(p) }

    /// Plays legal move #index. False (and no change) if out of range: the one validity check for clicks, AI and LAN.
    @discardableResult
    public mutating func play(index: Int) -> Bool {
        guard !isOver, index >= 0, index < base.shapes().count else { return false }
        base = base.erasedApplying(index)
        history.append(index)
        return true
    }

    public func aiIndex(level: Int) -> Int? {
        let p = kind.ai(level: level, players: playerCount)
        return base.erasedAIIndex(depth: p.depth, blunder: p.blunder)
    }

    /// Rebuild from a start + move indices (undo, LAN resync, resume). Nil if any index is illegal.
    public static func replay(_ kind: BoardGameKind, players: Int, _ moves: [Int]) -> AnyBoardGame? {
        var g = kind.make(players: players)
        for i in moves { guard g.play(index: i) else { return nil } }
        return g
    }
}
