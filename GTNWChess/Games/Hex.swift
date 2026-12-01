//
//  Hex.swift
//  GTNW Chess — Hex on the BoardGame core: 11x11 rhombus of hexagons. Seat 0 joins the TOP and BOTTOM edges,
//  seat 1 joins LEFT and RIGHT. A full board always has exactly one winner, so there are no draws. No swap rule.
//
//  Geometry: Cell(col,row); a cell touches (c±1,r), (c,r-1), (c+1,r-1), (c-1,r+1), (c,r+1). Drawn skewed
//  (x = col + row/2, y = row·√3/2) so the board is a proper rhombus of touching hexagons.
//
//  AI: Monte Carlo tree search with RAVE (all-moves-as-first) and a bridge-saving playout policy, time-bounded;
//  plus a one-move win/block check. Level 0 is a Dijkstra ("resistance") 1-ply picker with noise.
//

import Foundation

public struct Hex: HeuristicGame {
    public static let n = 11
    public typealias Move = Int   // row * 11 + col

    private var board: [Int8]     // 0 empty, else player + 1
    public private(set) var current: PlayerIndex = 0
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?

    public var name: String { "Hex" }
    public var playerCount: Int { 2 }
    public var layout: BoardLayout { BoardLayout(cols: Self.n, rows: Self.n) }

    public init() { board = Array(repeating: 0, count: Self.n * Self.n) }

    /// Test/scenario setup: exactly these stones, `current` to move (a finished position is detected).
    public init(stones: [Cell: PlayerIndex], current: PlayerIndex) {
        self.init()
        for (c, p) in stones { board[c.row * Self.n + c.col] = Int8(p + 1) }
        self.current = current
        for p in 0..<2 where Self.connects(board, p) { isOver = true; winner = p }
    }

    // MARK: Geometry

    static let neighbours: [[Int]] = (0..<(n * n)).map { i in
        let c = i % n, r = i / n
        return [(c - 1, r), (c + 1, r), (c, r - 1), (c + 1, r - 1), (c - 1, r + 1), (c, r + 1)]
            .filter { $0.0 >= 0 && $0.0 < n && $0.1 >= 0 && $0.1 < n }.map { $0.1 * n + $0.0 }
    }

    /// bridgeVia[x] = (a, b, y): stones a and b form a bridge whose two carrier cells are x and y.
    static let bridgeVia: [[(Int, Int, Int)]] = {
        var out = [[(Int, Int, Int)]](repeating: [], count: n * n)
        for a in 0..<(n * n) {
            let na = Set(neighbours[a])
            for b in (a + 1)..<(n * n) where !na.contains(b) {
                let common = neighbours[b].filter { na.contains($0) }
                if common.count == 2 {
                    out[common[0]].append((a, b, common[1]))
                    out[common[1]].append((a, b, common[0]))
                }
            }
        }
        return out
    }()

    /// Seat 0: row 0 -> row n-1. Seat 1: col 0 -> col n-1.
    @inline(__always) static func isStart(_ i: Int, _ p: Int) -> Bool { p == 0 ? i / n == 0 : i % n == 0 }
    @inline(__always) static func isEnd(_ i: Int, _ p: Int) -> Bool { p == 0 ? i / n == n - 1 : i % n == n - 1 }

    /// Does `p` connect its two edges?
    static func connects(_ b: [Int8], _ p: Int, nbrs: [[Int]] = neighbours) -> Bool {
        let me = Int8(p + 1)
        var seen = [Bool](repeating: false, count: n * n)
        var stack: [Int] = []
        stack.reserveCapacity(n * n)
        for k in 0..<n {
            let i = p == 0 ? k : k * n
            if b[i] == me { seen[i] = true; stack.append(i) }
        }
        while let u = stack.popLast() {
            if isEnd(u, p) { return true }
            for v in nbrs[u] where !seen[v] && b[v] == me { seen[v] = true; stack.append(v) }
        }
        return false
    }

