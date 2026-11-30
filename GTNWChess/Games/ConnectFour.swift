//
//  ConnectFour.swift
//  GTNW Chess — Connect Four: the first game on the BoardGame core. 7x6, drop a disc, four in a row wins.
//

import Foundation

public struct ConnectFour: HeuristicGame {
    public static let cols = 7
    public static let rows = 6

    public typealias Move = Int   // the column a disc is dropped into

    private var cell: [Int8]      // row*cols + col; 0 empty, else player+1
    public private(set) var current: PlayerIndex
    public private(set) var winner: PlayerIndex?
    public private(set) var isOver: Bool

    public var playerCount: Int { 2 }
    public var layout: BoardLayout { BoardLayout(cols: Self.cols, rows: Self.rows) }

    public init() {
        cell = Array(repeating: 0, count: Self.cols * Self.rows)
        current = 0
        winner = nil
        isOver = false
    }

    private func idx(_ c: Int, _ r: Int) -> Int { r * Self.cols + c }

    public func occupant(_ c: Cell) -> PlayerIndex? {
        guard (0..<Self.cols).contains(c.col), (0..<Self.rows).contains(c.row) else { return nil }
        let v = cell[idx(c.col, c.row)]
        return v == 0 ? nil : Int(v) - 1
    }

    /// Lowest empty row in a column (gravity), or nil if the column is full. row 0 = top.
    private func dropRow(_ col: Int) -> Int? {
        for r in stride(from: Self.rows - 1, through: 0, by: -1) where cell[idx(col, r)] == 0 { return r }
        return nil
    }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        return (0..<Self.cols).filter { dropRow($0) != nil }
    }

    public mutating func apply(_ move: Move) {
        guard !isOver, (0..<Self.cols).contains(move), let r = dropRow(move) else { return }
        cell[idx(move, r)] = Int8(current + 1)
        if isFour(col: move, row: r, player: current) {
            winner = current
            isOver = true
        } else if (0..<Self.cols).allSatisfy({ dropRow($0) == nil }) {
            isOver = true   // board full, no winner => draw
        }
        // Turn always passes, even on the winning/terminal move: this keeps the negamax invariant that a
        // child node's `current` is the opponent, so a winning move scores +win rather than -win.
        current = 1 - current
    }

    /// Four in a row through (col,row) for `player`, in any of the four line directions.
    private func isFour(col: Int, row: Int, player: PlayerIndex) -> Bool {
        let me = Int8(player + 1)
        let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
        for (dc, dr) in dirs {
            var count = 1
            for sign in [1, -1] {
                var c = col + dc * sign, r = row + dr * sign
                while (0..<Self.cols).contains(c), (0..<Self.rows).contains(r), cell[idx(c, r)] == me {
                    count += 1
                    c += dc * sign
                    r += dr * sign
                }
            }
            if count >= 4 { return true }
        }
        return false
    }

    public func evaluate(for player: PlayerIndex) -> Double {
        // Sum over every length-4 window: reward windows that are exclusively ours, penalise exclusively theirs,
        // weighted by how filled they are (three-in-a-row counts far more than one).
        let me = Int8(player + 1)
        var score = 0.0
        func window(_ cells: [Int8]) {
            let mine = cells.filter { $0 == me }.count
            let theirs = cells.filter { $0 != 0 && $0 != me }.count
            if mine > 0 && theirs > 0 { return }           // blocked: dead window
            let w = [0.0, 1.0, 10.0, 50.0, 10_000.0]
            if theirs == 0 { score += w[mine] }
            if mine == 0 { score -= w[theirs] }
        }
        // horizontal, vertical, both diagonals
        for r in 0..<Self.rows { for c in 0...(Self.cols - 4) { window((0..<4).map { cell[idx(c + $0, r)] }) } }
        for c in 0..<Self.cols { for r in 0...(Self.rows - 4) { window((0..<4).map { cell[idx(c, r + $0)] }) } }
        for r in 0...(Self.rows - 4) { for c in 0...(Self.cols - 4) { window((0..<4).map { cell[idx(c + $0, r + $0)] }) } }
        for r in 3..<Self.rows { for c in 0...(Self.cols - 4) { window((0..<4).map { cell[idx(c + $0, r - $0)] }) } }
        // small centre-column bias (classic Connect Four heuristic)
        for r in 0..<Self.rows where cell[idx(3, r)] == me { score += 3 }
        return score
    }
}

extension ConnectFour {
    public var name: String { "Connect Four" }
    /// Clicking anywhere in the column drops the disc; the path is the cell it lands in.
    public func shape(of col: Int) -> MoveShape {
        let land = dropRow(col).map { Cell(col, $0) } ?? Cell(col, 0)
        return MoveShape(path: [land], hot: (0..<Self.rows).map { Cell(col, $0) }, text: "column \(col + 1)")
    }
    public func cellStyle(_ cell: Cell) -> CellStyle { .hole }
}
