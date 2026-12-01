//
//  Conquest.swift
//  GTNW Chess — Conquest: a small, original territory-conquest wargame ("GTNW in miniature") on the BoardGame core.
//
//  Map: 20 command sectors in 5 theatres on a 14x8 table, each sector one `.node` cell, `lines` = borders
//  (including long sea links: the Bering link ALASKA-KAMCHATKA, the South Atlantic ANDES-CONGO and the Indian Ocean
//  HORN-YOKOSUKA). Owning a whole theatre pays a bonus every turn.
//
//  Turn: REINFORCE (place max(3, sectors/3) + theatre bonuses, one army per move) -> ATTACK (one dice roll per move,
//  from a sector with >= 2 armies to an adjacent enemy one; or "end attacks") -> FORTIFY (one move of all-but-one
//  armies along a chain of own sectors; or "end turn"). Dice: attacker min(3, armies-1), defender min(2, armies),
//  highest dice compared pairwise, ties to the defender. Emptying a sector conquers it: the attacking dice move in.
//  Win by owning every sector; at the ply cap the most sectors wins (a tie is a draw).
//

import Foundation

public enum ConquestMove: Hashable, Sendable {
    case place(Int)                     // one reinforcement onto own sector #i
    case attack(from: Int, to: Int)     // one roll
    case endAttacks
    case fortify(from: Int, to: Int)    // all but one army, along own sectors; ends the turn
    case endTurn
}

public struct Conquest: HeuristicGame {
    public typealias Move = ConquestMove
    public enum Phase: Int, Sendable { case reinforce, attack, fortify }

    /// The last roll, for the status line / commentary.
    public struct Battle: Hashable, Sendable {
        public var from: Int, to: Int
        public var attackDice: [Int], defendDice: [Int]
        public var attackerLost: Int, defenderLost: Int
        public var conquered: Bool
    }

    // MARK: Map

    public static let theatreNames = ["NORTHCOM", "SOUTHCOM", "EUCOM", "AFRICOM", "PACOM"]
    public static let theatreBonus = [3, 2, 5, 3, 3]
    /// (name, col, row, theatre). Row 0 is the top (north); seat 0 sits at the bottom.
    static let map: [(String, Int, Int, Int)] = [
        ("ALASKA", 0, 0, 0), ("DEW LINE", 2, 1, 0), ("GREENLAND", 4, 1, 0), ("NORAD", 2, 3, 0),
        ("CARIBBEAN", 3, 5, 1), ("PANAMA", 1, 6, 1), ("ANDES", 3, 7, 1),
        ("BALTIC", 6, 2, 2), ("KOLA", 8, 1, 2), ("URALS", 10, 2, 2), ("FULDA GAP", 5, 4, 2), ("AEGEAN", 8, 4, 2),
        ("SAHEL", 5, 6, 3), ("SUEZ", 9, 5, 3), ("CONGO", 7, 7, 3), ("HORN OF AFR.", 10, 7, 3),
        ("SIBERIA", 12, 1, 4), ("KAMCHATKA", 13, 0, 4), ("MANCHURIA", 12, 3, 4), ("YOKOSUKA", 13, 5, 4),
    ]
    public static let count = 20
    public static let names: [String] = map.map { $0.0 }
    public static let cells: [Cell] = map.map { Cell($0.1, $0.2) }
    public static let theatre: [Int] = map.map { $0.3 }
    static let members: [[Int]] = (0..<5).map { t in (0..<count).filter { theatre[$0] == t } }
    static let cellIndex: [Cell: Int] = Dictionary(uniqueKeysWithValues: cells.enumerated().map { ($1, $0) })
    static let links: [(Int, Int)] = [
        (0, 1), (0, 3), (1, 2), (1, 3), (0, 17),                  // NORTHCOM + Bering link
        (2, 7),                                                    // GIUK: GREENLAND-BALTIC
        (3, 4), (3, 5), (4, 5), (4, 6), (5, 6),                    // NORAD-SOUTHCOM, SOUTHCOM
        (6, 14),                                                   // South Atlantic: ANDES-CONGO
        (7, 8), (7, 10), (7, 11), (8, 9), (9, 11), (10, 11),       // EUCOM
        (9, 16), (9, 18),                                          // URALS-PACOM
        (10, 12), (11, 13),                                        // EUCOM-AFRICOM
        (12, 13), (12, 14), (13, 15), (14, 15),                    // AFRICOM
        (15, 19),                                                  // Indian Ocean: HORN-YOKOSUKA
        (16, 17), (16, 18), (17, 19), (18, 19),                    // PACOM
    ]
    public static let adjacent: [[Int]] = (0..<count).map { i in
        links.compactMap { $0.0 == i ? $0.1 : ($0.1 == i ? $0.0 : nil) }.sorted()
    }

