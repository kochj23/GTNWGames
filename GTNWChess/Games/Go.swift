//
//  Go.swift
//  GTNW Chess — Go on a 9x9 board. Chinese area scoring (stones + surrounded empty points), komi 7.5 for White,
//  captures, no suicide, simple ko. Two consecutive passes end the game; a 300-ply cap scores it as it stands.
//  Seat 0 = Black (moves first), seat 1 = White. The AI is Monte Carlo tree search (UCT + RAVE) with light
//  random playouts on a padded flat board with pseudo-liberty groups.
//
//  Scoring is Tromp-Taylor style: there is no dead-stone negotiation, so dead stones must be captured before
//  both sides pass (the AI does this; it keeps playing while it is behind on the exact count).
//

import Foundation

public struct Go: HeuristicGame {
    public static let n = 9
    public static let komi = 7.5
    public static let plyCap = 300
    /// Moves are 0...80 (row*9 + col, row 0 at the top) and `pass` = 81.
    public typealias Move = Int
    public static let pass = 81

    private var board: [Int8]                 // 81; 0 empty, 1 Black (seat 0), 2 White (seat 1)
    public private(set) var current: PlayerIndex = 0
    public private(set) var winner: PlayerIndex?
    public private(set) var isOver = false
    /// Point that may not be played this turn (simple ko), or -1.
    public private(set) var ko = -1
    /// Consecutive passes so far (2 ends the game).
    public private(set) var passes = 0
    public private(set) var ply = 0
    /// Stones each seat has captured.
    public private(set) var prisoners = [0, 0]
    private var lastPasser: PlayerIndex?

    public var playerCount: Int { 2 }
    public var layout: BoardLayout { BoardLayout(cols: Self.n, rows: Self.n) }

    public init() { board = Array(repeating: 0, count: 81) }

    /// Position setup (tests, puzzles): 9 strings, row 0 first; 'X' Black, 'O' White, anything else empty.
    public init(rows: [String], toMove: PlayerIndex = 0) {
        self.init()
        for (r, line) in rows.prefix(9).enumerated() {
            for (c, ch) in line.prefix(9).enumerated() { board[r * 9 + c] = ch == "X" ? 1 : ch == "O" ? 2 : 0 }
        }
        current = toMove
    }

    // MARK: rules on the plain 81-point board

    static let nbr: [[Int]] = (0..<81).map { i in
        let r = i / 9, c = i % 9
        var a: [Int] = []
        if c > 0 { a.append(i - 1) }
        if c < 8 { a.append(i + 1) }
        if r > 0 { a.append(i - 9) }
        if r < 8 { a.append(i + 9) }
        return a
    }

    static func group(_ b: [Int8], _ i: Int) -> (stones: [Int], libs: Int) {
        let c = b[i]
        var seen = [Bool](repeating: false, count: 81), libSeen = seen
        var stack = [i], stones: [Int] = [], libs = 0
        seen[i] = true
        while let s = stack.popLast() {
            stones.append(s)
            for q in nbr[s] {
                if b[q] == 0 { if !libSeen[q] { libSeen[q] = true; libs += 1 } }
                else if b[q] == c && !seen[q] { seen[q] = true; stack.append(q) }
            }
        }
        return (stones, libs)
    }

    /// Colour `c` plays at empty `i`: the resulting board and the captured points, or nil if it is suicide.
    static func place(_ b: [Int8], _ i: Int, _ c: Int8) -> (board: [Int8], captured: [Int])? {
        var nb = b
        nb[i] = c
        var cap: [Int] = []
        for q in nbr[i] where nb[q] == 3 - c {
            let g = group(nb, q)
            if g.libs == 0 { for s in g.stones { nb[s] = 0 }; cap += g.stones }
        }
        if cap.isEmpty && group(nb, i).libs == 0 { return nil }
        return (nb, cap)
    }

    /// Empty regions with the colours bordering them (bit 1 = Black, bit 2 = White).
    static func regions(_ b: [Int8]) -> [(points: [Int], border: Int)] {
        var seen = [Bool](repeating: false, count: 81)
        var out: [([Int], Int)] = []
        for i in 0..<81 where b[i] == 0 && !seen[i] {
            var stack = [i], pts: [Int] = [], border = 0
            seen[i] = true
            while let s = stack.popLast() {
                pts.append(s)
                for q in nbr[s] {
                    if b[q] == 0 { if !seen[q] { seen[q] = true; stack.append(q) } } else { border |= Int(b[q]) }
                }
            }
            out.append((pts, border))
        }
        return out
    }

