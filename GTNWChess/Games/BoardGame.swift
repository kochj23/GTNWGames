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

/// How the generic renderer draws a cell (the board under any piece).
public enum CellStyle: Sendable, Equatable {
    case tile(dark: Bool)          // square tile (checkers, Reversi, Battleship)
    case hole                      // round recess (Connect Four, Chinese checkers)
    case point                     // small dot on a line diagram (Go, Gomoku, Nine Men's Morris, dots of Dots & Boxes)
    case hex                       // hexagon (Hex)
    case slot(horizontal: Bool)    // an edge between dots (Dots & Boxes); an occupied slot draws as a lit bar
    case box                       // the square inside four edges (Dots & Boxes); occupied = filled in the owner's colour
    case pit                       // large bowl (Mancala pits and stores)
    case triangle(up: Bool)        // a long point (backgammon); up = pointing toward smaller y
    case node                      // a round territory pad (Risk-style maps); `lines` draws the borders
    case blank                     // clickable but drawn as nothing (backgammon bar / bear-off tray)
}

/// How pieces are drawn. Counts above 1 (stack) draw as a short pile with a number badge.
public enum PieceStyle: Sendable, Equatable { case disc, flat, sphere, stone, block }

/// Seeded, value-type RNG (SplitMix64) for games with dice or a random setup: the seed is recorded and sent over
/// LAN, so replay (undo, resync) reproduces every roll.
public struct SeededRNG: RandomNumberGenerator, Hashable, Sendable {
    public private(set) var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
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

    // Rendering + UI hooks (all have defaults).
    func cellStyle(_ cell: Cell) -> CellStyle
    var pieceStyle: PieceStyle { get }
    /// Board lines between cell centres (Go grid, Morris lines, map borders).
    var lines: [(Cell, Cell)] { get }
    /// What `viewer` may see in a cell (hidden information: Battleship hides the enemy fleet). nil viewer = everything.
    func occupant(_ cell: Cell, viewer: PlayerIndex?) -> PlayerIndex?
    /// Pieces piled in a cell (backgammon checkers, armies). Default 1 when occupied.
    func stack(_ cell: Cell) -> Int
    /// Small caption under a cell (territory names, pit numbers). Default none.
    func label(_ cell: Cell) -> String?
    /// Per-seat score shown in the UI. Default: pieces on the board.
    func score(of player: PlayerIndex) -> Int
    /// Extra state for the status line ("ROLL 3·5", "REMOVE A PIECE"). Default none.
    var statusNote: String? { get }
    /// A playing card in this cell as `viewer` sees it: "A♠", "10♥", "Q♦", or "??" face down. nil = not a card.
    /// The renderer draws a card (on top of any piece) when non-nil. Default none.
    func card(_ cell: Cell, viewer: PlayerIndex?) -> String?
    /// Which robot a piece is, for 3D models and capture battles: 0 basic (Drone) … 5 leader (Regent), the chess
    /// PieceKind order pawn, knight, bishop, rook, queen, king. Default 0 (a checkers man, a Go stone).
    func rank(_ cell: Cell) -> Int
}

public extension BoardGame {
    func point(_ cell: Cell) -> (x: Double, y: Double) { (Double(cell.col), Double(cell.row)) }
    func marker(_ cell: Cell) -> String? { nil }
    var seatNames: [String] { ["Solar", "Void", "Crimson", "Verdant", "Azure", "Ivory"].prefix(playerCount).map { $0 } }
    func pieces(of p: PlayerIndex) -> Int { layout.cells.filter { occupant($0) == p }.count }
    func cellStyle(_ cell: Cell) -> CellStyle { .tile(dark: (cell.col + cell.row) % 2 == 1) }
    var pieceStyle: PieceStyle { .disc }
    var lines: [(Cell, Cell)] { [] }
    func occupant(_ cell: Cell, viewer: PlayerIndex?) -> PlayerIndex? { occupant(cell) }
    func stack(_ cell: Cell) -> Int { occupant(cell) == nil ? 0 : 1 }
    func label(_ cell: Cell) -> String? { nil }
    func score(of player: PlayerIndex) -> Int { pieces(of: player) }
    var statusNote: String? { nil }
    func card(_ cell: Cell, viewer: PlayerIndex?) -> String? { nil }
    func rank(_ cell: Cell) -> Int { 0 }
}

/// A two-player zero-sum game that can be driven by the built-in alpha-beta AI.
public protocol HeuristicGame: BoardGame {
    /// Static evaluation from `player`'s perspective; larger is better for `player`. Need not handle terminals.
    func evaluate(for player: PlayerIndex) -> Double
    /// A game-specific AI (dice, hidden information, Monte Carlo) as an index into legalMoves(); nil = use the
    /// generic ParanoidAI with BoardGameKind's depth table. Default nil.
    func customAI(level: Int) -> Int?
}

