//
//  Gomoku.swift
//  GTNW Chess — Gomoku (freestyle five-in-a-row) on the BoardGame core: 15x15 intersections, five OR MORE in a
//  row in any direction wins, a full board is a draw.
//
//  AI: alpha-beta is useless at ~200 moves per ply, so customAI scores candidate cells near the stones by threat
//  patterns (five > block five > open four / double threat > block those > open three ...). Nova adds a narrow
//  negamax over the best few candidates.
//

import Foundation

public struct Gomoku: HeuristicGame {
    public static let size = 15
    public typealias Move = Int   // row * 15 + col

    private var board: [Int8]     // 0 empty, else player + 1
    private var stones = 0
    public private(set) var current: PlayerIndex = 0
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?

    public var name: String { "Gomoku" }
    public var playerCount: Int { 2 }
    public var layout: BoardLayout { BoardLayout(cols: Self.size, rows: Self.size) }

    public init() { board = Array(repeating: 0, count: Self.size * Self.size) }

    /// Test/scenario setup: exactly these stones, `current` to move. No win check.
    public init(stones: [Cell: PlayerIndex], current: PlayerIndex) {
        self.init()
        for (c, p) in stones { board[c.row * Self.size + c.col] = Int8(p + 1) }
        self.stones = stones.count
        self.current = current
    }