    /// Exact Chinese (Tromp-Taylor) area: stones + empty regions reached by only one colour.
    static func exactArea(_ b: [Int8]) -> (black: Int, white: Int) {
        var bl = b.filter { $0 == 1 }.count, wh = b.filter { $0 == 2 }.count
        for r in regions(b) { if r.border == 1 { bl += r.points.count } else if r.border == 2 { wh += r.points.count } }
        return (bl, wh)
    }

    /// Black minus White on the exact count, komi included (> 0 = Black wins).
    var exactMargin: Double {
        let a = Self.exactArea(board)
        return Double(a.black) - Double(a.white) - Self.komi
    }

    /// Area estimate for play in progress: stones, plus enclosed regions of at most 40 points that only one colour
    /// borders, plus open-board points strictly closer (Manhattan, within 2) to one colour. Exact once the game is over.
    func estimatedArea() -> (black: Double, white: Double) {
        if isOver { let a = Self.exactArea(board); return (Double(a.black), Double(a.white) + Self.komi) }
        var bl = Double(board.filter { $0 == 1 }.count), wh = Double(board.filter { $0 == 2 }.count)
        let stones = (0..<81).filter { board[$0] != 0 }
        for reg in Self.regions(board) {
            if reg.points.count <= 40 && (reg.border == 1 || reg.border == 2) {
                if reg.border == 1 { bl += Double(reg.points.count) } else { wh += Double(reg.points.count) }
                continue
            }
            for p in reg.points {
                var db = 99, dw = 99
                for s in stones {
                    let d = abs(s / 9 - p / 9) + abs(s % 9 - p % 9)
                    if board[s] == 1 { db = min(db, d) } else { dw = min(dw, d) }
                }
                if db < dw && db <= 2 { bl += 1 } else if dw < db && dw <= 2 { wh += 1 }
            }
        }
        return (bl, wh + Self.komi)
    }

    // MARK: BoardGame

    public func occupant(_ c: Cell) -> PlayerIndex? {
        guard (0..<9).contains(c.col), (0..<9).contains(c.row) else { return nil }
        let v = board[c.row * 9 + c.col]
        return v == 0 ? nil : Int(v) - 1
    }

    /// Every legal placement in point order, then pass (always last, always legal while the game runs).
    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        let me = Int8(current + 1)
        var out: [Move] = []
        for i in 0..<81 where board[i] == 0 && i != ko {
            if Self.nbr[i].contains(where: { board[$0] == 0 }) || Self.place(board, i, me) != nil { out.append(i) }
        }
        out.append(Self.pass)
        return out
    }

    public mutating func apply(_ move: Move) {
        guard !isOver else { return }
        if move == Self.pass {
            passes += 1
            lastPasser = current
            ko = -1
        } else {
            guard (0..<81).contains(move), board[move] == 0, move != ko,
                  let r = Self.place(board, move, Int8(current + 1)) else { return }
            board = r.board
            prisoners[current] += r.captured.count
            ko = -1
            if r.captured.count == 1 {
                let g = Self.group(board, move)
                if g.stones.count == 1 && g.libs == 1 { ko = r.captured[0] }
            }
            passes = 0
            lastPasser = nil
        }
        ply += 1
        if passes >= 2 || ply >= Self.plyCap {
            isOver = true
            winner = exactMargin > 0 ? 0 : 1      // komi has a half point: never a draw
        }
        current = 1 - current
    }

    public func evaluate(for player: PlayerIndex) -> Double {
        let a = estimatedArea()
        return player == 0 ? a.black - a.white : a.white - a.black
    }
}

extension Go {
    public var name: String { "Go" }
    public var seatNames: [String] { ["Black", "White"] }

    private static let letters = Array("ABCDEFGHJ")   // Go coordinates skip I

    public func shape(of move: Move) -> MoveShape {
        guard move != Self.pass, (0..<81).contains(move) else { return MoveShape(path: [], text: "pass") }
        let r = move / 9, c = move % 9
        let caps = (board[move] == 0 ? Self.place(board, move, Int8(current + 1))?.captured.count : nil) ?? 0
        return MoveShape(path: [Cell(c, r)], text: "\(Self.letters[c])\(9 - r)", isCapture: caps > 0)
    }

