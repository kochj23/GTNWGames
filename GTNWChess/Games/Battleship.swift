//
//  Battleship.swift
//  GTNW Chess — Battleship on the BoardGame core: two 10x10 oceans, fleet 5-4-3-3-2 placed at random from the
//  seed, one shot per turn, first to sink the whole enemy fleet wins. Hidden information: a seat sees its own
//  fleet plus any enemy ship that has been fully sunk.
//
//  Cells: seat 0's ocean is cols 0...9, seat 1's is cols 11...20 (col 10 is the gap), rows 0...9 (row A = 0).
//

import Foundation

public struct Battleship: HeuristicGame {
    /// A move is the index (row * 10 + col) of the cell fired at in the OPPONENT's ocean.
    public typealias Move = Int

    public static let size = 10
    public static let fleet = [5, 4, 3, 3, 2]
    static let rowLetters = Array("ABCDEFGHIJ")

    /// ships[side][k] = cell indices (in side's own ocean) of ship k.
    public private(set) var ships: [[[Int]]]
    /// shots[side][i]: 0 unfired, 1 miss, 2 hit — shots fired INTO side's ocean.
    private var shots: [[UInt8]]
    /// shipAt[side][i] = ship index at that cell of side's ocean, or -1.
    private var shipAt: [[Int8]]
    private var rng: SeededRNG
    public private(set) var current: PlayerIndex = 0
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?

    public var name: String { "Battleship" }
    public var playerCount: Int { 2 }
    public var layout: BoardLayout {
        BoardLayout(cols: 21, rows: 10, cells: (0..<10).flatMap { r in (0..<10).map { Cell($0, r) } + (0..<10).map { Cell($0 + 11, r) } })
    }
    public var pieceStyle: PieceStyle { .block }

    public init(seed: UInt64) {
        rng = SeededRNG(seed: seed)
        ships = [[], []]
        for side in 0..<2 { ships[side] = Self.randomFleet(using: &rng) }
        shots = Array(repeating: Array(repeating: 0, count: 100), count: 2)
        shipAt = Array(repeating: Array(repeating: -1, count: 100), count: 2)
        reindex()
    }

    /// Test setup: explicit fleets (cell indices per ship, per side).
    public init(fleets: [[[Int]]], current: PlayerIndex = 0, seed: UInt64 = 0) {
        rng = SeededRNG(seed: seed)
        ships = fleets
        shots = Array(repeating: Array(repeating: 0, count: 100), count: 2)
        shipAt = Array(repeating: Array(repeating: -1, count: 100), count: 2)
        self.current = current
        reindex()
    }

    private mutating func reindex() {
        for side in 0..<2 { for (k, s) in ships[side].enumerated() { for i in s { shipAt[side][i] = Int8(k) } } }
    }

    static func randomFleet(using rng: inout SeededRNG) -> [[Int]] {
        var used = Set<Int>()
        var out: [[Int]] = []
        for len in fleet {
            while true {
                let horiz = rng.next() & 1 == 0
                let a = Int(rng.next() % UInt64(size - len + 1)), b = Int(rng.next() % UInt64(size))
                let cells = (0..<len).map { horiz ? b * size + a + $0 : (a + $0) * size + b }
                if cells.allSatisfy({ !used.contains($0) }) { cells.forEach { used.insert($0) }; out.append(cells); break }
            }
        }
        return out
    }

    // MARK: geometry

    /// (side, index) of a cell, or nil off the oceans.
    static func locate(_ c: Cell) -> (side: Int, i: Int)? {
        guard (0..<size).contains(c.row) else { return nil }
        if (0..<size).contains(c.col) { return (0, c.row * size + c.col) }
        if (11..<21).contains(c.col) { return (1, c.row * size + c.col - 11) }
        return nil
    }
    static func cell(side: Int, _ i: Int) -> Cell { Cell(i % size + (side == 0 ? 0 : 11), i / size) }
    static func name(_ i: Int) -> String { "\(rowLetters[i / size])\(i % size + 1)" }

    func isSunk(_ side: Int, _ k: Int) -> Bool { ships[side][k].allSatisfy { shots[side][$0] == 2 } }
    func shotState(side: Int, _ i: Int) -> UInt8 { shots[side][i] }