    /// Fewest empty cells `p` still needs to join its edges (own stones free, enemy stones walls): 0-1 BFS.
    static func distance(_ b: [Int8], _ p: Int) -> Int {
        let me = Int8(p + 1), cells = n * n
        var dist = [Int](repeating: Int.max, count: cells)
        var dq = [Int](repeating: 0, count: 2048)
        var head = 1024, tail = 1024
        @inline(__always) func cost(_ i: Int) -> Int { b[i] == me ? 0 : (b[i] == 0 ? 1 : -1) }
        for k in 0..<n {
            let i = p == 0 ? k : k * n, w = cost(i)
            if w < 0 { continue }
            dist[i] = w
            if w == 0 { head -= 1; dq[head] = i } else { dq[tail] = i; tail += 1 }
        }
        var best = Int.max
        while head < tail {
            let u = dq[head]; head += 1
            if isEnd(u, p) { best = Swift.min(best, dist[u]) }
            for v in neighbours[u] {
                let w = cost(v)
                if w < 0 { continue }
                let d = dist[u] + w
                if d < dist[v] {
                    dist[v] = d
                    if w == 0 { head -= 1; dq[head] = v } else { dq[tail] = v; tail += 1 }
                }
            }
        }
        return best == Int.max ? 99 : best
    }

    // MARK: Rules

