//
//  Backgammon.swift
//  GTNW Chess — backgammon on the BoardGame core. Standard rules, no doubling cube, no gammons: first to bear off
//  all 15 checkers wins. Dice are rolled from the state's SeededRNG at the start of each turn; every checker
//  sub-move is its own move, and `current` stays put until the dice are used up or nothing more is playable.
//
//  Internals are player-relative: for seat p, rel point r (1...24) counts down toward p's home; rel 25 = p's bar,
//  rel 0 = borne off. Seat 0's rel r is absolute point r; seat 1's rel r is absolute point 25 - r.
//
//  Screen (cells): row 1 = bottom points 1...12 (right to left), row 0 = top points 13...24 (left to right),
//  col 6 = the bar, col 14 = the bear-off trays. Seat 0 is home bottom-right and moves counter-clockwise.
//

import Foundation

public struct BackgammonMove: Hashable, Sendable {
    public var from: Int8   // rel point, 25 = bar; -1 = "no move" (pass)
    public var to: Int8     // rel point, 0 = off
    public var die: Int8
    public static let pass = BackgammonMove(from: -1, to: -1, die: 0)
}

public struct Backgammon: HeuristicGame {
    public typealias Move = BackgammonMove

    /// c[p * 26 + r] = seat p's checkers on its rel point r (0 = off, 25 = bar).
    private var c: [Int8]
    /// Dice still to play this turn (descending).
    public private(set) var dice: [Int8] = []
    /// The roll that started this turn.
    public private(set) var roll: (Int8, Int8) = (0, 0)
    private var rng: SeededRNG
    public private(set) var current: PlayerIndex = 0
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?

    public var name: String { "Backgammon" }
    public var playerCount: Int { 2 }
    public var pieceStyle: PieceStyle { .disc }

    public init(seed: UInt64) {
        rng = SeededRNG(seed: seed)
        c = Array(repeating: 0, count: 52)
        for p in 0..<2 { c[p * 26 + 24] = 2; c[p * 26 + 13] = 5; c[p * 26 + 8] = 3; c[p * 26 + 6] = 5 }
        rollDice()
    }

    /// Test setup: rel-point counts per seat (index 0 = off, 25 = bar) and an explicit roll (a double gives four dice).
    public init(counts: [[Int]], dice d: [Int], current: PlayerIndex = 0, seed: UInt64 = 0) {
        rng = SeededRNG(seed: seed)
        c = (counts[0] + counts[1]).map { Int8($0) }
        self.current = current
        roll = (Int8(d[0]), Int8(d.count > 1 ? d[1] : d[0]))
        dice = (d.count == 2 && d[0] == d[1] ? [d[0], d[0], d[0], d[0]] : d).map { Int8($0) }.sorted(by: >)
    }

    // MARK: board access

    @inline(__always) func n(_ p: Int, _ r: Int) -> Int { Int(c[p * 26 + r]) }
    /// Opponent's checkers on MY rel point r (r in 1...24).
    @inline(__always) func opp(_ p: Int, _ r: Int) -> Int { Int(c[(1 - p) * 26 + 25 - r]) }
    public func pips(_ p: Int) -> Int { (1...25).reduce(0) { $0 + $1 * n(p, $1) } }
    public func borneOff(_ p: Int) -> Int { n(p, 0) }
    public func onBar(_ p: Int) -> Int { n(p, 25) }
    /// Checkers of seat p on ABSOLUTE point 1...24 (seat 0's numbering).
    public func count(seat p: Int, point a: Int) -> Int { n(p, p == 0 ? a : 25 - a) }

    private mutating func rollDice() {
        let a = Int8(rng.next() % 6 + 1), b = Int8(rng.next() % 6 + 1)
        roll = (a, b)
        dice = a == b ? [a, a, a, a] : [max(a, b), min(a, b)]
    }

    // MARK: move generation

    /// Single checker moves for one die value, ignoring the must-use rules.
    private func singles(_ d: Int, into out: inout [Move]) {
        let p = current
        if n(p, 25) > 0 {
            if opp(p, 25 - d) <= 1 { out.append(Move(from: 25, to: Int8(25 - d), die: Int8(d))) }
            return
        }
        var highest = 0
        for r in stride(from: 24, through: 1, by: -1) where n(p, r) > 0 { highest = r; break }
        let allHome = highest <= 6
        for r in stride(from: highest, through: 1, by: -1) where n(p, r) > 0 {
            let t = r - d
            if t >= 1 {
                if opp(p, t) <= 1 { out.append(Move(from: Int8(r), to: Int8(t), die: Int8(d))) }
            } else if allHome && (t == 0 || r == highest) {
                out.append(Move(from: Int8(r), to: 0, die: Int8(d)))
            }
        }
    }