    // MARK: rules

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        let target = 1 - current
        return (0..<100).filter { shots[target][$0] == 0 }
    }

    public mutating func apply(_ move: Move) {
        let target = 1 - current
        guard !isOver, (0..<100).contains(move), shots[target][move] == 0 else { return }
        shots[target][move] = shipAt[target][move] >= 0 ? 2 : 1
        if ships[target].indices.allSatisfy({ isSunk(target, $0) }) { isOver = true; winner = current }
        current = target
    }

    public func shape(of move: Move) -> MoveShape {
        let target = 1 - current
        return MoveShape(path: [Self.cell(side: target, move)], text: "fire \(Self.name(move))",
                         isCapture: shipAt[target][move] >= 0)
    }

    // MARK: rendering

    public func occupant(_ c: Cell) -> PlayerIndex? {
        guard let (side, i) = Self.locate(c), shipAt[side][i] >= 0 else { return nil }
        return side
    }

    public func occupant(_ c: Cell, viewer: PlayerIndex?) -> PlayerIndex? {
        guard let v = viewer else { return occupant(c) }
        guard let (side, i) = Self.locate(c), shipAt[side][i] >= 0 else { return nil }
        return side == v || isSunk(side, Int(shipAt[side][i])) ? side : nil
    }

    public func marker(_ c: Cell) -> String? {
        guard let (side, i) = Self.locate(c) else { return nil }
        switch shots[side][i] { case 2: return "X"; case 1: return "•"; default: return nil }
    }

    public func cellStyle(_ c: Cell) -> CellStyle { .tile(dark: (c.col + c.row) % 2 == 1) }

    /// Row letters down the left edge of each ocean, column numbers 2...10 along the bottom row.
    public func label(_ c: Cell) -> String? {
        guard let (_, i) = Self.locate(c) else { return nil }
        if i % Self.size == 0 { return String(Self.rowLetters[i / Self.size]) }
        if i / Self.size == 9 { return "\(i % Self.size + 1)" }
        return nil
    }

    /// Enemy ships sunk.
    public func score(of player: PlayerIndex) -> Int { ships[1 - player].indices.filter { isSunk(1 - player, $0) }.count }

    public var statusNote: String? {
        let a = ships[0].indices.filter { !isSunk(0, $0) }.count, b = ships[1].indices.filter { !isSunk(1, $0) }.count
        return "AFLOAT \(a)–\(b)"
    }

    /// Unhit ship cells: own minus enemy's. 17 per side; ±6 is clearly winning.
    public func evaluate(for player: PlayerIndex) -> Double {
        func left(_ s: Int) -> Int { ships[s].reduce(0) { $0 + $1.filter { shots[s][$0] != 2 }.count } }
        return Double(left(player) - left(1 - player))
    }

    // MARK: AI (only what the seat can see: shots/hits/misses + sunk ships on the enemy side)

    public func customAI(level: Int) -> Int? {
        let moves = legalMoves()
        guard !moves.isEmpty else { return nil }
        var sys = SystemRandomNumberGenerator()
        let enemy = 1 - current
        if level <= 0 { return Int.random(in: 0..<moves.count, using: &sys) }

        // Visible enemy ocean: 0 unknown, 1 miss, 2 hit (ship not yet sunk), 3 sunk ship.
        var view = shots[enemy]
        var remaining = Self.fleet
        for k in ships[enemy].indices where isSunk(enemy, k) {
            for i in ships[enemy][k] { view[i] = 3 }
            if let j = remaining.firstIndex(of: ships[enemy][k].count) { remaining.remove(at: j) }
        }
        let openHits = (0..<100).filter { view[$0] == 2 }
        let minLen = remaining.min() ?? 2
        var score = [Double](repeating: 0, count: 100)

        if level == 1 {
            // Hunt/target: next to an unsunk hit (in line with a second hit if there is one), else random parity cell.
            for h in openHits {
                let r = h / 10, c = h % 10
                for (dr, dc) in [(0, 1), (0, -1), (1, 0), (-1, 0)] {
                    let nr = r + dr, nc = c + dc
                    guard (0..<10).contains(nr), (0..<10).contains(nc), view[nr * 10 + nc] == 0 else { continue }
                    let br = r - dr, bc = c - dc
                    let inLine = (0..<10).contains(br) && (0..<10).contains(bc) && view[br * 10 + bc] == 2
                    score[nr * 10 + nc] += inLine ? 10 : 1
                }
            }
            if openHits.isEmpty || score.allSatisfy({ $0 == 0 }) {
                for i in 0..<100 where view[i] == 0 && (i / 10 + i % 10) % 2 == 0 { score[i] = 1 }
            }
        } else {
            // Probability density over every placement of every remaining ship consistent with what is visible.
            for len in remaining {
                for horiz in [true, false] {
                    for a in 0...(10 - len) { for b in 0..<10 {
                        let cells = (0..<len).map { horiz ? b * 10 + a + $0 : (a + $0) * 10 + b }
                        var hits = 0, ok = true
                        for i in cells { let v = view[i]; if v == 1 || v == 3 { ok = false; break }; if v == 2 { hits += 1 } }
                        guard ok else { continue }
                        if !openHits.isEmpty && hits == 0 { continue }   // target mode: only placements through hits
                        let w = hits == 0 ? 1.0 : pow(level >= 3 ? 30.0 : 15.0, Double(hits))
                        for i in cells where view[i] == 0 { score[i] += w }
                    } }
                }
            }
            if openHits.isEmpty {
                // Hunt mode: checkerboard parity sized to the smallest ship still afloat.
                let p = level >= 3 ? minLen : 2
                for i in 0..<100 where (i / 10 + i % 10) % p != 0 { score[i] *= 0.2 }
            }
        }
        var best = -1.0, top: [Int] = []
        for (k, m) in moves.enumerated() {
            if score[m] > best { best = score[m]; top = [k] } else if score[m] == best { top.append(k) }
        }
        return top.randomElement(using: &sys)
    }
}