public extension HeuristicGame {
    func customAI(level: Int) -> Int? { nil }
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
        var exact: Set<Int> = []
        var alpha = -Double.infinity
        for (i, m) in moves.enumerated() {
            var child = game
            child.apply(m)
            // With blunder > 0 we need honest scores for every move, so no root cutoff then.
            let window = blunder > 0 ? -Double.infinity : alpha
            let s = search(child, depth: maxDepth - 1, alpha: window, beta: .infinity, root: root)
            // A score at or below the window is only an upper bound (the search was cut short), so it may never
            // tie with the best move: otherwise the random tie-break could pick a losing move on Hard/Nova.
            if s > window || window == -.infinity { exact.insert(i) }
            scored.append((i, s))
            alpha = Swift.max(alpha, s)
        }
        scored.sort { $0.1 > $1.1 }
        if blunder > 0, Double.random(in: 0..<1, using: &rng) < blunder {
            let half = Swift.max(1, scored.count / 2)
            return scored[Int.random(in: 0..<half, using: &rng)].0
        }
        // Ties: random among equal best, so the AI doesn't play the same game every time.
        let top = scored.prefix { $0.1 == scored[0].1 }.filter { exact.contains($0.0) }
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
    func erasedAIIndex(level: Int, depth: Int, blunder: Double) -> Int? {
        if let i = customAI(level: level) { return i }
        return ParanoidAI<Self>(maxDepth: depth, blunder: blunder).bestIndex(self)
    }
    func erasedEvaluate(_ p: PlayerIndex) -> Double { evaluate(for: p) }
}