    public static let maxPlies = 1_500
    public static func startingArmies(_ players: Int) -> Int { [2: 20, 3: 15, 4: 12][players] ?? 20 }

    // MARK: State

    private var owner: [Int]
    private var armies: [Int]
    private var rng: SeededRNG
    public let playerCount: Int
    public private(set) var current: PlayerIndex = 0
    public private(set) var phase: Phase = .reinforce
    public private(set) var reinforcementsLeft = 0
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?
    public private(set) var plies = 0
    public private(set) var lastBattle: Battle?

    public var name: String { "Conquest" }
    public var layout: BoardLayout { BoardLayout(cols: 14, rows: 8, cells: Self.cells) }

    /// Sectors are shuffled with the seed and dealt round-robin; every seat gets the same army total, >= 1 per sector.
    public init(players: Int = 2, seed: UInt64 = 0) {
        let n = [2, 3, 4].contains(players) ? players : 2
        playerCount = n
        rng = SeededRNG(seed: seed)
        var order = Array(0..<Self.count)
        for i in stride(from: Self.count - 1, to: 0, by: -1) {
            let j = Int(rng.next() % UInt64(i + 1))
            order.swapAt(i, j)
        }
        owner = Array(repeating: 0, count: Self.count)
        armies = Array(repeating: 1, count: Self.count)
        for (k, t) in order.enumerated() { owner[t] = k % n }
        for p in 0..<n {
            let own = (0..<Self.count).filter { owner[$0] == p }
            for _ in 0..<(Self.startingArmies(n) - own.count) { armies[own[Int(rng.next() % UInt64(own.count))]] += 1 }
        }
        reinforcementsLeft = income(0)
    }

    /// Test setup: explicit owners and armies per sector (in sector order).
    public init(players: Int, owners: [Int], armies: [Int], current: PlayerIndex = 0, phase: Phase = .reinforce,
                reinforcements: Int? = nil, plies: Int = 0, seed: UInt64 = 0) {
        playerCount = players
        owner = owners
        self.armies = armies
        rng = SeededRNG(seed: seed)
        self.current = current
        self.phase = phase
        self.plies = plies
        reinforcementsLeft = phase == .reinforce ? (reinforcements ?? 0) : 0
        if phase == .reinforce && reinforcements == nil { reinforcementsLeft = income(current) }
    }

    // MARK: Queries

    public func owner(of t: Int) -> Int { owner[t] }
    public func armies(at t: Int) -> Int { armies[t] }
    public func territories(of p: PlayerIndex) -> Int { owner.reduce(0) { $0 + ($1 == p ? 1 : 0) } }
    public func totalArmies(of p: PlayerIndex) -> Int { (0..<Self.count).reduce(0) { $0 + (owner[$1] == p ? armies[$1] : 0) } }
    public func ownsTheatre(_ p: PlayerIndex, _ th: Int) -> Bool { Self.members[th].allSatisfy { owner[$0] == p } }
    public func theatreBonus(of p: PlayerIndex) -> Int { (0..<5).reduce(0) { $0 + (ownsTheatre(p, $1) ? Self.theatreBonus[$1] : 0) } }
    /// Reinforcements at the start of p's turn.
    public func income(_ p: PlayerIndex) -> Int { Swift.max(3, territories(of: p) / 3) + theatreBonus(of: p) }
    public static func index(of cell: Cell) -> Int? { cellIndex[cell] }

