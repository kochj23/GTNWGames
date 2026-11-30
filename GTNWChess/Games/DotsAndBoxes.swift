//
//  DotsAndBoxes.swift
//  GTNW Chess — Dots & Boxes on the BoardGame core: 5x5 boxes (6x6 dots), two players.
//
//  Grid: 11x11 cells. even/even = dot (drawn, not playable); exactly one odd coordinate = edge
//  (row even: horizontal, row odd: vertical); odd/odd = box. A move draws one edge. Completing one or two boxes
//  claims them and the same player moves again. Most boxes wins (25 boxes, so no draws).
//
//  AI (custom, chain-aware): take free boxes, otherwise draw a safe edge (one that hands nothing over), otherwise
//  sacrifice the fewest boxes. Hard+ opens a 2-chain in the middle (hard-hearted handout) so it can't be
//  double-dealt; Nova double-deals (declines the last two boxes of a chain) to keep control when that pays.
//

import Foundation

public struct DotsAndBoxes: HeuristicGame {
    public static let n = 11
    public typealias Move = Int   // cell index row * 11 + col of the edge

    private var own: [Int8]       // edges: who drew it; boxes: owner; -1 = none (dots always -1)
    private var scores = [0, 0]
    private var drawn = 0
    private var extraTurn = false
    public private(set) var current: PlayerIndex = 0
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?

    public var name: String { "Dots & Boxes" }
    public var playerCount: Int { 2 }
    public var layout: BoardLayout { BoardLayout(cols: Self.n, rows: Self.n) }

    public init() { own = Array(repeating: -1, count: Self.n * Self.n) }

    /// Test/scenario setup: draw these edges (as seat 0; any box they complete goes to seat 0), then `current` moves.
    public init(drawn edges: [Cell], current: PlayerIndex) {
        self.init()
        for e in edges { _ = draw(e.row * Self.n + e.col, by: 0) }
        self.current = current
        extraTurn = false
    }

    // MARK: Geometry

    static func isEdge(_ i: Int) -> Bool { (i % n + i / n) % 2 == 1 }
    static func isBox(_ i: Int) -> Bool { i % n % 2 == 1 && i / n % 2 == 1 }
    static let edgeCells: [Int] = (0..<(n * n)).filter(isEdge)
    static let boxCells: [Int] = (0..<(n * n)).filter(isBox)
    /// Boxes beside an edge (1 or 2), indexed by cell.
    static let boxesOf: [[Int]] = (0..<(n * n)).map { i in
        guard isEdge(i) else { return [] }
        let c = i % n, r = i / n
        let cand = r % 2 == 0 ? [(c, r - 1), (c, r + 1)] : [(c - 1, r), (c + 1, r)]
        return cand.filter { $0.0 >= 0 && $0.0 < n && $0.1 >= 0 && $0.1 < n }.map { $0.1 * n + $0.0 }
    }
    /// The four edges of a box, indexed by cell.
    static let edgesOf: [[Int]] = (0..<(n * n)).map { i in isBox(i) ? [i - n, i + n, i - 1, i + 1] : [] }

    // MARK: Rules

    public func occupant(_ c: Cell) -> PlayerIndex? {
        guard (0..<Self.n).contains(c.col), (0..<Self.n).contains(c.row) else { return nil }
        let v = own[c.row * Self.n + c.col]
        return v < 0 ? nil : Int(v)
    }