    private func rawMoves() -> [Move] {
        var out: [Move] = []
        var seen: [Int8] = []
        for d in dice where !seen.contains(d) { seen.append(d); singles(Int(d), into: &out) }
        return out
    }

    /// Most dice that can still be played this turn (early exit once all of them can).
    private func maxPlayable() -> Int {
        if dice.isEmpty { return 0 }
        var best = 0
        for m in rawMoves() {
            var g = self; g.move(m)
            best = max(best, g.isOver ? dice.count : 1 + g.maxPlayable())   // winning counts as using every die
            if best == dice.count { break }
        }
        return best
    }

    /// Legal sub-moves under the must-use rules (as many dice as possible; if only one of two can be, the larger).
    private func subMoves() -> [Move] {
        guard !isOver, !dice.isEmpty else { return [] }
        let raw = rawMoves()
        if raw.isEmpty { return [] }
        var depth: [Int] = []
        var best = 0
        for m in raw {
            var g = self; g.move(m)
            let d = g.isOver ? dice.count : 1 + g.maxPlayable()
            depth.append(d); best = max(best, d)
        }
        var legal = raw.indices.filter { depth[$0] == best }.map { raw[$0] }
        if best == 1 && dice.count == 2 && dice[0] != dice[1], legal.contains(where: { $0.die == dice[0] }) {
            legal = legal.filter { $0.die == dice[0] }
        }
        return legal
    }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        let m = subMoves()
        return m.isEmpty ? [.pass] : m
    }

    /// Moves one checker and consumes the die; no turn handling.
    private mutating func move(_ m: Move) {
        let p = current
        c[p * 26 + Int(m.from)] -= 1
        c[p * 26 + Int(m.to)] += 1
        if m.to >= 1 && opp(p, Int(m.to)) == 1 {
            c[(1 - p) * 26 + 25 - Int(m.to)] = 0
            c[(1 - p) * 26 + 25] += 1
        }
        if let i = dice.firstIndex(of: m.die) { dice.remove(at: i) }
        if n(p, 0) == 15 { isOver = true; winner = p; dice = [] }
    }

    public mutating func apply(_ m: Move) {
        guard !isOver else { return }
        if m != .pass { move(m) }
        if !isOver && subMoves().isEmpty {
            current = 1 - current
            rollDice()
        }
    }

    // MARK: UI

    /// Cell for a seat's rel point (25 = that seat's bar, 0 = its bear-off tray).
    func cell(seat p: Int, rel r: Int) -> Cell {
        if r == 25 { return Cell(6, p == 0 ? 0 : 1) }
        if r == 0 { return Cell(14, p == 0 ? 1 : 0) }
        return Self.pointCell(p == 0 ? r : 25 - r)
    }
    static func pointCell(_ a: Int) -> Cell {
        switch a {
        case 1...6: return Cell(13 - a, 1)
        case 7...12: return Cell(12 - a, 1)
        case 13...18: return Cell(a - 13, 0)
        default: return Cell(a - 12, 0)
        }
    }
    /// Absolute point of a board cell, or nil for bar/tray.
    static func absPoint(_ cell: Cell) -> Int? {
        switch (cell.col, cell.row) {
        case (7...12, 1): return 13 - cell.col
        case (0...5, 1): return 12 - cell.col
        case (0...5, 0): return cell.col + 13
        case (7...12, 0): return cell.col + 12
        default: return nil
        }
    }
    static let cellsAll: [Cell] = (1...24).map(pointCell) + [Cell(6, 0), Cell(6, 1), Cell(14, 0), Cell(14, 1)]
    public var layout: BoardLayout { BoardLayout(cols: 15, rows: 2, cells: Self.cellsAll) }

    public func point(_ cell: Cell) -> (x: Double, y: Double) {
        if cell.col == 6 { return (6, cell.row == 0 ? 2 : 3) }       // bars: seat 0 upper, seat 1 lower
        if cell.col == 14 { return (14, cell.row == 0 ? 0 : 5) }     // trays: seat 1 top, seat 0 bottom
        return (Double(cell.col), cell.row == 0 ? 0 : 5)
    }

    public func cellStyle(_ cell: Cell) -> CellStyle {
        if cell.col == 6 || cell.col == 14 { return .blank }
        return .triangle(up: cell.row == 1)
    }

    /// (seat, count) at a cell.
    private func contents(_ cell: Cell) -> (Int, Int)? {
        if cell.col == 6 { let p = cell.row == 0 ? 0 : 1; return n(p, 25) > 0 ? (p, n(p, 25)) : nil }
        if cell.col == 14 { let p = cell.row == 1 ? 0 : 1; return n(p, 0) > 0 ? (p, n(p, 0)) : nil }
        guard let a = Self.absPoint(cell) else { return nil }
        if n(0, a) > 0 { return (0, n(0, a)) }
        if n(1, 25 - a) > 0 { return (1, n(1, 25 - a)) }
        return nil
    }
    public func occupant(_ cell: Cell) -> PlayerIndex? { contents(cell)?.0 }
    public func stack(_ cell: Cell) -> Int { contents(cell)?.1 ?? 0 }
    public func label(_ cell: Cell) -> String? { Self.absPoint(cell).map { "\($0)" } }
    public func score(of player: PlayerIndex) -> Int { n(player, 0) }

    public var statusNote: String? {
        guard !isOver else { return nil }
        let r = "ROLL \(roll.0)·\(roll.1)"
        let full = roll.0 == roll.1 ? 4 : 2
        if dice.count == full { return r }
        return r + " — LEFT " + (dice.isEmpty ? "none" : dice.map { "\($0)" }.joined(separator: "·"))
    }

    public func shape(of m: Move) -> MoveShape {
        if m == .pass { return MoveShape(path: [], text: "no move") }
        let p = current
        let hit = m.to >= 1 && opp(p, Int(m.to)) == 1
        let f = m.from == 25 ? "bar" : "\(m.from)"
        let t = m.to == 0 ? (Int(m.from) < Int(m.die) ? "off·\(m.die)" : "off") : "\(m.to)"
        return MoveShape(path: [cell(seat: p, rel: Int(m.from)), cell(seat: p, rel: Int(m.to))],
                         text: "\(f)/\(t)" + (hit ? "*" : ""), isCapture: hit)
    }

    /// Pip-count lead plus 1.5 pips per checker borne off; ±30 is clearly winning.
    public func evaluate(for player: PlayerIndex) -> Double {
        Double(pips(1 - player) - pips(player)) + 1.5 * Double(n(player, 0) - n(1 - player, 0))
    }

    // MARK: AI

    /// All distinct end-of-turn positions reachable with the current dice, each with the first sub-move that leads there.
    private func sequences() -> [(first: Move, end: Backgammon)] {
        var out: [(Move, Backgammon)] = []
        var seen = Set<[Int8]>()
        func walk(_ g: Backgammon, _ first: Move?) {
            let ms = g.subMoves()
            if ms.isEmpty {
                if seen.insert(g.c).inserted, let f = first { out.append((f, g)) }
                return
            }
            for m in ms {
                var h = g; h.move(m)
                if h.dice.isEmpty || h.isOver {
                    if seen.insert(h.c).inserted { out.append((first ?? m, h)) }
                } else {
                    walk(h, first ?? m)
                }
            }
        }
        walk(self, nil)
        return out
    }

    /// Sum over p's blots of (rolls of 36 that hit it) / 36 x (pips lost if hit + 6).
    private func blotRisk(of p: Int) -> Double {
        let q = 1 - p
        var blots: [Int] = []
        for r in 1...24 where n(p, r) == 1 { blots.append(r) }
        if blots.isEmpty { return 0 }
        // Opponent checkers as starting points in MY rel numbering (their rel s = my 25 - s; their bar = my 0).
        // They move toward MY higher numbers.
        var hitters: [Int] = []
        if n(q, 25) > 0 { hitters.append(0) }
        for s in 1...24 where n(q, s) > 0 { hitters.append(25 - s) }
        var total = 0.0
        for b in blots {
            let dists = hitters.compactMap { h -> Int? in b > h ? b - h : nil }
            if dists.isEmpty { continue }
            var shots = 0
            for d1 in 1...6 { for d2 in 1...6 {
                let hits = dists.contains { d in
                    if d == d1 || d == d2 { return true }
                    if d1 == d2 {
                        guard d % d1 == 0, d <= 4 * d1 else { return false }
                        var k = d1
                        while k < d { if n(p, b - d + k) >= 2 { return false }; k += d1 }   // a made point blocks
                        return true
                    }
                    guard d == d1 + d2 else { return false }
                    let x = b - d + d1, y = b - d + d2
                    return n(p, x) < 2 || n(p, y) < 2
                }
                if hits { shots += 1 }
            } }
            total += Double(shots) / 36.0 * Double(25 - b + 6)
        }
        return total
    }

    /// True while the two sides can still hit each other.
    private func contact() -> Bool {
        var myBack = 0, oppBack = 0
        for r in stride(from: 25, through: 1, by: -1) where n(0, r) > 0 { myBack = r; break }
        for r in stride(from: 25, through: 1, by: -1) where n(1, r) > 0 { oppBack = r; break }
        return myBack + oppBack > 25
    }

    /// Heuristic value of a position for seat p (opponent to roll next). Level 1: pips, borne off, made points,
    /// enemy checkers on the bar. Level 2+: heavier home/outer points, prime, and blots weighted by the number of
    /// the 36 rolls that hit them. (Tuned by self-play in the harness: L1 beats L0 ~100%, L2 beats L1 ~64%.)
    func heuristic(for p: Int, level: Int) -> Double {
        if isOver { return winner == p ? 10_000 : -10_000 }
        let q = 1 - p
        var v = Double(pips(q) - pips(p)) + 2.0 * Double(n(p, 0) - n(q, 0))
        guard contact() else { return v }
        v += 4.0 * Double(n(q, 25))
        let strong = level >= 2
        var run = 0, prime = 0
        for r in 1...24 {
            if n(p, r) >= 2 {
                v += r <= 6 ? (strong ? 6 : 3) : (r <= 11 ? (strong ? 3 : 1.5) : 0.5)
                run += 1; prime = max(prime, run)
            } else { run = 0 }
        }
        if strong {
            v += Double(prime * prime) * 0.3
            v -= 0.7 * blotRisk(of: p)
        }
        return v
    }

    /// Level 0: a random full-turn sequence. 1-2: best sequence by `heuristic`. 3: plus a 1-ply lookahead.
    /// Returns the first sub-move of the chosen sequence (recomputed on every sub-move).
    public func customAI(level: Int) -> Int? {
        let moves = legalMoves()
        if moves.count <= 1 { return moves.isEmpty ? nil : 0 }
        let seqs = sequences()
        guard !seqs.isEmpty else { return 0 }
        var sys = SystemRandomNumberGenerator()
        let p = current
        var pick = seqs.randomElement(using: &sys)!.first
        if level >= 1 {
            var scored = seqs.map { ($0.first, $0.end, $0.end.heuristic(for: p, level: min(level, 2))) }
            scored.sort { $0.2 > $1.2 }
            pick = scored[0].0
            if level >= 3 && scored.count > 1 {
                // 1-ply lookahead on the top 8: all 21 HYPOTHETICAL opponent rolls (weighted 1/36 or 2/36; the game's RNG
                // is never touched), each answered by their best reply; blended with the static score.
                // Self-play: L3 beats L2 ~56% over 500 games.
                var best = -Double.infinity
                for (first, end, stat) in scored.prefix(8) {
                    if end.isOver { pick = first; break }
                    var exp = 0.0
                    for a in 1...6 { for b in a...6 {
                        var o = end
                        o.current = 1 - p
                        o.dice = a == b ? [Int8(a), Int8(a), Int8(a), Int8(a)] : [Int8(b), Int8(a)]
                        let replies = o.sequences()
                        // their best reply by their own heuristic (which assumes I roll next: exactly the case)
                        let worst = replies.isEmpty ? o.heuristic(for: p, level: 2)
                            : -replies.map { $0.end.heuristic(for: 1 - p, level: 2) }.max()!
                        exp += worst * (a == b ? 1 : 2)
                    } }
                    let val = stat + exp / 36; if val > best { best = val; pick = first }
                }
            }
        }
        return moves.firstIndex(of: pick) ?? 0
    }
}