    public func cellStyle(_ cell: Cell) -> CellStyle { .point }
    public var pieceStyle: PieceStyle { .stone }

    public var lines: [(Cell, Cell)] {
        var out: [(Cell, Cell)] = []
        for r in 0..<9 { out.append((Cell(0, r), Cell(8, r))) }
        for c in 0..<9 { out.append((Cell(c, 0), Cell(c, 8))) }
        return out
    }

    /// Area estimate (exact once the game is over); White's includes komi, rounded.
    public func score(of player: PlayerIndex) -> Int {
        let a = estimatedArea()
        return Int((player == 0 ? a.black : a.white).rounded())
    }

    public var statusNote: String? {
        if isOver {
            let m = exactMargin
            return String(format: "%@ WINS BY %.1f", m > 0 ? "BLACK" : "WHITE", abs(m))
        }
        if let p = lastPasser { return p == 0 ? "BLACK PASSED" : "WHITE PASSED" }
        if ko >= 0 { return "KO" }
        return nil
    }
}

// MARK: - AI: MCTS (UCT + RAVE) with light random playouts

extension Go {
    /// Level 0 ~200 playouts and picks among the top 5; 1 ~3000 playouts; 2 0.5 s; 3 (Nova) 1.2 s.
    public func customAI(level: Int) -> Int? {
        let moves = legalMoves()
        guard !moves.isEmpty else { return nil }
        let passIdx = moves.count - 1
        if moves.count == 1 { return passIdx }
        let myMargin = current == 0 ? exactMargin : -exactMargin
        // Ending sensibly: the opponent passed (or nothing is left to contest) and we win on the exact count.
        if myMargin > 0 && (passes == 1 || settled) { return passIdx }

        let l = min(3, max(0, level))
        let sims = [200, 3000, 2_000_000, 2_000_000][l]
        let secs = [5.0, 5.0, 0.5, 1.2][l]
        let stats = Self.search(board: board, ko: ko, toMove: current, passes: passes, maxSims: sims, seconds: secs)
        var ranked = stats.sorted { $0.n > $1.n }
        let nonPass = ranked.filter { $0.pt != 0 }
        if l == 0 && !nonPass.isEmpty {
            ranked = [nonPass[Int.random(in: 0..<min(5, nonPass.count))]]
        }
        var pick = ranked.first?.pt ?? 0
        // Never pass while behind if there is anything else to play.
        if pick == 0, let alt = nonPass.first, (ranked[0].q < 0.5 || myMargin < 0) { pick = alt.pt }
        if pick == 0 { return passIdx }
        let i = (pick / 11 - 1) * 9 + (pick % 11 - 1)
        return moves.firstIndex(of: i) ?? passIdx
    }

    /// Nothing left to contest: no empty region touches both colours and no group is in atari.
    var settled: Bool {
        if Self.regions(board).contains(where: { $0.border == 3 }) { return false }
        for i in 0..<81 where board[i] != 0 { if Self.group(board, i).libs < 2 { return false } }
        return true
    }

