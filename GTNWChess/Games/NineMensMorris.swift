//
//  NineMensMorris.swift
//  GTNW Chess — Nine Men's Morris on the BoardGame core.
//
//  Board: 24 points on three concentric squares (7x7 grid), joined at the side midpoints.
//  Point index = square*8 + k, square 0 = outer, k = 0..7 clockwise from the top-left corner.
//  Rules: place 9 men each, then slide along a line to an adjacent empty point; a side with exactly 3 men
//  "flies" to any empty point. Closing a mill (three in a line) earns a removal, played as a SEPARATE move by
//  the same player: a man in a mill is protected unless every enemy man is in a mill. A side with 2 men, or
//  with no legal move, loses. 100 plies without a removal is a draw.
//

import Foundation

public struct MorrisMove: Hashable, Sendable {
    /// -1 for a placement or a removal.
    public var from: Int
    /// Destination point, or the enemy point to clear for a removal.
    public var to: Int
    public var isRemoval: Bool
}

public struct NineMensMorris: HeuristicGame {
    public typealias Move = MorrisMove

    public static let drawPlies = 100

    /// Cell of each point on the 7x7 grid (row 0 = top).
    static let cells: [Cell] = (0..<24).map { i in
        let s = i / 8, k = i % 8, lo = s, hi = 6 - s
        let xy: [(Int, Int)] = [(lo, lo), (3, lo), (hi, lo), (hi, 3), (hi, hi), (3, hi), (lo, hi), (lo, 3)]
        return Cell(xy[k].0, xy[k].1)
    }
    static let index: [Cell: Int] = Dictionary(uniqueKeysWithValues: cells.enumerated().map { ($1, $0) })
    static let edges: [(Int, Int)] = {
        var e: [(Int, Int)] = []
        for s in 0..<3 { for k in 0..<8 { e.append((s * 8 + k, s * 8 + (k + 1) % 8)) } }
        for s in 0..<2 { for k in stride(from: 1, to: 8, by: 2) { e.append((s * 8 + k, (s + 1) * 8 + k)) } }
        return e
    }()
    static let adjacent: [[Int]] = (0..<24).map { i in
        edges.compactMap { $0.0 == i ? $0.1 : ($0.1 == i ? $0.0 : nil) }.sorted()
    }
    static let mills: [[Int]] = {
        var m: [[Int]] = []
        for s in 0..<3 { for k in stride(from: 0, to: 8, by: 2) { m.append([s * 8 + k, s * 8 + k + 1, s * 8 + (k + 2) % 8]) } }
        for k in stride(from: 1, to: 8, by: 2) { m.append([k, 8 + k, 16 + k]) }
        return m
    }()
    static let millsAt: [[[Int]]] = (0..<24).map { i in mills.filter { $0.contains(i) } }

    private var board: [Int8]                 // 0 empty, else player+1
    public private(set) var inHand: [Int]
    public private(set) var onBoard: [Int]
    public private(set) var current: PlayerIndex
    /// The side to move has just closed a mill and must now remove an enemy man.
    public private(set) var pendingRemoval: Bool
    public private(set) var pliesSinceRemoval: Int
    public private(set) var isOver: Bool
    public private(set) var winner: PlayerIndex?

    public var playerCount: Int { 2 }
    public var layout: BoardLayout { BoardLayout(cols: 7, rows: 7, cells: Self.cells) }

    public init() {
        board = Array(repeating: 0, count: 24)
        inHand = [9, 9]; onBoard = [0, 0]
        current = 0; pendingRemoval = false; pliesSinceRemoval = 0; isOver = false; winner = nil
    }

    /// Test/scenario setup: `men` maps cells to owners; `inHand` men still to place per side.
    public init(men: [Cell: PlayerIndex], inHand: [Int], current: PlayerIndex, pendingRemoval: Bool = false) {
        self.init()
        for (c, p) in men { if let i = Self.index[c] { board[i] = Int8(p + 1); onBoard[p] += 1 } }
        self.inHand = inHand
        self.current = current
        self.pendingRemoval = pendingRemoval
        if !pendingRemoval && legalMoves().isEmpty { isOver = true; winner = 1 - current }
    }

    public func occupant(_ c: Cell) -> PlayerIndex? {
        guard let i = Self.index[c], board[i] != 0 else { return nil }
        return Int(board[i]) - 1
    }

    private func inMill(_ i: Int, _ b: [Int8]) -> Bool {
        let v = b[i]
        return v != 0 && Self.millsAt[i].contains { m in m.allSatisfy { b[$0] == v } }
    }