    public func occupant(_ c: Cell) -> PlayerIndex? {
        guard (0..<Self.size).contains(c.col), (0..<Self.size).contains(c.row) else { return nil }
        let v = board[c.row * Self.size + c.col]
        return v == 0 ? nil : Int(v) - 1
    }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        return board.indices.filter { board[$0] == 0 }
    }

    public mutating func apply(_ move: Move) {
        guard !isOver, board.indices.contains(move), board[move] == 0 else { return }
        board[move] = Int8(current + 1)
        stones += 1
        if Self.longestRun(board, move) >= 5 { winner = current; isOver = true }
        else if stones == board.count { isOver = true }
        current = 1 - current
    }

    static let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]

    /// Longest line of the stone at `i` through `i`.
    static func longestRun(_ b: [Int8], _ i: Int) -> Int {
        let me = b[i], c0 = i % size, r0 = i / size
        var best = 0
        for (dc, dr) in dirs {
            var n = 1
            for s in [1, -1] {
                var c = c0 + dc * s, r = r0 + dr * s
                while c >= 0, c < size, r >= 0, r < size, b[r * size + c] == me { n += 1; c += dc * s; r += dr * s }
            }
            best = Swift.max(best, n)
        }
        return best
    }

    // MARK: - Threat patterns

    /// 0 empty, 1 `me`, 2 blocked (opponent stone or off the board).
    @inline(__always) static func code(_ b: [Int8], _ c: Int, _ r: Int, _ me: Int8) -> UInt32 {
        guard c >= 0, c < size, r >= 0, r < size else { return 2 }
        let v = b[r * size + c]
        return v == 0 ? 0 : (v == me ? 1 : 2)
    }

    /// Pattern rank if `me` plays the empty cell (c,r), along one direction:
    /// 7 five, 6 open four, 5 four, 4 open three, 3 three, 2 open two, 1 two, 0 nothing.
    static func rank(_ b: [Int8], _ c: Int, _ r: Int, _ dc: Int, _ dr: Int, _ me: Int8) -> Int {
        var line: UInt32 = 0   // 11 cells, offsets -5...+5, 2 bits each; the centre is the new stone
        for k in 0..<11 {
            let x: UInt32 = k == 5 ? 1 : code(b, c + dc * (k - 5), r + dr * (k - 5), me)
            line |= x << UInt32(2 * k)
        }
        @inline(__always) func at(_ k: Int) -> UInt32 { (line >> UInt32(2 * k)) & 3 }
        var run = 1, k = 4
        while k >= 0, at(k) == 1 { run += 1; k -= 1 }
        k = 6
        while k <= 10, at(k) == 1 { run += 1; k += 1 }
        if run >= 5 { return 7 }
        var openFour = false, openThree = false, openTwo = false
        for s in 1...4 where at(s - 1) == 0 && at(s + 4) == 0 {   // 6-window s-1...s+4, centre in the inner four
            var mine = 0, blocked = false
            for j in s...(s + 3) { let v = at(j); if v == 1 { mine += 1 } else if v == 2 { blocked = true } }
            if blocked { continue }
            if mine == 4 { openFour = true } else if mine == 3 { openThree = true } else if mine == 2 { openTwo = true }
        }
        if openFour { return 6 }
        var best5 = 0
        for s in 1...5 {                                          // 5-window s...s+4 containing the centre
            var mine = 0, blocked = false
            for j in s...(s + 4) { let v = at(j); if v == 1 { mine += 1 } else if v == 2 { blocked = true } }
            if !blocked { best5 = Swift.max(best5, mine) }
        }
        if best5 == 4 { return 5 }
        if openThree { return 4 }
        if best5 == 3 { return 3 }
        if openTwo { return 2 }
        return best5 == 2 ? 1 : 0
    }

    static let five = 100_000_000, winningThreat = 1_000_000

    /// How good the empty cell i is for `player` to occupy (attack value).
    static func threat(_ b: [Int8], _ i: Int, _ player: PlayerIndex) -> Int {
        let me = Int8(player + 1), c = i % size, r = i / size
        var n = [0, 0, 0, 0, 0, 0, 0, 0]
        for (dc, dr) in dirs { n[rank(b, c, r, dc, dr, me)] += 1 }
        if n[7] > 0 { return five }
        var s = n[5] * 10_000 + n[4] * 5_000 + n[3] * 500 + n[2] * 300 + n[1] * 50
        if n[6] > 0 || n[5] >= 2 || (n[5] >= 1 && n[4] >= 1) { s += winningThreat }
        else if n[4] >= 2 { s += 100_000 }
        return s
    }

    /// Empty cells within two of a stone (the centre on an empty board).
    func candidates() -> [Int] {
        let n = Self.size
        guard stones > 0 else { return [(n / 2) * n + n / 2] }
        var near = [Bool](repeating: false, count: board.count)
        for i in board.indices where board[i] != 0 {
            let c = i % n, r = i / n
            for dr in -2...2 { for dc in -2...2 {
                let cc = c + dc, rr = r + dr
                if cc >= 0, cc < n, rr >= 0, rr < n { near[rr * n + cc] = true }
            }}
        }
        return board.indices.filter { near[$0] && board[$0] == 0 }
    }

    /// Candidates with their move score (attack + 0.9 x the opponent's value of the same cell), best first.
    func ranked() -> [(move: Int, score: Int)] {
        let mid = Self.size / 2
        return candidates().map { i in
            let centre = 14 - abs(i % Self.size - mid) - abs(i / Self.size - mid)
            return (i, Self.threat(board, i, current) + Self.threat(board, i, 1 - current) * 9 / 10 + centre)
        }.sorted { $0.score > $1.score }
    }

    /// Window balance plus who-moves-next: the side to move with a four completes it; a side facing two separate
    /// four-holes cannot block both. ±100_000 = forced win; ±300 or so = clearly ahead.
    public func evaluate(for player: PlayerIndex) -> Double {
        let n = Self.size, w = [0, 1, 8, 50, 400, 0]
        var score = [0, 0]
        var fourHoles: [[Int]] = [[], []]
        for (dc, dr) in Self.dirs {
            for r in 0..<n { for c in 0..<n {
                let ec = c + dc * 4, er = r + dr * 4
                guard ec >= 0, ec < n, er >= 0, er < n else { continue }
                var cnt = [0, 0, 0], hole = -1
                for k in 0..<5 {
                    let i = (r + dr * k) * n + c + dc * k
                    let v = Int(board[i]); cnt[v] += 1
                    if v == 0 { hole = i }
                }
                if cnt[1] > 0 && cnt[2] > 0 { continue }
                if cnt[1] > 0 { score[0] += w[cnt[1]]; if cnt[1] == 4 { fourHoles[0].append(hole) } }
                if cnt[2] > 0 { score[1] += w[cnt[2]]; if cnt[2] == 4 { fourHoles[1].append(hole) } }
            }}
        }
        let mover = current, other = 1 - current
        var v: Double
        if !fourHoles[mover].isEmpty { v = 100_000 }
        else if Set(fourHoles[other]).count >= 2 { v = -100_000 }
        else { v = Double(score[mover] - score[other]) + 20 }   // + tempo
        return player == mover ? v : -v
    }

    // MARK: - AI

    public func customAI(level: Int) -> Int? {
        guard !isOver else { return nil }
        let r = ranked()
        guard !r.isEmpty else { return nil }
        var rng = SystemRandomNumberGenerator()
        let move: Int
        switch level {
        case ...0:
            move = r.prefix(6).randomElement(using: &rng)!.move
        case 1:
            move = (r[0].score >= Self.winningThreat || Double.random(in: 0..<1, using: &rng) < 0.6)
                ? r[0].move : r.prefix(3).randomElement(using: &rng)!.move
        case 2:
            move = r.prefix { $0.score == r[0].score }.randomElement(using: &rng)!.move
        default:
            if r[0].score >= Self.five * 9 / 10 { move = r[0].move }   // win now, or block a five
            else { move = searchBest(r) }
        }
        return legalMoves().firstIndex(of: move)
    }

    private static let width = 12, depth = 5, winScore = 1e7

    private func searchBest(_ r: [(move: Int, score: Int)]) -> Int {
        var best = r[0].move, alpha = -Double.infinity
        for (m, _) in r.prefix(Self.width) {
            var c = self
            c.apply(m)
            let s = c.isOver ? (c.winner == current ? Self.winScore : 0) : -Self.negamax(c, Self.depth - 1, -.infinity, -alpha)
            if s > alpha { alpha = s; best = m }
        }
        return best
    }

    private static func negamax(_ g: Gomoku, _ depth: Int, _ alpha: Double, _ beta: Double) -> Double {
        if depth == 0 { return g.evaluate(for: g.current) }
        let r = g.ranked()
        if r.isEmpty { return 0 }
        if r[0].score >= five { return winScore + Double(depth) }
        var a = alpha, value = -Double.infinity
        for (m, _) in r.prefix(width) {
            var c = g
            c.apply(m)
            let s = c.isOver ? (c.winner == nil ? 0 : winScore + Double(depth)) : -negamax(c, depth - 1, -beta, -a)
            value = Swift.max(value, s); a = Swift.max(a, s)
            if a >= beta { break }
        }
        return value
    }
}

extension Gomoku {
    public func shape(of move: Move) -> MoveShape {
        let c = move % Self.size, r = move / Self.size
        let letter = Array("abcdefghijklmno")[c]
        return MoveShape(path: [Cell(c, r)], text: "\(letter)\(Self.size - r)")
    }
    public func cellStyle(_ cell: Cell) -> CellStyle { .point }
    public var pieceStyle: PieceStyle { .stone }
    public var lines: [(Cell, Cell)] {
        let e = Self.size - 1
        return (0...e).map { (Cell(0, $0), Cell(e, $0)) } + (0...e).map { (Cell($0, 0), Cell($0, e)) }
    }
}
