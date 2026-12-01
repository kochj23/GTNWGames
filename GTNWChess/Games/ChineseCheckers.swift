//
//  ChineseCheckers.swift
//  GTNW Chess — Chinese checkers (Sternhalma) on the BoardGame core: 121-hole star, 2/3/4/6 players.
//
//  Geometry: cube hex coordinates (x+y+z == 0). The star is the union of two big triangles,
//  {all coords >= -4} and {all coords <= 4}: 91 + 91 - 61 (the shared hexagon) = 121 holes.
//  The six points (arms) are where one coordinate passes 4. Cell(col,row) = (x+8, z+8).
//
//  Rules: a move is either one step to an adjacent empty hole, or a chain of hops, each over ONE adjacent
//  marble (anyone's) into the empty hole straight beyond, never revisiting a hole. Marbles are never captured.
//  You win when your target point (the one opposite your home) is full and at least one marble in it is yours:
//  the common anti-spoiling rule, so an opponent can't block you forever by squatting in your target.
//

import Foundation

public struct ChineseCheckersMove: Hashable, Sendable {
    public var path: [Cell]   // from, then each landing hole (a step has exactly 2 cells)
    public var isHop: Bool
}

public struct ChineseCheckers: HeuristicGame {
    public typealias Move = ChineseCheckersMove

    struct Cube: Hashable { var x: Int, y: Int, z: Int }

    /// Arms in rotational order starting at the BOTTOM of the screen (z >= 5); arm k+3 is opposite arm k.
    /// (axis 0=x 1=y 2=z, sign): a cube is in the arm when sign * coord(axis) >= 5.
    static let arms: [(axis: Int, sign: Int)] = [(2, 1), (1, -1), (0, 1), (2, -1), (1, 1), (0, -1)]
    static let directions = [Cube(x: 1, y: -1, z: 0), Cube(x: 1, y: 0, z: -1), Cube(x: 0, y: 1, z: -1),
                             Cube(x: -1, y: 1, z: 0), Cube(x: -1, y: 0, z: 1), Cube(x: 0, y: -1, z: 1)]
    static let tips: [Cube] = arms.map { a in
        let c = (0..<3).map { $0 == a.axis ? 8 * a.sign : -4 * a.sign }
        return Cube(x: c[0], y: c[1], z: c[2])
    }

    static let cubes: [Cube] = {
        var out: [Cube] = []
        for z in -8...8 { for x in -8...8 {
            let y = -x - z
            let lo = Swift.min(x, y, z), hi = Swift.max(x, y, z)
            if lo >= -4 || hi <= 4 { out.append(Cube(x: x, y: y, z: z)) }
        }}
        return out
    }()
    static let index: [Cube: Int] = Dictionary(uniqueKeysWithValues: cubes.enumerated().map { ($1, $0) })
    static let cellsAll: [Cell] = cubes.map { Cell($0.x + 8, $0.z + 8) }
    /// neighbour[i][d] = index of the hole in direction d from hole i, or -1.
    static let neighbour: [[Int]] = cubes.map { c in directions.map { d in index[Cube(x: c.x + d.x, y: c.y + d.y, z: c.z + d.z)] ?? -1 } }
    static func coord(_ c: Cube, _ axis: Int) -> Int { axis == 0 ? c.x : (axis == 1 ? c.y : c.z) }
    static func inArm(_ c: Cube, _ arm: Int) -> Bool { arms[arm].sign * coord(c, arms[arm].axis) >= 5 }
    static let armHoles: [[Int]] = (0..<6).map { a in cubes.indices.filter { inArm(cubes[$0], a) } }
    static func distance(_ a: Cube, _ b: Cube) -> Int { (abs(a.x - b.x) + abs(a.y - b.y) + abs(a.z - b.z)) / 2 }
    /// Sum of tip distances of a perfectly filled point (1x0 + 2x1 + 3x2 + 4x3).
    static let filledDistance = 20

    /// Home arm per seat for each table size (opposite pairs for 2/4, alternating points for 3).
    public static func seating(_ players: Int) -> [Int] {
        switch players {
        case 3: return [0, 2, 4]
        case 4: return [0, 1, 3, 4]
        case 6: return [0, 1, 2, 3, 4, 5]
        default: return [0, 3]
        }
    }
    /// Turn limit: then the player closest to finishing wins. ponytail: real tables never get near this.
    public static let maxPlies = 1_200

    private var hole: [Int8]   // per hole: -1 empty, else seat
    public let seats: [Int]    // seat -> home arm
    public private(set) var current: PlayerIndex = 0
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?
    public private(set) var plies = 0

    public var name: String { "Chinese Checkers" }
    public var playerCount: Int { seats.count }
    public var layout: BoardLayout { BoardLayout(cols: 17, rows: 17, cells: Self.cellsAll) }
    public var seatNames: [String] {
        let names = ["Solar", "Void", "Crimson", "Verdant", "Azure", "Ivory"]
        return seats.indices.map { names[$0] }
    }

    public init(players: Int = 2) {
        seats = Self.seating(players)
        hole = Array(repeating: -1, count: Self.cubes.count)
        for (seat, arm) in seats.enumerated() { for h in Self.armHoles[arm] { hole[h] = Int8(seat) } }
    }