    public func men(_ p: PlayerIndex) -> Int { onBoard[p] + inHand[p] }
    private func flying(_ p: PlayerIndex) -> Bool { inHand[p] == 0 && onBoard[p] == 3 }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        let me = Int8(current + 1)
        if pendingRemoval {
            let enemy = Int8(2 - current)
            let theirs = (0..<24).filter { board[$0] == enemy }
            let open = theirs.filter { !inMill($0, board) }
            return (open.isEmpty ? theirs : open).map { MorrisMove(from: -1, to: $0, isRemoval: true) }
        }
        if inHand[current] > 0 {
            return (0..<24).filter { board[$0] == 0 }.map { MorrisMove(from: -1, to: $0, isRemoval: false) }
        }
        var out: [Move] = []
        let fly = flying(current)
        for f in 0..<24 where board[f] == me {
            let targets = fly ? Array(0..<24) : Self.adjacent[f]
            for t in targets where board[t] == 0 { out.append(MorrisMove(from: f, to: t, isRemoval: false)) }
        }
        return out
    }

    public mutating func apply(_ m: Move) {
        guard !isOver else { return }
        let me = current, enemy = 1 - current
        if m.isRemoval {
            board[m.to] = 0
            onBoard[enemy] -= 1
            pendingRemoval = false
            pliesSinceRemoval = 0
            current = enemy
            if men(enemy) < 3 { isOver = true; winner = me; return }
        } else {
            if m.from >= 0 { board[m.from] = 0 } else { inHand[me] -= 1; onBoard[me] += 1 }
            board[m.to] = Int8(me + 1)
            pliesSinceRemoval += 1
            if inMill(m.to, board) && onBoard[enemy] > 0 {
                pendingRemoval = true          // same player removes next
                return
            }
            current = enemy
            if pliesSinceRemoval >= Self.drawPlies { isOver = true; winner = nil; return }
        }
        if legalMoves().isEmpty { isOver = true; winner = 1 - current }   // blocked side loses
    }

    // MARK: - AI

    /// Men difference x100 dominates; then open two-in-a-rows, mobility and a pending removal.
    /// Roughly zero-sum; |value| >= ~200 (two men ahead) is clearly winning.
    public func evaluate(for player: PlayerIndex) -> Double {
        let opp = 1 - player
        var s = 100.0 * Double(men(player) - men(opp))
        if pendingRemoval { s += current == player ? 90 : -90 }
        for m in Self.mills {
            var mine = 0, theirs = 0
            for i in m { if board[i] == Int8(player + 1) { mine += 1 } else if board[i] != 0 { theirs += 1 } }
            if mine == 2 && theirs == 0 { s += 12 }
            if theirs == 2 && mine == 0 { s -= 12 }
            if mine == 3 { s += 6 }
            if theirs == 3 { s -= 6 }
        }
        if inHand[0] == 0 && inHand[1] == 0 {
            func mobility(_ p: Int) -> Int {
                if flying(p) { return 8 }
                var n = 0
                for f in 0..<24 where board[f] == Int8(p + 1) { for t in Self.adjacent[f] where board[t] == 0 { n += 1 } }
                return n
            }
            s += 3.0 * Double(mobility(player) - mobility(opp))
        }
        return s
    }
}

extension NineMensMorris {
    public var name: String { "Nine Men's Morris" }

    static func notation(_ i: Int) -> String {
        let c = cells[i]
        return "\(Character(UnicodeScalar(UInt8(97 + c.col))))\(7 - c.row)"
    }

    public func shape(of m: MorrisMove) -> MoveShape {
        let to = Self.cells[m.to]
        if m.isRemoval { return MoveShape(path: [to], text: "x\(Self.notation(m.to))", isCapture: true) }
        if m.from < 0 { return MoveShape(path: [to], text: Self.notation(m.to)) }
        return MoveShape(path: [Self.cells[m.from], to], text: "\(Self.notation(m.from))-\(Self.notation(m.to))")
    }

    public func cellStyle(_ cell: Cell) -> CellStyle { .point }
    /// 3D robot: men are Bastions (walking forts).
    public func rank(_ cell: Cell) -> Int { 3 }
    public var pieceStyle: PieceStyle { .disc }
    public var lines: [(Cell, Cell)] { Self.edges.map { (Self.cells[$0.0], Self.cells[$0.1]) } }
    /// Men left (on the board plus still in hand).
    public func score(of player: PlayerIndex) -> Int { men(player) }

    public var statusNote: String? {
        if isOver { return nil }
        if pendingRemoval { return "REMOVE AN ENEMY MAN" }
        if inHand[current] > 0 { return "PLACE \(inHand[current]) LEFT" }
        return flying(current) ? "FLY" : "MOVE"
    }
}