/// The games the Board Games window offers. Chess keeps its own engine and window.
public enum BoardGameKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case checkers, reversi, connectFour, chineseCheckers, gomoku, hex, dotsAndBoxes, nineMensMorris, mancala,
         backgammon, go, battleship, conquest, blackjack, poker, ticTacToe, hearts, ginRummy, bridge
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .checkers: return "Checkers"
        case .reversi: return "Reversi"
        case .connectFour: return "Connect Four"
        case .chineseCheckers: return "Chinese Checkers"
        case .gomoku: return "Gomoku"
        case .hex: return "Hex"
        case .dotsAndBoxes: return "Dots & Boxes"
        case .nineMensMorris: return "Nine Men's Morris"
        case .mancala: return "Mancala"
        case .backgammon: return "Backgammon"
        case .go: return "Go 9×9"
        case .battleship: return "Battleship"
        case .conquest: return "Global Conquest"
        case .blackjack: return "Black Jack"
        case .poker: return "Poker"
        case .ticTacToe: return "Tic-Tac-Toe"
        case .hearts: return "Hearts"
        case .ginRummy: return "Gin Rummy"
        case .bridge: return "Bridge"
        }
    }

    public var blurb: String {
        switch self {
        case .checkers: return "Diagonal moves, captures are mandatory, chain multi-jumps, reach the far row to crown a king."
        case .reversi: return "Place a disc to outflank a line of the enemy's; everything you trap flips. Most discs wins."
        case .connectFour: return "Drop discs into columns. Four in a row, any direction, wins."
        case .chineseCheckers: return "Race all ten marbles into the opposite point of the star. Step, or chain hops over any marble."
        case .gomoku: return "Place stones on the intersections. Five or more in a row, in any direction, wins."
        case .hex: return "Place a stone on any empty hexagon. BLUE joins top to bottom, RED joins left to right. The board always fills to one winner."
        case .dotsAndBoxes: return "Take turns drawing a line between two dots. Close the fourth side of a box to claim it and move again. Most boxes wins."
        case .nineMensMorris: return "Place your nine men, then slide them along the lines; three in a row (a mill) lets you remove an enemy man. Down to two men, or unable to move, you lose."
        case .mancala: return "Scoop up a pit and sow its seeds one by one counter-clockwise; end in your store to go again, end in your own empty pit to capture the pit opposite. Most seeds in store wins."
        case .backgammon: return "Roll, then move your checkers around the board by the dice; hit lone enemy checkers to send them back, bring all fifteen home, then bear them off first."
        case .go: return "Place stones on the intersections to surround territory; a group with no liberties is captured, and stones plus surrounded points win, with White (RED FORCE) getting 7.5 komi."
        case .battleship: return "Your fleet is hidden on the left ocean, theirs on the right. Take turns firing at a square; sink every enemy ship first."
        case .conquest: return "Reinforce, roll dice to attack neighbouring sectors, then fortify; hold a whole theatre for bonus armies. Conquer every sector to win."
        case .blackjack: return "Bet 10–100, then hit or stand to get closer to 21 than the dealer without going over; double on any two cards, split a pair once, blackjack pays 3:2, and the dealer stands on soft 17. Finish ten hands above 1,000 chips to win."
        case .poker: return "Texas Hold'em: two hidden cards each and five shared on the table. Bet, call, raise or fold through four rounds, and the best five-card hand takes the pot. Blinds rise every 10 hands; the last player with chips wins."
        case .ticTacToe: return "Take turns marking a square on the 3×3 grid; three in a row, across, down or diagonally, wins. A full board is a draw. (Try Nova against Nova.)"
        case .hearts: return "Pass three cards, then follow suit and try to duck tricks: each heart is a point and the Q♠ is 13 — unless you take them all and shoot the moon. When someone reaches 100, the LOWEST score wins."
        case .ginRummy: return "Draw from the stock or the discard pile, then discard; build sets and runs, and knock when your unmatched deadwood is 10 or less (0 is gin, +25). The lower deadwood scores the difference; first to 100 wins."
        case .bridge: return "Bid with your partner across the table (BLUE + AMBER vs RED + GREEN) for a contract, then the declarer plays both hands — dummy face up — to make the tricks promised. Four Chicago deals; the partnership with more points wins."
        }
    }

    /// Evaluation magnitude that means "clearly winning" (drives the DEFCON chip).
    public var defconScale: Double {
        switch self {
        case .checkers: return 4
        case .reversi: return 40
        case .connectFour: return 60
        case .chineseCheckers: return 30
        case .gomoku: return 300
        case .hex: return 30
        case .dotsAndBoxes: return 5
        case .nineMensMorris: return 200
        case .mancala: return 8
        case .backgammon: return 60
        case .go: return 30          // komi alone is 7.5: the gauge must not open at DEFCON 1
        case .battleship: return 8
        case .conquest: return 10
        case .blackjack: return 200
        case .poker: return 500
        case .ticTacToe: return 3
        case .hearts: return 30
        case .ginRummy: return 50
        case .bridge: return 400
        }
    }

    /// What `score(of:)` counts, for the UI and Nova.
    public var scoreNoun: String {
        switch self {
        case .checkers, .chineseCheckers: return "pieces"
        case .reversi, .connectFour: return "discs"
        case .gomoku, .hex: return "stones"
        case .dotsAndBoxes: return "boxes"
        case .nineMensMorris: return "men"
        case .mancala: return "seeds in store"
        case .backgammon: return "borne off"
        case .go: return "points"
        case .battleship: return "ships sunk"
        case .conquest: return "sectors"
        case .blackjack, .poker: return "chips"
        case .ticTacToe: return "marks"
        case .hearts: return "points (low wins)"
        case .ginRummy, .bridge: return "points"
        }
    }

    /// Captures happen every few moves (wargames, Go): Nova comments on only some of them.
    public var capturesAreRoutine: Bool { [.go, .backgammon, .battleship, .conquest, .dotsAndBoxes, .mancala, .poker, .blackjack].contains(self) }

    /// Seat counts this game supports.
    public var playerOptions: [Int] {
        switch self {
        case .chineseCheckers: return [2, 3, 4, 6]
        case .conquest: return [2, 3, 4]
        case .poker: return [2, 3, 4, 5, 6]
        case .hearts, .bridge: return [4]
        default: return [2]
        }
    }

    /// `seed` drives dice and random setups (recorded, and sent over LAN); deterministic games ignore it.
    public func make(players: Int = 2, seed: UInt64 = 0) -> AnyBoardGame {
        var g = makeBase(players: players, seed: seed)
        g.seed = seed
        return g
    }

    private func makeBase(players: Int, seed: UInt64) -> AnyBoardGame {
        switch self {
        case .checkers: return AnyBoardGame(Checkers(), kind: self)
        case .reversi: return AnyBoardGame(Reversi(), kind: self)
        case .connectFour: return AnyBoardGame(ConnectFour(), kind: self)
        case .chineseCheckers: return AnyBoardGame(ChineseCheckers(players: playerOptions.contains(players) ? players : 2), kind: self)
        case .gomoku: return AnyBoardGame(Gomoku(), kind: self)
        case .hex: return AnyBoardGame(Hex(), kind: self)
        case .dotsAndBoxes: return AnyBoardGame(DotsAndBoxes(), kind: self)
        case .nineMensMorris: return AnyBoardGame(NineMensMorris(), kind: self)
        case .mancala: return AnyBoardGame(Mancala(), kind: self)
        case .backgammon: return AnyBoardGame(Backgammon(seed: seed), kind: self)
        case .go: return AnyBoardGame(Go(), kind: self)
        case .battleship: return AnyBoardGame(Battleship(seed: seed), kind: self)
        case .conquest: return AnyBoardGame(Conquest(players: playerOptions.contains(players) ? players : 2, seed: seed), kind: self)
        case .blackjack: return AnyBoardGame(Blackjack(seed: seed), kind: self)
        case .poker: return AnyBoardGame(Poker(players: playerOptions.contains(players) ? players : 2, seed: seed), kind: self)
        case .ticTacToe: return AnyBoardGame(TicTacToe(), kind: self)
        case .hearts: return AnyBoardGame(Hearts(seed: seed), kind: self)
        case .ginRummy: return AnyBoardGame(GinRummy(seed: seed), kind: self)
        case .bridge: return AnyBoardGame(Bridge(seed: seed), kind: self)
        }
    }

    /// Search depth + blunder rate per difficulty (0 Easy ... 3 Nova). Sized from the swiftc benchmark in tools/games-harness.
    public func ai(level: Int, players: Int) -> (depth: Int, blunder: Double) {
        let l = Swift.min(3, Swift.max(0, level))
        let blunder = [0.4, 0.12, 0.0, 0.0][l]
        switch self {
        case .connectFour: return ([2, 4, 7, 8][l], blunder)
        // ponytail: depth 6 had a 5-10 s tail in busy midgames (no move ordering); 5 tops out ~0.35 s. Iterative
        // deepening with a time budget would buy the extra ply back if Nova-level Reversi ever feels soft.
        case .reversi: return ([1, 3, 4, 5][l], blunder)
        case .checkers: return ([2, 4, 7, 8][l], blunder)
        case .chineseCheckers: return (players == 2 ? [1, 2, 3, 3][l] : [1, 1, 2, 3][l], blunder)
        case .nineMensMorris: return ([2, 3, 5, 6][l], blunder)
        case .mancala: return ([2, 5, 9, 12][l], blunder)
        // Custom AIs (customAI(level:)) ignore the depth.
        case .gomoku, .hex, .dotsAndBoxes, .backgammon, .go, .battleship, .conquest, .blackjack, .poker, .ticTacToe,
             .hearts, .ginRummy, .bridge:
            return (1, blunder)
        }
    }
}