    // MARK: Moves

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        let me = current
        switch phase {
        case .reinforce:
            return (0..<Self.count).filter { owner[$0] == me }.map { .place($0) }
        case .attack:
            var out: [Move] = []
            for f in 0..<Self.count where owner[f] == me && armies[f] >= 2 {
                for t in Self.adjacent[f] where owner[t] != me { out.append(.attack(from: f, to: t)) }
            }
            out.append(.endAttacks)
            return out
        case .fortify:
            var out: [Move] = []
            let comp = components(me)
            for f in 0..<Self.count where owner[f] == me && armies[f] >= 2 {
                for t in 0..<Self.count where t != f && comp[t] == comp[f] { out.append(.fortify(from: f, to: t)) }
            }
            out.append(.endTurn)
            return out
        }
    }

    /// Connected-component id per sector over p's own sectors (-1 for others).
    func components(_ p: PlayerIndex) -> [Int] {
        var comp = Array(repeating: -1, count: Self.count)
        var id = 0
        for s in 0..<Self.count where owner[s] == p && comp[s] < 0 {
            var stack = [s]
            comp[s] = id
            while let x = stack.popLast() {
                for y in Self.adjacent[x] where owner[y] == p && comp[y] < 0 { comp[y] = id; stack.append(y) }
            }
            id += 1
        }
        return comp
    }

    public mutating func apply(_ move: Move) {
        guard !isOver else { return }
        plies += 1
        switch move {
        case .place(let t):
            guard phase == .reinforce, owner[t] == current else { return }
            armies[t] += 1
            reinforcementsLeft -= 1
            if reinforcementsLeft <= 0 { reinforcementsLeft = 0; phase = .attack }
        case .attack(let f, let t):
            guard phase == .attack, owner[f] == current, owner[t] != current, armies[f] >= 2 else { return }
            roll(from: f, to: t)
        case .endAttacks:
            phase = .fortify
        case .fortify(let f, let t):
            guard phase == .fortify, owner[f] == current, owner[t] == current, armies[f] >= 2 else { return }
            armies[t] += armies[f] - 1
            armies[f] = 1
            endTurn()
        case .endTurn:
            endTurn()
        }
        if !isOver && plies >= Self.maxPlies {
            isOver = true
            let counts = (0..<playerCount).map(territories)
            let best = counts.max()!
            winner = counts.filter { $0 == best }.count == 1 ? counts.firstIndex(of: best) : nil
        }
    }

    private mutating func roll(from f: Int, to t: Int) {
        let ad = Swift.min(3, armies[f] - 1), dd = Swift.min(2, armies[t])
        let a = (0..<ad).map { _ in Int(rng.next() % 6) + 1 }.sorted(by: >)
        let d = (0..<dd).map { _ in Int(rng.next() % 6) + 1 }.sorted(by: >)
        var aLost = 0, dLost = 0
        for k in 0..<Swift.min(ad, dd) { if a[k] > d[k] { dLost += 1 } else { aLost += 1 } }
        armies[f] -= aLost
        armies[t] -= dLost
        var conquered = false
        if armies[t] == 0 {
            conquered = true
            let moveIn = Swift.min(ad, armies[f] - 1)
            owner[t] = current
            armies[f] -= moveIn
            armies[t] = moveIn
            if territories(of: current) == Self.count { isOver = true; winner = current }
        }
        lastBattle = Battle(from: f, to: t, attackDice: a, defendDice: d, attackerLost: aLost, defenderLost: dLost, conquered: conquered)
    }

    private mutating func endTurn() {
        for k in 1...playerCount {
            let p = (current + k) % playerCount
            if territories(of: p) > 0 { current = p; break }
        }
        phase = .reinforce
        reinforcementsLeft = income(current)
    }

    public func shape(of m: Move) -> MoveShape {
        let n = Self.names, c = Self.cells
        switch m {
        case .place(let t): return MoveShape(path: [c[t]], text: "+1 \(n[t])")
        case .attack(let f, let t): return MoveShape(path: [c[f], c[t]], text: "\(n[f]) → \(n[t])", isCapture: true)
        case .endAttacks: return MoveShape(path: [], text: "end attacks")
        case .fortify(let f, let t): return MoveShape(path: [c[f], c[t]], text: "move \(armies[f] - 1) \(n[f]) → \(n[t])")
        case .endTurn: return MoveShape(path: [], text: "end turn")
        }
    }

    // MARK: Rendering

    public func occupant(_ cell: Cell) -> PlayerIndex? { Self.cellIndex[cell].map { owner[$0] } }
    public func stack(_ cell: Cell) -> Int { Self.cellIndex[cell].map { armies[$0] } ?? 0 }
    public func marker(_ cell: Cell) -> String? { Self.cellIndex[cell].map { "\(armies[$0])" } }
    /// 3D robot by army size: a lone Drone garrison up to a Regent at 13+ armies.
    public func rank(_ cell: Cell) -> Int {
        let n = stack(cell)
        return n >= 13 ? 5 : n >= 9 ? 4 : n >= 6 ? 3 : n >= 4 ? 2 : n >= 2 ? 1 : 0
    }
    public func label(_ cell: Cell) -> String? { Self.cellIndex[cell].map { Self.names[$0] } }
    public func cellStyle(_ cell: Cell) -> CellStyle { .node }
    public var pieceStyle: PieceStyle { .disc }
    public var lines: [(Cell, Cell)] { Self.links.map { (Self.cells[$0.0], Self.cells[$0.1]) } }
    public func score(of player: PlayerIndex) -> Int { territories(of: player) }
    public var statusNote: String? {
        switch phase {
        case .reinforce: return "REINFORCE · \(reinforcementsLeft) LEFT"
        case .attack: return "ATTACK"
        case .fortify: return "FORTIFY"
        }
    }

    // MARK: Evaluation

    func strength(_ p: PlayerIndex) -> Double {
        let terr = territories(of: p)
        guard terr > 0 else { return 0 }
        return Double(terr) + 0.25 * Double(totalArmies(of: p)) + 1.5 * Double(theatreBonus(of: p))
    }

    /// Mine minus the best rival's (sectors + armies/4 + 1.5 x theatre bonus). About +/-10 is clearly winning.
    public func evaluate(for player: PlayerIndex) -> Double {
        if isOver { return winner == nil ? 0 : (winner == player ? 100 : -100) }
        let rivals = (0..<playerCount).filter { $0 != player }.map(strength)
        return strength(player) - (rivals.max() ?? 0)
    }

    // MARK: AI (custom: dice game, no peeking at the seeded RNG)

    /// Exact single-roll outcomes: [attDice][defDice] -> [(attackerLost, defenderLost, probability)].
    static let outcomes: [[[(Int, Int, Double)]]] = (0...3).map { ad in (0...2).map { dd in
        guard ad > 0, dd > 0 else { return [] }
        var counts: [Int: Int] = [:]
        let total = Int(pow(6.0, Double(ad + dd)))
        for code in 0..<total {
            var x = code
            var dice: [Int] = []
            for _ in 0..<(ad + dd) { dice.append(x % 6); x /= 6 }
            let a = dice.prefix(ad).sorted(by: >), d = dice.suffix(dd).sorted(by: >)
            var al = 0
            for k in 0..<Swift.min(ad, dd) where a[k] <= d[k] { al += 1 }
            counts[al, default: 0] += 1
        }
        return counts.keys.sorted().map { al in (al, Swift.min(ad, dd) - al, Double(counts[al]!) / Double(total)) }
    } }

    static let probCap = 40
    /// winTable[a][d]: chance that `a` spare attackers (armies - 1) eventually take a sector held by `d`.
    static let winTable: [[Double]] = {
        let n = probCap
        var p = Array(repeating: Array(repeating: 0.0, count: n + 1), count: n + 1)
        for a in 0...n { for d in 0...n {
            if d == 0 { p[a][d] = 1; continue }
            if a == 0 { p[a][d] = 0; continue }
            var s = 0.0
            for (al, dl, pr) in outcomes[Swift.min(3, a)][Swift.min(2, d)] { s += pr * p[a - al][d - dl] }
            p[a][d] = s
        }}
        return p
    }()

    public static func conquestOdds(spare a: Int, defenders d: Int) -> Double {
        if d <= 0 { return 1 }
        if a <= 0 { return 0 }
        let m = Swift.max(a, d)
        if m <= probCap { return winTable[a][d] }
        return winTable[Swift.max(1, a * probCap / m)][Swift.max(1, d * probCap / m)]
    }

    func enemyNeighbours(_ t: Int) -> [Int] { Self.adjacent[t].filter { owner[$0] != owner[t] } }
    func maxEnemyAdjacent(_ t: Int) -> Int { enemyNeighbours(t).map { armies[$0] }.max() ?? 0 }

    /// How much taking sector n is worth to p (theatre completion, breaking a rival's bonus, eliminating a seat).
    func gain(_ n: Int, for p: PlayerIndex) -> Double {
        let th = Self.theatre[n], mem = Self.members[th]
        let mine = mem.filter { owner[$0] == p }.count
        var g = 1.0
        if mine == mem.count - 1 { g += Double(Self.theatreBonus[th]) }
        else { g += Double(Self.theatreBonus[th]) * Double(mine) / Double(mem.count) * 0.5 }
        let o = owner[n]
        if ownsTheatre(o, th) { g += 0.8 * Double(Self.theatreBonus[th]) }
        if territories(of: o) == 1 { g += 3 }
        if territories(of: p) == Self.count - 1 { g += 100 }
        return g
    }

    public func customAI(level: Int) -> Int? {
        let moves = legalMoves()
        guard !moves.isEmpty else { return nil }
        if moves.count == 1 { return 0 }
        let l = Swift.min(3, Swift.max(0, level))
        var g = SystemRandomNumberGenerator()
        switch phase {
        case .reinforce:
            let t = reinforceTarget(level: l, using: &g)
            return moves.firstIndex(of: .place(t)) ?? 0
        case .attack:
            guard let m = attackChoice(level: l, moves: moves, using: &g) else { return moves.firstIndex(of: .endAttacks) }
            return moves.firstIndex(of: m)
        case .fortify:
            guard let m = fortifyChoice(level: l, moves: moves, using: &g) else { return moves.firstIndex(of: .endTurn) }
            return moves.firstIndex(of: m)
        }
    }

    private func reinforceTarget(level: Int, using g: inout SystemRandomNumberGenerator) -> Int {
        let me = current
        let own = (0..<Self.count).filter { owner[$0] == me }
        let border = own.filter { !enemyNeighbours($0).isEmpty }
        let pool = border.isEmpty ? own : border
        if level == 0 { return (Double.random(in: 0..<1, using: &g) < 0.6 ? pool : own).randomElement(using: &g)! }
        if level == 1 {
            let scored = pool.map { ($0, Double(maxEnemyAdjacent($0) - armies[$0]) + Double.random(in: 0..<2, using: &g)) }
            return scored.max { $0.1 < $1.1 }!.0
        }
        let left = Swift.max(1, reinforcementsLeft)
        var best = pool[0], bestScore = -Double.infinity
        for t in pool {
            let mass = armies[t] + left
            var attack = 0.0
            for n in enemyNeighbours(t) {
                attack = Swift.max(attack, gain(n, for: me) * Self.conquestOdds(spare: mass - 1, defenders: armies[n]))
            }
            // Defence: how much the whole drop here cuts the strongest neighbour's odds of taking t.
            var e = maxEnemyAdjacent(t)
            if level >= 3, let n = enemyNeighbours(t).max(by: { armies[$0] < armies[$1] }) { e += income(owner[n]) / 2 }
            let stakes = 1.0 + (ownsTheatre(me, Self.theatre[t]) ? Double(Self.theatreBonus[Self.theatre[t]]) : 0)
            let defence = stakes * (Self.conquestOdds(spare: e - 1, defenders: armies[t]) - Self.conquestOdds(spare: e - 1, defenders: mass))
            let s = attack + 0.8 * defence + Double.random(in: 0..<0.01, using: &g)
            if s > bestScore { bestScore = s; best = t }
        }
        return best
    }

    private func attackChoice(level: Int, moves: [Move], using g: inout SystemRandomNumberGenerator) -> Move? {
        let me = current
        var best: Move?, bestScore = -Double.infinity
        for m in moves {
            guard case .attack(let f, let t) = m else { continue }
            let a = armies[f] - 1, d = armies[t]
            switch level {
            case 0:
                // Timid: only overwhelming odds, and even then only half the time.
                if a >= 2 * d + 1 && Double.random(in: 0..<1, using: &g) < 0.5 { return m }
            case 1:
                let ratio = Double(a) / Double(d)
                if ratio >= 1.5, ratio > bestScore { bestScore = ratio; best = m }
            default:
                let p = Self.conquestOdds(spare: a, defenders: d)
                let v = gain(t, for: me)
                let threshold = level == 2 ? 0.62 : (v >= 3 ? 0.42 : 0.52)
                guard p >= threshold else { continue }
                let s = p * v - (1 - p) * 0.6
                if s > bestScore { bestScore = s; best = m }
            }
        }
        return best
    }

    private func fortifyChoice(level: Int, moves: [Move], using g: inout SystemRandomNumberGenerator) -> Move? {
        let fort = moves.filter { if case .fortify = $0 { return true }; return false }
        guard !fort.isEmpty else { return nil }
        if level == 0 { return Double.random(in: 0..<1, using: &g) < 0.3 ? fort.randomElement(using: &g) : nil }
        let me = current
        var best: Move?, bestScore = 0.0
        for m in fort {
            guard case .fortify(let f, let t) = m, enemyNeighbours(f).isEmpty, !enemyNeighbours(t).isEmpty else { continue }
            var priority = Double(maxEnemyAdjacent(t) - armies[t]) + 3
            if level >= 2 { priority += enemyNeighbours(t).map { gain($0, for: me) }.max() ?? 0 }
            let s = Double(armies[f] - 1) * Swift.max(0.5, priority)
            if s > bestScore { bestScore = s; best = m }
        }
        return best
    }
}