    public func occupant(_ c: Cell) -> PlayerIndex? {
        guard (0..<Self.n).contains(c.col), (0..<Self.n).contains(c.row) else { return nil }
        let v = board[c.row * Self.n + c.col]
        return v == 0 ? nil : Int(v) - 1
    }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        return board.indices.filter { board[$0] == 0 }
    }

    public mutating func apply(_ move: Move) {
        guard !isOver, board.indices.contains(move), board[move] == 0 else { return }
        board[move] = Int8(current + 1)
        if Self.connects(board, current) { winner = current; isOver = true }
        current = 1 - current
    }

    /// (enemy distance − my distance) × 10, with a half-step tempo for the side to move.
    /// ±30 or more = clearly winning; the winner of a finished game scores ±1000.
    public func evaluate(for player: PlayerIndex) -> Double {
        if isOver { return winner == player ? 1000 : -1000 }
        let me = Double(Self.distance(board, player)), them = Double(Self.distance(board, 1 - player))
        return (them - me) * 10 + (current == player ? 5 : -5)
    }

    // MARK: AI

    public func customAI(level: Int) -> Int? {
        let moves = legalMoves()
        guard !moves.isEmpty else { return nil }
        var sys = SystemRandomNumberGenerator()
        if level <= 0 {
            // 1-ply resistance with noise: random among the 8 best.
            let scored = moves.indices.map { i -> (Int, Int) in
                var b = board; b[moves[i]] = Int8(current + 1)
                return (i, Self.distance(b, 1 - current) - Self.distance(b, current))
            }.sorted { $0.1 > $1.1 }
            return scored.prefix(8).randomElement(using: &sys)!.0
        }
        // Win now; else block a single winning cell of the opponent.
        var threats: [Int] = []
        for (i, m) in moves.enumerated() {
            var b = board
            b[m] = Int8(current + 1)
            if Self.connects(b, current) { return i }
            b[m] = Int8(2 - current)
            if Self.connects(b, 1 - current) { threats.append(i) }
        }
        if threats.count == 1 { return threats[0] }
        let seconds = [0, 0.12, 0.45, 1.0][Swift.min(level, 3)]
        let best = mcts(seconds: seconds, seed: sys.next())
        return moves.firstIndex(of: best)
    }

    private struct Edge {
        var move: Int16, child: Int32 = -1, n: Int32 = 0, an: Int32 = 0, w: Float = 0, aw: Float = 0
    }
    private struct Node { var first: Int, count: Int, toMove: Int8, visits: Int32 = 0 }

    /// RAVE MCTS from the current position for about `seconds`; returns the cell (board index) to play.
    private func mcts(seconds: Double, seed: UInt64) -> Int {
        let nbrs = Self.neighbours, bridges = Self.bridgeVia
        let cells = Self.n * Self.n
        var edges: [Edge] = [], nodes: [Node] = []
        edges.reserveCapacity(400_000)
        let maxEdges = 3_000_000, expandAt: Int32 = 8
        func newNode(_ b: [Int8], _ toMove: Int) -> Int {
            let first = edges.count
            for i in 0..<cells where b[i] == 0 { edges.append(Edge(move: Int16(i))) }
            nodes.append(Node(first: first, count: edges.count - first, toMove: Int8(toMove)))
            return nodes.count - 1
        }
        _ = newNode(board, current)
        var rng = seed | 1
        @inline(__always) func rand(_ k: Int) -> Int {
            rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17
            return Int((rng >> 11) % UInt64(k))
        }
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(seconds * 1e9)
        var path: [(node: Int, edge: Int)] = []
        var empties = [Int](repeating: 0, count: cells)
        var iter = 0
        while true {
            if iter & 63 == 0, DispatchTime.now().uptimeNanoseconds >= deadline, iter > 0 { break }
            iter += 1
            var b = board, p = current, node = 0, last = -1
            path.removeAll(keepingCapacity: true)
            // Selection / expansion
            while true {
                let nd = nodes[node]
                if nd.count == 0 { break }
                var bestE = nd.first, bestV = -Double.infinity
                for e in nd.first..<(nd.first + nd.count) {
                    let ed = edges[e]
                    let n = Double(ed.n), an = Double(ed.an)
                    let v: Double
                    if n + an == 0 { v = 1.0 } else {
                        let beta = an / (an + n + an * n / 1500)
                        let q = n > 0 ? Double(ed.w) / n : 0, qa = an > 0 ? Double(ed.aw) / an : 0
                        v = (1 - beta) * q + beta * qa
                    }
                    if v > bestV { bestV = v; bestE = e }
                }
                path.append((node, bestE))
                let mv = Int(edges[bestE].move)
                b[mv] = Int8(p + 1); p = 1 - p; last = mv
                let child = edges[bestE].child
                if child >= 0 { node = Int(child); continue }
                if edges[bestE].n >= expandAt && edges.count < maxEdges {
                    let c = newNode(b, p)
                    edges[bestE].child = Int32(c)
                }
                break
            }
            // Playout: random fill, but answer an intrusion into one of your bridges.
            var m = 0
            for i in 0..<cells where b[i] == 0 { empties[m] = i; m += 1 }
            if m > 1 { for i in stride(from: m - 1, to: 0, by: -1) { empties.swapAt(i, rand(i + 1)) } }
            var k = 0, left = m
            while left > 0 {
                let me = Int8(p + 1)
                var mv = -1
                if last >= 0 {
                    for (a, c, y) in bridges[last] where b[a] == me && b[c] == me && b[y] == 0 { mv = y; break }
                }
                if mv < 0 {
                    while b[empties[k]] != 0 { k += 1 }
                    mv = empties[k]
                }
                b[mv] = me; last = mv; p = 1 - p; left -= 1
            }
            let winner = Self.connects(b, 0, nbrs: nbrs) ? 0 : 1
            // Backpropagation with AMAF over the final board (every empty cell was played by its final colour).
            for (nodeI, e) in path {
                let mover = Int(nodes[nodeI].toMove), win: Float = winner == mover ? 1 : 0
                nodes[nodeI].visits += 1
                edges[e].n += 1; edges[e].w += win
                let mc = Int8(mover + 1), nd = nodes[nodeI]
                for j in nd.first..<(nd.first + nd.count) where b[Int(edges[j].move)] == mc {
                    edges[j].an += 1; edges[j].aw += win
                }
            }
        }
        let root = nodes[0]
        var best = root.first
        for e in root.first..<(root.first + root.count) where edges[e].n > edges[best].n { best = e }
        return Int(edges[best].move)
    }
}

extension Hex {
    public func shape(of move: Move) -> MoveShape {
        let c = move % Self.n, r = move / Self.n
        return MoveShape(path: [Cell(c, r)], text: "\(Array("abcdefghijk")[c])\(r + 1)")
    }
    public func point(_ c: Cell) -> (x: Double, y: Double) { (Double(c.col) + Double(c.row) * 0.5, Double(c.row) * 0.8660254) }
    public func cellStyle(_ cell: Cell) -> CellStyle { .hex }
    /// 3D robot: stones are Oracles.
    public func rank(_ cell: Cell) -> Int { 2 }
    public var pieceStyle: PieceStyle { .stone }
    public var statusNote: String? { "BLUE joins top–bottom · RED joins left–right" }
}