/// Any game, driven by move INDEX into legalMoves() (deterministic per position, so it is also the LAN wire format).
public struct AnyBoardGame: Sendable {
    public private(set) var base: any HeuristicGame
    public let kind: BoardGameKind
    public private(set) var history: [Int] = []
    public fileprivate(set) var seed: UInt64 = 0

    public init<G: HeuristicGame>(_ g: G, kind: BoardGameKind) { base = g; self.kind = kind }

    public var name: String { base.name }
    public var playerCount: Int { base.playerCount }
    public var current: PlayerIndex { base.current }
    public var isOver: Bool { base.isOver }
    public var winner: PlayerIndex? { base.winner }
    public var layout: BoardLayout { base.layout }
    public var seatNames: [String] { base.seatNames }
    public func occupant(_ c: Cell) -> PlayerIndex? { base.occupant(c) }
    public func occupant(_ c: Cell, viewer: PlayerIndex?) -> PlayerIndex? { base.occupant(c, viewer: viewer) }
    public func cellStyle(_ c: Cell) -> CellStyle { base.cellStyle(c) }
    public var pieceStyle: PieceStyle { base.pieceStyle }
    public var lines: [(Cell, Cell)] { base.lines }
    public func stack(_ c: Cell) -> Int { base.stack(c) }
    public func label(_ c: Cell) -> String? { base.label(c) }
    public func score(of p: PlayerIndex) -> Int { base.score(of: p) }
    public var statusNote: String? { base.statusNote }
    public func card(_ c: Cell, viewer: PlayerIndex?) -> String? { base.card(c, viewer: viewer) }
    public func rank(_ c: Cell) -> Int { base.rank(c) }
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
        return base.erasedAIIndex(level: level, depth: p.depth, blunder: p.blunder)
    }

    /// Rebuild from a start + move indices (undo, LAN resync, resume). Nil if any index is illegal.
    public static func replay(_ kind: BoardGameKind, players: Int, seed: UInt64 = 0, _ moves: [Int]) -> AnyBoardGame? {
        var g = kind.make(players: players, seed: seed)
        for i in moves { guard g.play(index: i) else { return nil } }
        return g
    }
}