    /// Runs the search; returns the root's children (padded point, 0 = pass) with visits and win rate.
    static func search(board: [Int8], ko: Int, toMove: PlayerIndex, passes: Int, maxSims: Int,
                       seconds: Double) -> [(pt: Int, n: Float, q: Float)] {
        var rng = UInt64.random(in: 1...UInt64.max)
        var root = Fast(), b = Fast()
        defer { root.free(); b.free() }
        root.load(board, ko: ko, toMove: UInt8(toMove + 1), passes: passes)
        var tree = Tree()
        tree.reserve(1 << 16)
        tree.add(0, 3 - root.toMove, rn: 0, rw: 0)
        tree.expand(0, root)
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(seconds * 1e9)
        var path: [Int] = [], seqP: [Int16] = [], seqC: [UInt8] = []
        path.reserveCapacity(64); seqP.reserveCapacity(400); seqC.reserveCapacity(400)
        var first = [UInt8](repeating: 0, count: Fast.N)
        var sims = 0
        while sims < maxSims {
            if sims & 63 == 0 && DispatchTime.now().uptimeNanoseconds > deadline { break }
            sims += 1
            root.copy(to: &b)
            path.removeAll(keepingCapacity: true); seqP.removeAll(keepingCapacity: true); seqC.removeAll(keepingCapacity: true)
            var node = 0
            path.append(0)
            while tree.fc[node] >= 0 && b.passes < 2 {
                node = tree.select(node)
                let m = Int(tree.mv[node])
                seqP.append(Int16(m)); seqC.append(b.toMove)
                b.play(m)
                path.append(node)
            }
            if b.passes < 2 && tree.n[node] >= 3 {
                tree.expand(node, b)
                node = tree.select(node)
                let m = Int(tree.mv[node])
                seqP.append(Int16(m)); seqC.append(b.toMove)
                b.play(m)
                path.append(node)
            }
            var steps = 0
            while b.passes < 2 && steps < 200 {
                let m = b.randomMove(&rng)
                seqP.append(Int16(m)); seqC.append(b.toMove)
                b.play(m)
                steps += 1
            }
            let win: UInt8 = b.margin() > 0 ? 1 : 2
            for nd in path {
                tree.n[nd] += 1
                if tree.pl[nd] == win { tree.w[nd] += 1 }
            }
            // RAVE / all-moves-as-first: credit each tree node's children played first, later, by that node's mover.
            for k in 0..<Fast.N { first[k] = 0 }
            var i = seqP.count - 1
            while i >= 0 {
                let p = Int(seqP[i])
                if p != 0 { first[p] = seqC[i] }
                if i < path.count {
                    let nd = path[i]
                    let f = Int(tree.fc[nd])
                    if f >= 0 {
                        let tm = 3 - tree.pl[nd]
                        for ch in f..<(f + Int(tree.nc[nd])) {
                            let mp = Int(tree.mv[ch])
                            if mp != 0 && first[mp] == tm {
                                tree.rn[ch] += 1
                                if win == tm { tree.rw[ch] += 1 }
                            }
                        }
                    }
                }
                i -= 1
            }
        }
        let f = Int(tree.fc[0])
        return (f..<(f + Int(tree.nc[0]))).map { ch in
            (Int(tree.mv[ch]), tree.n[ch], tree.n[ch] > 0 ? tree.w[ch] / tree.n[ch] : 0)
        }
    }

    /// Search tree as parallel arrays (struct of arrays, value type: no dynamic exclusivity checks).
    private struct Tree {
        var mv: [Int16] = [], pl: [UInt8] = [], fc: [Int32] = [], nc: [Int16] = []
        var n: [Float] = [], w: [Float] = [], rn: [Float] = [], rw: [Float] = []

        mutating func reserve(_ k: Int) {
            mv.reserveCapacity(k); pl.reserveCapacity(k); fc.reserveCapacity(k); nc.reserveCapacity(k)
            n.reserveCapacity(k); w.reserveCapacity(k); rn.reserveCapacity(k); rw.reserveCapacity(k)
        }

        /// `p` = colour that played `m` to reach this node.
        mutating func add(_ m: Int, _ p: UInt8, rn r: Float, rw x: Float) {
            mv.append(Int16(m)); pl.append(p); fc.append(-1); nc.append(0)
            n.append(0); w.append(0); rn.append(r); rw.append(x)
        }

        mutating func expand(_ node: Int, _ b: Fast) {
            let c = b.toMove
            fc[node] = Int32(mv.count)
            var k = 0
            for j in 0..<b.ec {
                let p = Int(b.empt[j])
                guard !b.isEye(p, c), b.isLegal(p, c) else { continue }
                let r = p / 11, col = p % 11
                let edge = r == 1 || r == 9 || col == 1 || col == 9
                add(p, c, rn: 10, rw: edge ? 3 : 5)        // prior: the first line is usually poor
                k += 1
            }
            add(0, c, rn: 0, rw: 0)                         // pass
            nc[node] = Int16(k + 1)
        }