    public func score(of player: PlayerIndex) -> Int { scores[player] }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        return Self.edgeCells.filter { own[$0] < 0 }
    }

    /// Draws edge e for p; returns how many boxes it completed.
    private mutating func draw(_ e: Int, by p: PlayerIndex) -> Int {
        own[e] = Int8(p)
        drawn += 1
        var done = 0
        for b in Self.boxesOf[e] where own[b] < 0 && Self.edgesOf[b].allSatisfy({ own[$0] >= 0 }) {
            own[b] = Int8(p); scores[p] += 1; done += 1
        }
        return done
    }

    public mutating func apply(_ move: Move) {
        guard !isOver, own.indices.contains(move), Self.isEdge(move), own[move] < 0 else { return }
        let done = draw(move, by: current)
        extraTurn = done > 0
        if drawn == Self.edgeCells.count {
            isOver = true
            winner = scores[0] == scores[1] ? nil : (scores[0] > scores[1] ? 0 : 1)
        }
        if done == 0 { current = 1 - current }
    }

    // MARK: Helpers

    @inline(__always) func sides(_ box: Int) -> Int {
        var s = 0
        for e in Self.edgesOf[box] where own[e] >= 0 { s += 1 }
        return s
    }
    /// Boxes this (undrawn) edge would complete.
    func completes(_ e: Int) -> Int { Self.boxesOf[e].filter { sides($0) == 3 }.count }
    /// Drawing it hands nothing over: no neighbouring box reaches 3 sides.
    func isSafe(_ e: Int) -> Bool { Self.boxesOf[e].allSatisfy { sides($0) < 2 } }
    /// Boxes the player to move collects by greedily taking every capture.
    func greedyTakes() -> Int {
        var g = self, total = 0
        while !g.isOver, let e = g.legalMoves().first(where: { g.completes($0) > 0 }) {
            total += g.completes(e); g.apply(e)
        }
        return total
    }
    /// Boxes the opponent can grab right after I draw the (non-capturing) edge e.
    func giveaway(_ e: Int) -> Int { var g = self; g.apply(e); return g.greedyTakes() }
    /// Boxes left at 3 sides after drawing e (a hard-hearted handout leaves two separate ones).
    func openBoxes(after e: Int) -> Int { var g = self; g.apply(e); return Self.boxCells.filter { g.own[$0] < 0 && g.sides($0) == 3 }.count }

    /// Box balance, with boxes that are free right now credited to the player to move. ±5 = clearly winning.
    public func evaluate(for player: PlayerIndex) -> Double {
        var v = Double(scores[player] - scores[1 - player])
        if !isOver {
            let free = Double(Self.boxCells.filter { own[$0] < 0 && sides($0) == 3 }.count) * 0.9
            v += current == player ? free : -free
        }
        return v
    }

    // MARK: AI

    public func customAI(level: Int) -> Int? {
        guard !isOver else { return nil }
        var rng = SystemRandomNumberGenerator()
        if level <= 0 && Double.random(in: 0..<1, using: &rng) < 0.5 { return Int.random(in: 0..<legalMoves().count, using: &rng) }
        if level >= 3, let i = parityMove() { return i }
        return choose(level: level, random: true)
    }

    /// The rule-based policy. `random: false` breaks ties by taking the first (endgame simulations).
    private func choose(level: Int, random: Bool) -> Int? {
        let moves = legalMoves()
        guard !moves.isEmpty else { return nil }
        var rng = SystemRandomNumberGenerator()
        func pick<T>(_ a: [T]) -> T { random ? a.randomElement(using: &rng)! : a[0] }

        let caps = moves.indices.filter { completes(moves[$0]) > 0 }
        if !caps.isEmpty {
            if level >= 3 {
                // Double-dealing: a capturable box A whose open edge e leads to B (2 sides), whose other open edge f
                // gives nothing more away. Take every other capture first; then decline A+B (draw f) when no safe
                // edge remains and what the opponent would have to open afterwards is worth 3+ boxes.
                var deals: [(e: Int, f: Int)] = []
                for i in caps {
                    let e = moves[i]
                    guard completes(e) == 1, let b = Self.boxesOf[e].first(where: { sides($0) == 2 }) else { continue }
                    guard let f = Self.edgesOf[b].first(where: { $0 != e && own[$0] < 0 }) else { continue }
                    if Self.boxesOf[f].allSatisfy({ $0 == b || sides($0) < 2 }) { deals.append((e, f)) }
                }
                let others = caps.filter { i in !deals.contains { $0.e == moves[i] } }
                if let i = others.max(by: { completes(moves[$0]) < completes(moves[$1]) }) { return i }
                if let d = deals.first {
                    if !moves.contains(where: isSafe) {
                        var g = self
                        g.apply(d.e); g.apply(d.f)   // take A and B
                        if !g.isOver, g.legalMoves().map(g.giveaway).min() ?? 0 >= 3 { return moves.firstIndex(of: d.f) }
                    }
                    return moves.firstIndex(of: d.e)
                }
            }
            let best = caps.map { completes(moves[$0]) }.max()!
            return pick(caps.filter { completes(moves[$0]) == best })
        }
        let safe = moves.indices.filter { isSafe(moves[$0]) }
        if !safe.isEmpty { return pick(safe) }
        // Sacrifice as little as possible (Hard+: prefer handing boxes over in separate pieces).
        let scored = moves.indices.map { i in (i, giveaway(moves[i]), level >= 2 ? openBoxes(after: moves[i]) : 0) }
        let least = scored.map { $0.1 }.min()!
        let pool = scored.filter { $0.1 == least }
        let most = pool.map { $0.2 }.max()!
        return pick(pool.filter { $0.2 == most }).0
    }

    /// Nova, late in the safe phase: who runs out of safe edges first decides who must open the chains, so search
    /// the remaining safe edges exhaustively (memoised), scoring each leaf by playing the endgame out with the
    /// rule-based policy. Nil when there is something to capture, too many safe edges, or no time.
    private func parityMove() -> Int? {
        let moves = legalMoves()
        guard !moves.contains(where: { completes($0) > 0 }) else { return nil }
        let safe = moves.filter(isSafe)
        guard (2...16).contains(safe.count) else { return nil }
        let root = current
        let deadline = DispatchTime.now().uptimeNanoseconds + 700_000_000
        var memo: [UInt64: Int] = [:]
        var aborted = false
        func key(_ g: DotsAndBoxes) -> UInt64 {
            var k: UInt64 = UInt64(g.current) << 63
            for (b, e) in Self.edgeCells.enumerated() where g.own[e] >= 0 { k |= 1 << UInt64(b) }
            return k
        }
        func value(_ g: DotsAndBoxes) -> Int {
            if aborted { return 0 }
            let k = key(g)
            if let v = memo[k] { return v }
            let safe = g.legalMoves().filter(g.isSafe)
            var v: Int
            if safe.isEmpty {
                if DispatchTime.now().uptimeNanoseconds > deadline { aborted = true; return 0 }
                var end = g
                while !end.isOver, let i = end.choose(level: 3, random: false) { end.apply(end.legalMoves()[i]) }
                v = end.scores[root] - end.scores[1 - root]
            } else {
                let vals = safe.map { m -> Int in var c = g; c.apply(m); return value(c) }
                v = g.current == root ? vals.max()! : vals.min()!
            }
            memo[k] = v
            return v
        }
        var best: [Int] = [], bestV = Int.min
        for m in safe {
            var c = self; c.apply(m)
            let v = value(c)
            if aborted { return nil }
            if v > bestV { bestV = v; best = [m] } else if v == bestV { best.append(m) }
        }
        return best.randomElement().flatMap { moves.firstIndex(of: $0) }
    }
}

extension DotsAndBoxes {
    public func shape(of move: Move) -> MoveShape {
        let c = move % Self.n, r = move / Self.n
        let dot = { (c: Int, r: Int) in "\(Array("abcdef")[c / 2])\(6 - r / 2)" }
        let text = r % 2 == 0 ? "\(dot(c - 1, r))-\(dot(c + 1, r))" : "\(dot(c, r + 1))-\(dot(c, r - 1))"
        return MoveShape(path: [Cell(c, r)], text: text, isCapture: completes(move) > 0)
    }
    public func cellStyle(_ cell: Cell) -> CellStyle {
        switch (cell.col % 2, cell.row % 2) {
        case (0, 0): return .point
        case (1, 1): return .box
        default: return .slot(horizontal: cell.row % 2 == 0)
        }
    }
    public var pieceStyle: PieceStyle { .flat }
    public var statusNote: String? { extraTurn && !isOver ? "BOX CLAIMED · MOVE AGAIN" : nil }
}
