//
//  Reversi.swift
//  GTNW Chess — Reversi/Othello on the BoardGame core. 8x8; bracket and flip; most discs wins.
//  The pass (no legal placement) is modelled as an explicit Move so the alternating alpha-beta AI stays sound.
//

import Foundation

public struct Reversi: HeuristicGame {
    public static let n = 8
    public typealias Move = Cell
    /// Sentinel move: the player to move has no placement and must pass.
    public static let pass = Cell(-1, -1)

    private var cell: [Int8]            // 64; 0 empty, 1 p0 (Solar), 2 p1 (Void)
    public private(set) var current: PlayerIndex
    public private(set) var isOver: Bool

    public var playerCount: Int { 2 }
    public var layout: BoardLayout { BoardLayout(cols: 8, rows: 8) }

    public init() {
        cell = Array(repeating: 0, count: 64)
        cell[3 * 8 + 3] = 2; cell[4 * 8 + 4] = 2    // white/Void
        cell[3 * 8 + 4] = 1; cell[4 * 8 + 3] = 1    // black/Solar
        current = 0                                  // Solar (black) moves first
        isOver = false
    }

    private func idx(_ c: Int, _ r: Int) -> Int { r * 8 + c }

    public func occupant(_ c: Cell) -> PlayerIndex? {
        guard (0..<8).contains(c.col), (0..<8).contains(c.row) else { return nil }
        let v = cell[idx(c.col, c.row)]
        return v == 0 ? nil : Int(v) - 1
    }

    private static let dirs = [(-1,-1),(-1,0),(-1,1),(0,-1),(0,1),(1,-1),(1,0),(1,1)]

    /// Indices that would flip if `player` placed at (c,r); empty => not a legal placement there.
    private func flips(_ c: Int, _ r: Int, _ player: Int) -> [Int] {
        guard (0..<8).contains(c), (0..<8).contains(r), cell[idx(c, r)] == 0 else { return [] }
        let me = Int8(player + 1), opp = Int8((1 - player) + 1)
        var out: [Int] = []
        for (dc, dr) in Self.dirs {
            var line: [Int] = []
            var cc = c + dc, rr = r + dr
            while (0..<8).contains(cc), (0..<8).contains(rr), cell[idx(cc, rr)] == opp {
                line.append(idx(cc, rr)); cc += dc; rr += dr
            }
            if !line.isEmpty, (0..<8).contains(cc), (0..<8).contains(rr), cell[idx(cc, rr)] == me { out += line }
        }
        return out
    }

    private func placements(_ player: Int) -> [Cell] {
        var out: [Cell] = []
        for r in 0..<8 { for c in 0..<8 where !flips(c, r, player).isEmpty { out.append(Cell(c, r)) } }
        return out
    }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        let mine = placements(current)
        if !mine.isEmpty { return mine }
        return placements(1 - current).isEmpty ? [] : [Self.pass]   // must pass (opponent still has moves)
    }

    public mutating func apply(_ m: Move) {
        guard !isOver else { return }
        if m == Self.pass {
            current = 1 - current
        } else {
            let f = flips(m.col, m.row, current)
            guard !f.isEmpty else { return }
            cell[idx(m.col, m.row)] = Int8(current + 1)
            for i in f { cell[i] = Int8(current + 1) }
            current = 1 - current
        }
        if placements(current).isEmpty && placements(1 - current).isEmpty { isOver = true }
    }

    public var winner: PlayerIndex? {
        guard isOver else { return nil }
        let a = cell.filter { $0 == 1 }.count
        let b = cell.filter { $0 == 2 }.count
        if a == b { return nil }
        return a > b ? 0 : 1
    }

    /// Positional weights (corners strong, X/C squares weak) + mobility; disc count matters more late.
    static let weight: [Double] = [
        120, -20,  20,   5,   5,  20, -20, 120,
        -20, -40,  -5,  -5,  -5,  -5, -40, -20,
         20,  -5,  15,   3,   3,  15,  -5,  20,
          5,  -5,   3,   3,   3,   3,  -5,   5,
          5,  -5,   3,   3,   3,   3,  -5,   5,
         20,  -5,  15,   3,   3,  15,  -5,  20,
        -20, -40,  -5,  -5,  -5,  -5, -40, -20,
        120, -20,  20,   5,   5,  20, -20, 120,
    ]

    public func evaluate(for player: PlayerIndex) -> Double {
        let me = Int8(player + 1)
        var pos = 0.0
        var mine = 0, theirs = 0
        for i in 0..<64 {
            let v = cell[i]
            if v == 0 { continue }
            if v == me { pos += Self.weight[i]; mine += 1 } else { pos -= Self.weight[i]; theirs += 1 }
        }
        let mobility = Double(placements(player).count - placements(1 - player).count)
        let filled = mine + theirs
        let discEdge = filled >= 52 ? Double(mine - theirs) * 10.0 : 0.0   // endgame: raw count dominates
        return pos + 2.0 * mobility + discEdge
    }
}

extension Reversi {
    public var pieceStyle: PieceStyle { .flat }
    public var name: String { "Reversi" }
    public func shape(of c: Cell) -> MoveShape { MoveShape(path: [c], text: Board8.square(c)) }
}

/// a1..h8 for the 8x8 games, row 0 drawn at the top (rank 8), matching the chess board's orientation.
enum Board8 {
    static func square(_ c: Cell) -> String { "\(Character(UnicodeScalar(UInt8(97 + c.col))))\(8 - c.row)" }
}