        func select(_ node: Int) -> Int {
            let f = Int(fc[node]), cnt = Int(nc[node])
            let logN = log(n[node] + 1)
            var best = f, bv = -Float.infinity
            for ch in f..<(f + cnt) {
                let cn = n[ch], crn = rn[ch]
                var v: Float
                if cn == 0 && crn == 0 {
                    v = 1.0
                } else {
                    let q = cn > 0 ? w[ch] / cn : 0
                    let a = crn > 0 ? rw[ch] / crn : 0
                    let beta = crn / (crn + cn + crn * cn / 1000)
                    v = (1 - beta) * q + beta * a + 0.1 * (logN / (cn + 1)).squareRoot()
                }
                if v > bv { bv = v; best = ch }
            }
            return best
        }
    }

    /// Fast playout board: 11x11 padded (border = 3), pseudo-liberty groups as circular linked lists.
    /// Manually managed buffers (call free()); copies share storage, so use copy(to:).
    private struct Fast {
        static let W = 11, N = 121
        var color: UnsafeMutablePointer<UInt8>
        var head, nxt, size, libs, empt, epos, mark, stack: UnsafeMutablePointer<Int16>
        var ec = 0, ko = 0, toMove: UInt8 = 1, passes = 0

        init() {
            color = .allocate(capacity: Self.N)
            head = .allocate(capacity: Self.N); nxt = .allocate(capacity: Self.N); size = .allocate(capacity: Self.N)
            libs = .allocate(capacity: Self.N); empt = .allocate(capacity: Self.N); epos = .allocate(capacity: Self.N)
            mark = .allocate(capacity: Self.N); stack = .allocate(capacity: Self.N)
            color.initialize(repeating: 3, count: Self.N)
            for p in [head, nxt, size, libs, empt, epos, mark, stack] { p.initialize(repeating: 0, count: Self.N) }
        }

        func free() {
            color.deallocate()
            for p in [head, nxt, size, libs, empt, epos, mark, stack] { p.deallocate() }
        }

        func copy(to o: inout Fast) {
            o.color.update(from: color, count: Self.N)
            o.head.update(from: head, count: Self.N); o.nxt.update(from: nxt, count: Self.N)
            o.size.update(from: size, count: Self.N); o.libs.update(from: libs, count: Self.N)
            o.empt.update(from: empt, count: Self.N); o.epos.update(from: epos, count: Self.N)
            o.ec = ec; o.ko = ko; o.toMove = toMove; o.passes = passes
        }

        @inline(__always) static func nb(_ p: Int, _ d: Int) -> Int {
            d == 0 ? p - 1 : d == 1 ? p + 1 : d == 2 ? p - 11 : p + 11
        }

        mutating func load(_ b: [Int8], ko k: Int, toMove t: UInt8, passes ps: Int) {
            ec = 0
            for r in 0..<9 {
                for c in 0..<9 {
                    let p = (r + 1) * 11 + c + 1
                    color[p] = UInt8(b[r * 9 + c])
                    head[p] = Int16(p); nxt[p] = Int16(p); size[p] = 1; libs[p] = 0
                    if color[p] == 0 { empt[ec] = Int16(p); epos[p] = Int16(ec); ec += 1 }
                }
            }
            for p in 0..<Self.N where color[p] == 1 || color[p] == 2 {
                for d in 0..<4 {
                    let q = Self.nb(p, d)
                    if color[q] == color[p] && head[q] != head[p] { merge(Int(head[p]), Int(head[q])) }
                }
            }
            for p in 0..<Self.N where color[p] == 1 || color[p] == 2 {
                for d in 0..<4 where color[Self.nb(p, d)] == 0 { libs[Int(head[p])] += 1 }
            }
            ko = k >= 0 ? (k / 9 + 1) * 11 + k % 9 + 1 : 0
            toMove = t; passes = ps
        }

        mutating func merge(_ a0: Int, _ b0: Int) {
            var a = a0, b = b0
            if size[a] < size[b] { swap(&a, &b) }
            var s = b
            repeat { head[s] = Int16(a); s = Int(nxt[s]) } while s != b
            let t = nxt[a]; nxt[a] = nxt[b]; nxt[b] = t
            size[a] += size[b]; libs[a] += libs[b]
        }

        @inline(__always) func adjCount(_ p: Int, _ h: Int16) -> Int16 {
            var k: Int16 = 0
            for d in 0..<4 { let q = Self.nb(p, d); if (color[q] == 1 || color[q] == 2) && head[q] == h { k += 1 } }
            return k
        }

