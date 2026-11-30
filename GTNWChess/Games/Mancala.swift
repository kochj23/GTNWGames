//
//  Mancala.swift
//  GTNW Chess — Mancala (Kalah 6x4) on the BoardGame core.
//
//  Slots: 0...5 seat 0's pits, 6 seat 0's store, 7...12 seat 1's pits, 13 seat 1's store. Sowing runs up the
//  index (skipping the opponent's store), which on screen is counter-clockwise: seat 0's pits along the bottom
//  left -> right into its store on the right, then seat 1's pits along the top right -> left into its store on
//  the left. Last seed in your own store = another turn; last seed in your own EMPTY pit with seeds opposite =
//  capture both into your store. When either side's pits are all empty, the other side sweeps its pits into its
//  store and the game ends. Most seeds in store wins.
//

import Foundation

public struct Mancala: HeuristicGame {
    public typealias Move = Int   // the slot (0...5 or 7...12) to sow from

    public static let pits = 6
    public static let seedsPerPit = 4

    private var s: [Int8]   // 14 slots (max 48 seeds)
    public private(set) var current: PlayerIndex
    public private(set) var isOver: Bool
    public private(set) var winner: PlayerIndex?
    /// The last move ended in the mover's store, so they move again.
    public private(set) var extraTurn: Bool

    public var playerCount: Int { 2 }

    static func store(_ p: PlayerIndex) -> Int { p == 0 ? 6 : 13 }
    static func pitRange(_ p: PlayerIndex) -> Range<Int> { p == 0 ? 0..<6 : 7..<13 }
    static func owner(_ slot: Int) -> PlayerIndex { slot < 7 ? 0 : 1 }

    /// Slot -> cell on an 8x2 grid: seat 0 pits bottom row cols 1...6, seat 1 pits top row cols 6...1,
    /// seat 0 store (7,1) on the right, seat 1 store (0,0) on the left.
    static let cells: [Cell] = (0..<14).map { i in
        switch i {
        case 0..<6: return Cell(i + 1, 1)
        case 6: return Cell(7, 1)
        case 13: return Cell(0, 0)
        default: return Cell(13 - i, 0)
        }
    }
    static let slotOf: [Cell: Int] = Dictionary(uniqueKeysWithValues: cells.enumerated().map { ($1, $0) })

    public var layout: BoardLayout { BoardLayout(cols: 8, rows: 2, cells: Self.cells) }

    public init() {
        s = Array(repeating: Int8(Self.seedsPerPit), count: 14)
        s[6] = 0; s[13] = 0
        current = 0; isOver = false; winner = nil; extraTurn = false
    }

    /// Test/scenario setup: 14 slot counts in slot order.
    public init(slots: [Int], current: PlayerIndex) {
        self.init()
        s = slots.map { Int8($0) }
        self.current = current
        finishIfEmpty()
    }

    public func seeds(_ slot: Int) -> Int { Int(s[slot]) }
    public func seeds(at cell: Cell) -> Int? { Self.slotOf[cell].map { Int(s[$0]) } }

    /// Seeds are neutral: no cell has an owner.
    public func occupant(_ cell: Cell) -> PlayerIndex? { nil }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        return Self.pitRange(current).filter { s[$0] > 0 }
    }

    /// Sows `slot` on a copy; returns (last slot, seeds captured incl. the landing seed, or 0).
    private static func sow(_ s: inout [Int8], from slot: Int, player: PlayerIndex) -> (last: Int, captured: Int) {
        var n = Int(s[slot]); s[slot] = 0
        var pos = slot
        let skip = store(1 - player)
        while n > 0 {
            pos = (pos + 1) % 14
            if pos == skip { continue }
            s[pos] += 1; n -= 1
        }
        if pitRange(player).contains(pos), s[pos] == 1, s[12 - pos] > 0 {
            let got = Int(s[12 - pos]) + 1
            s[store(player)] += Int8(got)
            s[pos] = 0; s[12 - pos] = 0
            return (pos, got)
        }
        return (pos, 0)
    }

    public mutating func apply(_ move: Move) {
        guard !isOver else { return }
        let last = Self.sow(&s, from: move, player: current).last
        extraTurn = last == Self.store(current)
        if !extraTurn { current = 1 - current }
        finishIfEmpty()
    }

    private mutating func finishIfEmpty() {
        guard Self.pitRange(0).allSatisfy({ s[$0] == 0 }) || Self.pitRange(1).allSatisfy({ s[$0] == 0 }) else { return }
        for p in 0..<2 { for i in Self.pitRange(p) { s[Self.store(p)] += s[i]; s[i] = 0 } }
        isOver = true
        extraTurn = false
        let a = s[6], b = s[13]
        winner = a == b ? nil : (a > b ? 0 : 1)
    }

    /// Store difference (1 per seed) plus a little for seeds still on your side. More than half of the 48 seeds
    /// in store is decisive (+100). Roughly zero-sum; |value| >= ~8 is clearly winning.
    public func evaluate(for player: PlayerIndex) -> Double {
        let opp = 1 - player
        let mine = Int(s[Self.store(player)]), theirs = Int(s[Self.store(opp)])
        var v = Double(mine - theirs)
        let half = Self.pits * Self.seedsPerPit
        if mine > half { v += 100 } else if theirs > half { v -= 100 }
        let side = Self.pitRange(player).reduce(0) { $0 + Int(s[$1]) } - Self.pitRange(opp).reduce(0) { $0 + Int(s[$1]) }
        return v + 0.25 * Double(side)
    }
}

extension Mancala {
    public var name: String { "Mancala" }

    public func shape(of move: Int) -> MoveShape {
        var t = s
        let r = Self.sow(&t, from: move, player: current)
        let pit = Self.cells[move]
        var text = "pit \(move % 7 + 1)"
        if r.captured > 0 { text += " x\(r.captured)" } else if r.last == Self.store(current) { text += " +turn" }
        return MoveShape(path: [pit], hot: [pit], text: text, isCapture: r.captured > 0)
    }

    public func point(_ cell: Cell) -> (x: Double, y: Double) {
        let slot = Self.slotOf[cell] ?? 0
        return (Double(cell.col), slot == 6 || slot == 13 ? 0.5 : Double(cell.row))
    }

    public func cellStyle(_ cell: Cell) -> CellStyle { .pit }
    public var pieceStyle: PieceStyle { .stone }
    public func marker(_ cell: Cell) -> String? { seeds(at: cell).map(String.init) }
    /// Pits numbered 1-6 in each side's sowing order (matches the move text); stores unlabelled.
    public func label(_ cell: Cell) -> String? {
        guard let slot = Self.slotOf[cell], slot != 6, slot != 13 else { return nil }
        return "\(slot % 7 + 1)"
    }
    public func score(of player: PlayerIndex) -> Int { Int(s[Self.store(player)]) }
    public var statusNote: String? { extraTurn && !isOver ? "EXTRA TURN" : nil }
}