    /// Test setup: explicit marbles per seat (by Cell).
    public init(players: Int, setup: [Cell: PlayerIndex], current: PlayerIndex = 0) {
        seats = Self.seating(players)
        hole = Array(repeating: -1, count: Self.cubes.count)
        for (c, p) in setup { if let i = Self.holeIndex(c) { hole[i] = Int8(p) } }
        self.current = current
    }

    static func holeIndex(_ c: Cell) -> Int? { index[Cube(x: c.col - 8, y: -(c.col - 8) - (c.row - 8), z: c.row - 8)] }
    public func target(of seat: PlayerIndex) -> Int { (seats[seat] + 3) % 6 }
    public static func holes(ofArm arm: Int) -> [Cell] { armHoles[arm].map { cellsAll[$0] } }

    public func occupant(_ c: Cell) -> PlayerIndex? {
        guard let i = Self.holeIndex(c), hole[i] >= 0 else { return nil }
        return Int(hole[i])
    }

    /// Hex layout: rows are offset by half a hole and squashed by sqrt(3)/2.
    public func point(_ c: Cell) -> (x: Double, y: Double) {
        let x = Double(c.col - 8), z = Double(c.row - 8)
        return (x + z / 2 + 8, z * 0.8660254 + 8)
    }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        return moves(for: current)
    }

    func moves(for seat: PlayerIndex) -> [Move] {
        var out: [Move] = []
        for start in hole.indices where hole[start] == Int8(seat) {
            // steps
            for n in Self.neighbour[start] where n >= 0 && hole[n] < 0 {
                out.append(Move(path: [Self.cellsAll[start], Self.cellsAll[n]], isHop: false))
            }
            // hop chains (BFS gives each landing its shortest chain; the marble has left `start`)
            var prev: [Int: Int] = [start: -1]
            var queue = [start]
            var qi = 0
            while qi < queue.count {
                let at = queue[qi]; qi += 1
                for d in 0..<6 {
                    let over = Self.neighbour[at][d]
                    guard over >= 0, over != start, hole[over] >= 0 else { continue }
                    let land = Self.neighbour[over][d]
                    guard land >= 0, hole[land] < 0, prev[land] == nil else { continue }
                    prev[land] = at
                    queue.append(land)
                    var path = [land]
                    var p = at
                    while p != -1 { path.append(p); p = prev[p]! }
                    out.append(Move(path: path.reversed().map { Self.cellsAll[$0] }, isHop: true))
                }
            }
        }
        return out
    }

    public mutating func apply(_ move: Move) {
        guard !isOver, let a = move.path.first.flatMap(Self.holeIndex), let b = move.path.last.flatMap(Self.holeIndex),
              hole[a] == Int8(current) else { return }
        hole[a] = -1
        hole[b] = Int8(current)
        plies += 1
        if hasWon(current) { isOver = true; winner = current; return }
        if plies >= Self.maxPlies {
            isOver = true
            let rem = seats.indices.map(remaining)
            let best = rem.min()!
            winner = rem.filter { $0 == best }.count == 1 ? rem.firstIndex(of: best) : nil
            return
        }
        // next seat that can move (a fully boxed-in seat passes)
        for k in 1...seats.count {
            let s = (current + k) % seats.count
            if !moves(for: s).isEmpty { current = s; return }
        }
        isOver = true; winner = nil
    }

    func hasWon(_ seat: PlayerIndex) -> Bool {
        let t = Self.armHoles[target(of: seat)]
        return t.allSatisfy { hole[$0] >= 0 } && t.contains { hole[$0] == Int8(seat) }
    }

    /// Total distance still to travel: sum over own marbles of distance to the target tip, minus a filled point's.
    public func remaining(_ seat: PlayerIndex) -> Int {
        let tip = Self.tips[target(of: seat)]
        var sum = 0
        for i in hole.indices where hole[i] == Int8(seat) { sum += Self.distance(Self.cubes[i], tip) }
        return Swift.max(0, sum - Self.filledDistance)
    }

    public func evaluate(for player: PlayerIndex) -> Double {
        // Race: my progress vs the best opponent's, plus a straggler penalty (a marble left behind loses games).
        let tip = Self.tips[target(of: player)]
        var worst = 0
        for i in hole.indices where hole[i] == Int8(player) { worst = Swift.max(worst, Self.distance(Self.cubes[i], tip)) }
        let mine = Double(remaining(player))
        let others = seats.indices.filter { $0 != player }.map { Double(remaining($0)) }
        return (others.min() ?? 0) - mine - 0.6 * Double(worst)
    }

    public func shape(of m: Move) -> MoveShape {
        let name = { (c: Cell) in "\(c.col - 8),\(c.row - 8)" }
        let text = m.isHop ? "hop \(name(m.path.first!)) → \(name(m.path.last!)) (\(m.path.count - 1)×)" : "step \(name(m.path[0])) → \(name(m.path[1]))"
        return MoveShape(path: m.path, text: text)
    }
    public func cellStyle(_ cell: Cell) -> CellStyle { .hole }
    /// 3D robot: marbles are spring-legged Vaulters (they hop).
    public func rank(_ cell: Cell) -> Int { 1 }
    public var pieceStyle: PieceStyle { .sphere }
}
