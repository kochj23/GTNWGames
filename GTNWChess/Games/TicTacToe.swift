//
//  TicTacToe.swift
//  GTNW Chess — Tic-Tac-Toe on the BoardGame core: 3x3, three in a row wins, a full board is a draw.
//  Perfect play from either side always draws: `allDraws()` proves it for the "only winning move" ending.
//

import Foundation

public struct TicTacToe: HeuristicGame {
    /// A move is the square index row * 3 + col (row 0 = top).
    public typealias Move = Int

    static let lines: [[Int]] = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]]

    private var board: [Int8]     // 0 empty, else player + 1
    public private(set) var current: PlayerIndex = 0
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?

    public var name: String { "Tic-Tac-Toe" }
    public var playerCount: Int { 2 }
    public var layout: BoardLayout { BoardLayout(cols: 3, rows: 3) }
    public var pieceStyle: PieceStyle { .block }

    public init() { board = Array(repeating: 0, count: 9) }

    /// Test setup: a board of 9 entries (-1 empty, 0 / 1 a seat), with `current` to move.
    init(board b: [Int], current: PlayerIndex) {
        board = b.map { Int8($0 + 1) }
        self.current = current
        settle()
    }

    private mutating func settle() {
        for l in Self.lines where board[l[0]] != 0 && board[l[0]] == board[l[1]] && board[l[1]] == board[l[2]] {
            isOver = true; winner = Int(board[l[0]]) - 1; return
        }
        if !board.contains(0) { isOver = true }
    }

    public func occupant(_ c: Cell) -> PlayerIndex? {
        guard (0..<3).contains(c.col), (0..<3).contains(c.row) else { return nil }
        let v = board[c.row * 3 + c.col]
        return v == 0 ? nil : Int(v) - 1
    }

    public func legalMoves() -> [Move] { isOver ? [] : (0..<9).filter { board[$0] == 0 } }

    public mutating func apply(_ move: Move) {
        guard !isOver, (0..<9).contains(move), board[move] == 0 else { return }
        board[move] = Int8(current + 1)
        settle()
        current = 1 - current
    }

    public func shape(of move: Move) -> MoveShape {
        MoveShape(path: [Cell(move % 3, move / 3)], text: "\(["a", "b", "c"][move % 3])\(3 - move / 3)")
    }

    /// X for seat 0, O for seat 1.
    public func marker(_ c: Cell) -> String? { occupant(c).map { $0 == 0 ? "X" : "O" } }
    public func cellStyle(_ c: Cell) -> CellStyle { .tile(dark: (c.col + c.row) % 2 == 1) }

    /// Open lines (no enemy mark) weighted by how many of our marks they hold, minus the enemy's. A win is ±10;
    /// ±3 is clearly winning (a fork).
    public func evaluate(for player: PlayerIndex) -> Double {
        if isOver { return winner == nil ? 0 : (winner == player ? 10 : -10) }
        let me = Int8(player + 1)
        var s = 0.0
        for l in Self.lines {
            let mine = l.filter { board[$0] == me }.count, theirs = l.filter { board[$0] != 0 && board[$0] != me }.count
            if theirs == 0 && mine > 0 { s += mine == 2 ? 1.5 : 0.3 }
            if mine == 0 && theirs > 0 { s -= theirs == 2 ? 1.5 : 0.3 }
        }
        return s
    }

    // MARK: AI

    /// Exact game value for the side to move: +1 win, 0 draw, -1 loss (full-depth negamax; 9! leaves at most).
    static func value(_ g: TicTacToe) -> Int {
        if g.isOver { return g.winner == nil ? 0 : -1 }   // the side that just moved made the line
        var best = -2
        for m in g.legalMoves() {
            var c = g; c.apply(m)
            best = max(best, -value(c))
            if best == 1 { break }
        }
        return best
    }

    /// Indices of the moves that win now / stop the opponent's immediate win.
    private func immediate(for p: PlayerIndex) -> [Int] {
        let moves = legalMoves()
        return moves.indices.filter { i in
            var c = self; c.board[moves[i]] = Int8(p + 1); c.settle(); return c.winner == p
        }
    }

    func decide<R: RandomNumberGenerator>(level: Int, using rng: inout R) -> Int? {
        let moves = legalMoves()
        guard !moves.isEmpty else { return nil }
        if level <= 0 { return Int.random(in: 0..<moves.count, using: &rng) }
        if let w = immediate(for: current).randomElement(using: &rng) { return w }
        if level == 1 {
            if let b = immediate(for: 1 - current).randomElement(using: &rng) { return b }
            return Int.random(in: 0..<moves.count, using: &rng)
        }
        // Perfect: any move with the best exact value (level 2); Nova also prefers the one that sets the most
        // traps (static eval) among those.
        var scored: [(i: Int, v: Int, e: Double)] = []
        for (i, m) in moves.enumerated() {
            var c = self; c.apply(m)
            scored.append((i, -Self.value(c), c.evaluate(for: current)))
        }
        let topV = scored.map(\.v).max()!
        var best = scored.filter { $0.v == topV }
        if level >= 3 { let topE = best.map(\.e).max()!; best = best.filter { $0.e == topE } }
        return best.randomElement(using: &rng)!.i
    }

    public func customAI(level: Int) -> Int? {
        var sys = SystemRandomNumberGenerator()
        return decide(level: level, using: &sys)
    }

    /// Perfect play by both sides from each of the nine openings: true when every line is a draw
    /// ("the only winning move is not to play").
    public static func allDraws() -> Bool {
        (0..<9).allSatisfy { first in
            var g = TicTacToe(); g.apply(first)
            guard value(g) == 0 else { return false }
            while !g.isOver {   // play it out with perfect replies (first best move, deterministic)
                let ms = g.legalMoves()
                let i = ms.indices.max { a, b in
                    var x = g; x.apply(ms[a]); var y = g; y.apply(ms[b])
                    return -value(x) < -value(y)
                }!
                g.apply(ms[i])
            }
            return g.winner == nil
        }
    }
}