        func isLegal(_ p: Int, _ c: UInt8) -> Bool {
            if color[p] != 0 || p == ko { return false }
            for d in 0..<4 where color[Self.nb(p, d)] == 0 { return true }
            for d in 0..<4 {
                let q = Self.nb(p, d), cq = color[q]
                if cq == c { if libs[Int(head[q])] > adjCount(p, head[q]) { return true } }
                else if cq == 3 - c { if libs[Int(head[q])] == adjCount(p, head[q]) { return true } }
            }
            return false
        }

        /// A one-point eye of `c`: all neighbours `c` (or edge) and not falsified by enemy diagonals.
        func isEye(_ p: Int, _ c: UInt8) -> Bool {
            for d in 0..<4 { let cq = color[Self.nb(p, d)]; if cq != c && cq != 3 { return false } }
            var bad = 0, edge = 0
            for q in [p - 12, p - 10, p + 10, p + 12] {
                let cq = color[q]
                if cq == 3 { edge = 1 } else if cq == 3 - c { bad += 1 }
            }
            return bad + edge < 2
        }

        @inline(__always) mutating func removeEmpty(_ p: Int) {
            let i = Int(epos[p]); ec -= 1
            let last = empt[ec]; empt[i] = last; epos[Int(last)] = Int16(i)
        }

        mutating func play(_ p: Int) {
            let c = toMove, opp = 3 - c
            toMove = opp
            if p == 0 { passes += 1; ko = 0; return }
            passes = 0
            color[p] = c; head[p] = Int16(p); nxt[p] = Int16(p); size[p] = 1; libs[p] = 0
            removeEmpty(p)
            for d in 0..<4 {
                let q = Self.nb(p, d), cq = color[q]
                if cq == 0 { libs[p] += 1 } else if cq != 3 { libs[Int(head[q])] -= 1 }
            }
            for d in 0..<4 {
                let q = Self.nb(p, d)
                if color[q] == c && head[q] != head[p] { merge(Int(head[p]), Int(head[q])) }
            }
            var captured = 0, capAt = 0
            for d in 0..<4 {
                let q = Self.nb(p, d)
                if color[q] == opp && libs[Int(head[q])] == 0 {
                    captured += Int(size[Int(head[q])]); capAt = q
                    removeGroup(Int(head[q]))
                }
            }
            let h = Int(head[p])
            ko = captured == 1 && size[h] == 1 && libs[h] == 1 ? capAt : 0
        }

        mutating func removeGroup(_ g: Int) {
            var s = g
            repeat {
                color[s] = 0
                empt[ec] = Int16(s); epos[s] = Int16(ec); ec += 1
                for d in 0..<4 {
                    let q = Self.nb(s, d), cq = color[q]
                    if cq == 1 || cq == 2 { libs[Int(head[q])] += 1 }
                }
                s = Int(nxt[s])
            } while s != g
        }

        @inline(__always) static func rand(_ s: inout UInt64) -> UInt64 {
            s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s
        }

        /// A random legal move that does not fill one of our own eyes; 0 (pass) when none exists.
        func randomMove(_ rng: inout UInt64) -> Int {
            let n = ec
            if n == 0 { return 0 }
            let start = Int(Self.rand(&rng) % UInt64(n))
            for i in 0..<n {
                var j = start + i
                if j >= n { j -= n }
                let p = Int(empt[j])
                if !isEye(p, toMove) && isLegal(p, toMove) { return p }
            }
            return 0
        }

        /// Black minus White, exact area, komi included.
        func margin() -> Double {
            var s = 0
            for p in 0..<Self.N { mark[p] = 0; if color[p] == 1 { s += 1 } else if color[p] == 2 { s -= 1 } }
            for p in 0..<Self.N where color[p] == 0 && mark[p] == 0 {
                var sp = 0, cnt = 0, border = 0
                stack[0] = Int16(p); sp = 1; mark[p] = 1
                while sp > 0 {
                    sp -= 1
                    let x = Int(stack[sp]); cnt += 1
                    for d in 0..<4 {
                        let q = Self.nb(x, d), cq = color[q]
                        if cq == 0 { if mark[q] == 0 { mark[q] = 1; stack[sp] = Int16(q); sp += 1 } }
                        else if cq != 3 { border |= Int(cq) }
                    }
                }
                if border == 1 { s += cnt } else if border == 2 { s -= cnt }
            }
            return Double(s) - Go.komi
        }
    }
}
