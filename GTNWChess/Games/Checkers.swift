//
//  Checkers.swift
//  GTNW Chess — American checkers (English draughts) on the BoardGame core.
//  8x8 dark squares, men move/capture forward only, kings any diagonal (one step), captures are MANDATORY,
//  multi-jumps chain, a man reaching the back rank is crowned (and the jump ends there).
//

import Foundation

public struct CheckersMove: Hashable, Sendable {
    public var path: [Cell]   // from, then each landing square (length >= 2)
    public var isJump: Bool
}

public struct Checkers: HeuristicGame {
    public typealias Move = CheckersMove

    // 0 empty; +1 p0 man, +2 p0 king; -1 p1 man, -2 p1 king.  p0 = Solar (starts at the bottom, moves up).
    private var code: [Int8]
    public private(set) var current: PlayerIndex
    public private(set) var isOver: Bool
    public private(set) var winner: PlayerIndex?

    public var playerCount: Int { 2 }
    public var layout: BoardLayout { BoardLayout(cols: 8, rows: 8) }

    public init() {
        code = Array(repeating: 0, count: 64)
        current = 0; isOver = false; winner = nil
        for r in 0..<3 { for c in 0..<8 where (c + r) % 2 == 1 { code[r * 8 + c] = -1 } }  // Void, top
        for r in 5..<8 { for c in 0..<8 where (c + r) % 2 == 1 { code[r * 8 + c] =  1 } }  // Solar, bottom
    }

    /// Test/scenario setup: place exactly the given pieces.
    public init(setup: [Cell: (owner: Int, king: Bool)], current: PlayerIndex) {
        code = Array(repeating: 0, count: 64)
        self.current = current; isOver = false; winner = nil
        for (cell, p) in setup { code[cell.row * 8 + cell.col] = Self.enc(p) }
    }

    private static func enc(_ p: (owner: Int, king: Bool)?) -> Int8 {
        guard let p = p else { return 0 }
        let m: Int8 = p.king ? 2 : 1
        return p.owner == 0 ? m : -m
    }
    private static func dec(_ v: Int8) -> (owner: Int, king: Bool)? {
        v == 0 ? nil : (v > 0 ? 0 : 1, abs(v) == 2)
    }
    private static func inBounds(_ c: Cell) -> Bool { (0..<8).contains(c.col) && (0..<8).contains(c.row) }

    private func at(_ board: [Int8], _ c: Cell) -> (owner: Int, king: Bool)? {
        Self.inBounds(c) ? Self.dec(board[c.row * 8 + c.col]) : nil
    }

    /// Owner/king at a cell (nil if empty). The renderer needs king status, so this is public.
    public func pieceInfo(_ c: Cell) -> (owner: Int, king: Bool)? { at(code, c) }
    public func occupant(_ c: Cell) -> PlayerIndex? { at(code, c)?.owner }

    private func dirs(owner: Int, king: Bool) -> [(Int, Int)] {
        if king { return [(-1, -1), (-1, 1), (1, -1), (1, 1)] }
        let fr = owner == 0 ? -1 : 1   // Solar moves toward row 0; Void toward row 7
        return [(-1, fr), (1, fr)]
    }

    /// All maximal jump sequences for the piece at `sq` (owner/king), on a working board copy.
    private func jumpSeqs(_ board: [Int8], from sq: Cell, owner: Int, king: Bool, path: [Cell]) -> [[Cell]] {
        var results: [[Cell]] = []
        for (dc, dr) in dirs(owner: owner, king: king) {
            let mid = Cell(sq.col + dc, sq.row + dr)
            let land = Cell(sq.col + 2 * dc, sq.row + 2 * dr)
            guard Self.inBounds(land), at(board, land) == nil,
                  let mv = at(board, mid), mv.owner == 1 - owner else { continue }
            var nb = board
            nb[sq.row * 8 + sq.col] = 0
            nb[mid.row * 8 + mid.col] = 0
            let crowns = !king && (owner == 0 ? land.row == 0 : land.row == 7)
            nb[land.row * 8 + land.col] = Self.enc((owner, king || crowns))
            if crowns {
                results.append(path + [land])   // crowning ends the move
            } else {
                let cont = jumpSeqs(nb, from: land, owner: owner, king: king, path: path + [land])
                results += cont.isEmpty ? [path + [land]] : cont
            }
        }
        return results
    }

    private func myCells() -> [Cell] {
        var out: [Cell] = []
        for r in 0..<8 { for c in 0..<8 { if let p = at(code, Cell(c, r)), p.owner == current { out.append(Cell(c, r)) } } }
        return out
    }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        var jumps: [Move] = []
        var simples: [Move] = []
        for sq in myCells() {
            let p = at(code, sq)!
            for seq in jumpSeqs(code, from: sq, owner: current, king: p.king, path: [sq]) where seq.count >= 2 {
                jumps.append(CheckersMove(path: seq, isJump: true))
            }
            for (dc, dr) in dirs(owner: current, king: p.king) {
                let to = Cell(sq.col + dc, sq.row + dr)
                if Self.inBounds(to), at(code, to) == nil { simples.append(CheckersMove(path: [sq, to], isJump: false)) }
            }
        }
        return jumps.isEmpty ? simples : jumps   // mandatory capture
    }

    public mutating func apply(_ move: Move) {
        guard !isOver, let start = move.path.first, let p = at(code, start) else { return }
        code[start.row * 8 + start.col] = 0
        if move.isJump {
            for i in 1..<move.path.count {
                let a = move.path[i - 1], b = move.path[i]
                let mid = Cell((a.col + b.col) / 2, (a.row + b.row) / 2)
                code[mid.row * 8 + mid.col] = 0
            }
        }
        let end = move.path.last!
        let crowns = !p.king && (current == 0 ? end.row == 0 : end.row == 7)
        code[end.row * 8 + end.col] = Self.enc((current, p.king || crowns))
        current = 1 - current
        if legalMoves().isEmpty { isOver = true; winner = 1 - current }   // side to move is stuck/out of pieces -> it loses
    }

    public func evaluate(for player: PlayerIndex) -> Double {
        var score = 0.0
        for r in 0..<8 { for c in 0..<8 {
            guard let p = at(code, Cell(c, r)) else { continue }
            // man = 1.0 + advancement toward crowning; king = 2.2
            let base = p.king ? 2.2 : 1.0
            let advance = p.king ? 0.0 : Double(p.owner == 0 ? (7 - r) : r) * 0.04   // closer to back rank = better
            let val = base + advance
            score += p.owner == player ? val : -val
        }}
        return score
    }
}

extension Checkers {
    public var name: String { "Checkers" }
    public func shape(of m: CheckersMove) -> MoveShape {
        MoveShape(path: m.path, text: m.path.map(Board8.square).joined(separator: m.isJump ? "x" : "-"), isCapture: m.isJump)
    }
    public func marker(_ c: Cell) -> String? { pieceInfo(c)?.king == true ? "K" : nil }
    /// 3D robot: a man is a Drone, a king a Regent.
    public func rank(_ c: Cell) -> Int { pieceInfo(c)?.king == true ? 5 : 0 }
}
