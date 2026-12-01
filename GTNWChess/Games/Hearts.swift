//
//  Hearts.swift
//  GTNW Games — four-player Hearts on the BoardGame core.
//
//  Rules: 13 cards each from a seeded shuffle. Before each hand every seat passes 3 cards (left, right, across,
//  then a no-pass hand, rotating); a seat picks its 3 one click at a time and then the next seat picks. The holder
//  of the 2♣ leads it; follow suit if you can; no hearts or Q♠ on the first trick unless you have nothing else;
//  hearts can't be led until one has been played (unless you hold only hearts). Each heart is 1 point, the Q♠ 13;
//  taking all 26 ("shooting the moon") gives each other seat 26 instead. When someone reaches 100 after a hand the
//  lowest total wins (a tie for lowest plays another hand).
//
//  Seats sit clockwise in play order: 0 bottom (South), 1 left (West), 2 top (North), 3 right (East); "pass left"
//  goes to seat + 1.
//
//  Cells: Cell(k, s) = seat s's hand slot k (0...12, sorted ♣ ♦ ♥ ♠, low to high); Cell(13 + k, s) = seat s's 3
//  pass slots; Cell(s, 4) = the card seat s played to the current trick (the last trick stays on show until the
//  next lead).
//

import Foundation

// MARK: - Cards: 0...51 = suit * 13 + rank; suits ♣ ♦ ♥ ♠, rank 0 = 2 ... 12 = A. Hands are 52-bit masks.

fileprivate let hSuitSym = ["♣", "♦", "♥", "♠"]
fileprivate let hRankSym = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"]
fileprivate func hName(_ c: Int) -> String { hRankSym[c % 13] + hSuitSym[c / 13] }
fileprivate func hBit(_ c: Int) -> UInt64 { 1 << UInt64(c) }
fileprivate func hSuit(_ s: Int) -> UInt64 { UInt64(0x1FFF) << UInt64(s * 13) }
fileprivate let hAll: UInt64 = (1 << 52) - 1
fileprivate let hQS = 49, hKS = 50, hAS = 51
fileprivate func hCards(_ m: UInt64) -> [Int] {
    var out: [Int] = []; out.reserveCapacity(m.nonzeroBitCount)
    var x = m
    while x != 0 { out.append(x.trailingZeroBitCount); x &= x - 1 }
    return out
}
fileprivate func hPoints(_ c: Int) -> Int { c == hQS ? 13 : (c / 13 == 2 ? 1 : 0) }
fileprivate func hHighest(_ m: UInt64) -> Int { 63 - m.leadingZeroBitCount }
fileprivate func hLowest(_ m: UInt64) -> Int { m.trailingZeroBitCount }
fileprivate let hCompass = ["SOUTH", "WEST", "NORTH", "EAST"]

/// Four values, one per seat, stored inline (no heap traffic in AI rollouts).
struct HeartsQuad<T: Sendable>: Sendable {
    var a: T, b: T, c: T, d: T
    init(_ v: T) { a = v; b = v; c = v; d = v }
    subscript(_ s: Int) -> T {
        get { switch s { case 0: return a; case 1: return b; case 2: return c; default: return d } }
        set { switch s { case 0: a = newValue; case 1: b = newValue; case 2: c = newValue; default: d = newValue } }
    }
}

/// One hand of trick play: the part of the state AI rollouts copy and play out.
struct HeartsHand: Sendable {
    var hands = HeartsQuad<UInt64>(0)
    var inTrick = HeartsQuad<Int>(-1)       // card seat s played to the current trick, or -1
    var last = HeartsQuad<Int>(-1)          // the previous trick, for display
    var count = 0                            // cards in the current trick
    var leader = 0
    var turn = 0
    var played: UInt64 = 0                   // every card played this hand (current trick included)
    var broken = false
    var tricks = 0                           // completed tricks
    var taken = HeartsQuad<Int>(0)          // points taken this hand
    var voids = HeartsQuad<UInt8>(0)        // public: suits a seat has shown out of

    var done: Bool { tricks == 13 }

    func legalMask() -> UInt64 {
        let hand = hands[turn]
        if count == 0 {
            if tricks == 0 { return hand & 1 != 0 ? 1 : hand }
            if !broken { let nh = hand & ~hSuit(2); if nh != 0 { return nh } }
            return hand
        }
        let f = hand & hSuit(inTrick[leader] / 13)
        if f != 0 { return f }
        if tricks == 0 { let safe = hand & ~hSuit(2) & ~hBit(hQS); if safe != 0 { return safe } }
        return hand
    }

    mutating func play(_ c: Int) {
        hands[turn] &= ~hBit(c)
        played |= hBit(c)
        if count > 0 { let led = inTrick[leader] / 13; if c / 13 != led { voids[turn] |= UInt8(1 << led) } }
        if c / 13 == 2 { broken = true }
        inTrick[turn] = c
        count += 1
        guard count == 4 else { turn = (turn + 1) % 4; return }
        let led = inTrick[leader] / 13
        var w = leader, pts = 0
        for s in 0..<4 {
            let x = inTrick[s]
            pts += hPoints(x)
            if x / 13 == led && x > inTrick[w] { w = s }
        }
        taken[w] += pts
        last = inTrick
        inTrick = HeartsQuad(-1)
        count = 0
        tricks += 1
        leader = w
        turn = w
    }

    // MARK: heuristic policy (reads only hands[turn] + public state, so it is fair on the real game and on samples)

    func policy(level: Int, moon: Bool = false) -> Int {
        let me = turn, hand = hands[me]
        let legal = legalMask()
        if legal.nonzeroBitCount == 1 { return hLowest(legal) }
        let out = hAll & ~hand & ~played
        if moon { return moonPlay(legal, out) }
        if count == 0 { return lead(level, legal, out) }
        let led = inTrick[leader] / 13
        var win = inTrick[leader], pts = 0
        for s in 0..<4 where inTrick[s] >= 0 {
            let x = inTrick[s]; pts += hPoints(x)
            if x / 13 == led && x > win { win = x }
        }
        let isLast = count == 3
        if legal & hSuit(led) == legal {                       // following suit
            if legal & hBit(hQS) != 0 && win > hQS { return hQS }   // the queen goes under A♠/K♠
            let under = legal & (hBit(win) - 1)
            if isLast && pts == 0 {
                let nq = legal & ~hBit(hQS)
                if nq != 0 { return hHighest(nq) }
            }
            if under != 0 { return hHighest(under) }
            if isLast { let nq = legal & ~hBit(hQS); return nq != 0 ? hHighest(nq) : hHighest(legal) }
            if level >= 2 {
                // Can't duck: if someone may still overtake, stay low; if the trick is mine anyway, shed my top card.
                let low = hLowest(legal)
                if out & hSuit(led) & ~((hBit(low) << 1) - 1) != 0 { return low }
                let nq = legal & ~hBit(hQS)
                return nq != 0 ? hHighest(nq) : low
            }
            return hLowest(legal)
        }
        // Void in the led suit: dump.
        if legal & hBit(hQS) != 0 { return hQS }
        if level >= 2 && out & hBit(hQS) != 0 {
            if legal & hBit(hAS) != 0 { return hAS }
            if legal & hBit(hKS) != 0 { return hKS }
        }
        let hearts = legal & hSuit(2)
        if hearts != 0 { return hHighest(hearts) }
        var best = hLowest(legal), bestScore = -1.0
        for c in hCards(legal) {
            var sc = Double(c % 13)
            if level >= 2 {
                let n = (hand & hSuit(c / 13)).nonzeroBitCount
                if n <= 2 { sc += Double(3 - n) * 2.5 }             // finish voiding a short suit
                if (out & hSuit(c / 13) & (hBit(c) - 1)) == 0 { sc -= 3 }   // lowest out: harmless to keep
            }
            if sc > bestScore { bestScore = sc; best = c }
        }
        return best
    }

    private func lead(_ level: Int, _ legal: UInt64, _ out: UInt64) -> Int {
        let hand = hands[turn]
        if level <= 1 {
            let nh = legal & ~hSuit(2)
            let pool = nh != 0 ? nh : legal
            return hCards(pool).min { ($0 % 13, $0) < ($1 % 13, $1) }!
        }
        var best = hLowest(legal), bestScore = -Double.infinity
        for s in 0..<4 {
            let inSuit = legal & hSuit(s)
            guard inSuit != 0 else { continue }
            let c = hLowest(inSuit)
            let higherOut = (out & hSuit(s) & ~((hBit(c) << 1) - 1)).nonzeroBitCount
            let outIn = (out & hSuit(s)).nonzeroBitCount
            var sc = Double(min(higherOut, 4)) * 2
            if higherOut == 0 { sc -= 8 }
            if outIn == 0 { sc -= 3 }
            for k in 1...3 where voids[(turn + k) % 4] & UInt8(1 << s) != 0 { sc -= 4 }
            if s == 2 { sc -= 1 }
            if s == 3 {
                let qsOut = out & hBit(hQS) != 0
                if hand & hBit(hQS) != 0 { sc -= 10 }
                else if qsOut && hand & (hBit(hKS) | hBit(hAS)) != 0 { sc -= 6 }
                else if qsOut { sc += 3 }
            }
            sc -= Double(c % 13) * 0.3
            if sc > bestScore { bestScore = sc; best = c }
        }
        return best
    }

    /// Shooting the moon: win everything. Lead masters, follow high, discard low non-points.
    private func moonPlay(_ legal: UInt64, _ out: UInt64) -> Int {
        if count == 0 {
            for c in hCards(legal).reversed() where (out & hSuit(c / 13) & ~((hBit(c) << 1) - 1)) == 0 { return c }
            return hHighest(legal)
        }
        let led = inTrick[leader] / 13
        if legal & hSuit(led) == legal { return hHighest(legal) }
        let safe = legal & ~hSuit(2) & ~hBit(hQS)
        let pool = safe != 0 ? safe : legal
        return hCards(pool).min { $0 % 13 < $1 % 13 }!
    }
}

public struct Hearts: HeuristicGame {
    /// A move is a card (0...51) from the hand of the seat to act: passed during the passing phase, played after.
    public typealias Move = Int
    enum Phase: Sendable { case passing, playing }

    var rng: SeededRNG
    var hand = HeartsHand()
    var phase: Phase = .playing
    var passTurn = 0
    var passSel = HeartsQuad<UInt64>(0)       // cards chosen so far (out of the hand)
    var passedCards = HeartsQuad<UInt64>(0)   // what each seat passed this hand (only that seat knows)
    var handNo = 0
    public internal(set) var scores = [0, 0, 0, 0]
    var note: String?
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?

    public var name: String { "Hearts" }
    public var playerCount: Int { 4 }
    public var current: PlayerIndex { phase == .passing ? passTurn : hand.turn }
    /// Seat offset of this hand's pass: left, right, across, none.
    var passDir: Int { [1, 3, 2, 0][handNo % 4] }

    public init(seed: UInt64) {
        rng = SeededRNG(seed: seed)
        deal()
    }

    /// Test setup: explicit 13-card hands (card ids), straight into play or into passing.
    init(hands: [[Int]], handNo: Int = 3, scores: [Int] = [0, 0, 0, 0], seed: UInt64 = 0) {
        rng = SeededRNG(seed: seed)
        self.handNo = handNo
        self.scores = scores
        for s in 0..<4 { hand.hands[s] = hands[s].reduce(0) { $0 | hBit($1) } }
        if passDir == 0 { startPlay() } else { phase = .passing }
    }

    mutating func deal() {
        var deck = Array(0..<52)
        for i in stride(from: 51, to: 0, by: -1) { deck.swapAt(i, Int(rng.next() % UInt64(i + 1))) }
        hand = HeartsHand()
        for s in 0..<4 { hand.hands[s] = deck[(s * 13)..<(s * 13 + 13)].reduce(0) { $0 | hBit($1) } }
        passSel = HeartsQuad(0); passedCards = HeartsQuad(0)
        if passDir == 0 { startPlay() } else { phase = .passing; passTurn = 0 }
    }

    mutating func startPlay() {
        phase = .playing
        let holder = (0..<4).first { hand.hands[$0] & 1 != 0 } ?? 0
        hand.turn = holder; hand.leader = holder
    }

    // MARK: rules

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        return phase == .passing ? hCards(hand.hands[passTurn]) : hCards(hand.legalMask())
    }

    public mutating func apply(_ move: Move) {
        guard !isOver, (0..<52).contains(move) else { return }
        if phase == .passing {
            let p = passTurn
            guard hand.hands[p] & hBit(move) != 0 else { return }
            hand.hands[p] &= ~hBit(move)
            passSel[p] |= hBit(move)
            guard passSel[p].nonzeroBitCount == 3 else { return }
            passTurn += 1
            guard passTurn == 4 else { return }
            for q in 0..<4 { hand.hands[(q + passDir) % 4] |= passSel[q] }
            passedCards = passSel
            passSel = HeartsQuad(0)
            passTurn = 0
            startPlay()
            return
        }
        guard hand.legalMask() & hBit(move) != 0 else { return }
        hand.play(move)
        if hand.done { endHand() }
    }

    mutating func endHand() {
        var pts = (0..<4).map { hand.taken[$0] }
        if let shooter = pts.firstIndex(of: 26) {
            pts = (0..<4).map { $0 == shooter ? 0 : 26 }
            note = "MOON: \(hCompass[shooter])"
        } else {
            note = "LAST HAND " + pts.map(String.init).joined(separator: "·")
        }
        for s in 0..<4 { scores[s] += pts[s] }
        handNo += 1
        if scores.max()! >= 100 {
            let lo = scores.min()!
            if scores.filter({ $0 == lo }).count == 1 { isOver = true; winner = scores.firstIndex(of: lo); return }
        }
        let shown = hand.last
        deal()
        hand.last = shown
    }

    public func shape(of move: Move) -> MoveShape {
        if phase == .passing {
            let k = (hand.hands[passTurn] & (hBit(move) - 1)).nonzeroBitCount
            return MoveShape(path: [Cell(k, passTurn)], text: "pass \(hName(move))")
        }
        let s = hand.turn
        let k = (hand.hands[s] & (hBit(move) - 1)).nonzeroBitCount
        return MoveShape(path: [Cell(k, s)], text: hName(move))
    }

    // MARK: table

    static let cellsAll: [Cell] = (0..<4).flatMap { s in (0..<16).map { Cell($0, s) } } + (0..<4).map { Cell($0, 4) }
    public var layout: BoardLayout { BoardLayout(cols: 17, rows: 17, cells: Self.cellsAll) }

    public func point(_ c: Cell) -> (x: Double, y: Double) {
        if c.row == 4 { return [(8, 10), (6.5, 8), (8, 6), (9.5, 8)][c.col] }
        let k = Double(c.col), s = c.row
        if c.col < 13 {
            switch s {
            case 0: return (2 + k, 16)
            case 1: return (0, 2 + k)
            case 2: return (14 - k, 0)
            default: return (16, 14 - k)
            }
        }
        let p = k - 13
        switch s {
        case 0: return (7 + p, 14.4)
        case 1: return (1.6, 7 + p)
        case 2: return (9 - p, 1.6)
        default: return (14.4, 9 - p)
        }
    }

    public func occupant(_ cell: Cell) -> PlayerIndex? { nil }
    public func cellStyle(_ cell: Cell) -> CellStyle { cell.row == 4 ? .slot(horizontal: true) : .blank }

    public func card(_ cell: Cell, viewer: PlayerIndex?) -> String? {
        if cell.row == 4 {
            let c = hand.count > 0 ? hand.inTrick[cell.col] : hand.last[cell.col]
            return c >= 0 ? hName(c) : nil
        }
        guard (0..<4).contains(cell.row) else { return nil }
        let s = cell.row
        let mine = viewer == nil || viewer == s
        let cs = cell.col < 13 ? hCards(hand.hands[s]) : hCards(passSel[s])
        let k = cell.col < 13 ? cell.col : cell.col - 13
        guard k < cs.count else { return nil }
        return mine ? hName(cs[k]) : "??"
    }

    /// Points taken this hand, under each seat's trick spot.
    public func label(_ cell: Cell) -> String? {
        guard cell.row == 4, phase == .playing || hand.tricks > 0 else { return nil }
        return "\(hand.taken[cell.col])"
    }

    public func score(of player: PlayerIndex) -> Int { scores[player] }

    public var statusNote: String? {
        var s = "HAND \(handNo + 1)"
        if phase == .passing { s += " · PASS " + ["", "LEFT", "ACROSS", "RIGHT"][passDir] }
        else { s += " · TRICK \(min(13, hand.tricks + 1))" + (hand.broken ? " · ♥ BROKEN" : "") }
        if let n = note { s += " · " + n }
        return s
    }

    /// The others' average total minus mine (game score plus points taken this hand); ±30 is clearly winning.
    public func evaluate(for player: PlayerIndex) -> Double {
        let tot = (0..<4).map { Double(scores[$0] + hand.taken[$0]) }
        let others = (tot.reduce(0, +) - tot[player]) / 3
        return others - tot[player]
    }

    // MARK: AI

    public func customAI(level: Int) -> Int? {
        var sys = SystemRandomNumberGenerator()
        return aiChoice(level: level, rng: &sys, maxWorlds: 2000, budget: 0.8)
    }

    /// `budget` nil = exactly `maxWorlds` samples (deterministic for a seeded rng; tests).
    func aiChoice<R: RandomNumberGenerator>(level: Int, rng: inout R, maxWorlds: Int, budget: Double?) -> Int? {
        let moves = legalMoves()
        guard !moves.isEmpty else { return nil }
        if moves.count == 1 { return 0 }
        let l = min(3, max(0, level))
        if l == 0 { return Int.random(in: 0..<moves.count, using: &rng) }
        if phase == .passing { return moves.firstIndex(of: passPick(level: l)) ?? 0 }
        let me = hand.turn
        var view = hand                                     // what `me` can see: other hands blanked
        for s in 0..<4 where s != me { view.hands[s] = 0 }
        if l <= 2 { return moves.firstIndex(of: view.policy(level: l)) ?? 0 }
        return moves.firstIndex(of: monteCarlo(view: view, rng: &rng, maxWorlds: maxWorlds, budget: budget)) ?? 0
    }

    /// Pick the next card to pass (from the cards not yet chosen).
    func passPick(level: Int) -> Int {
        let me = passTurn
        let h = hand.hands[me], all = h | passSel[me]
        let spades = (all & hSuit(3)).nonzeroBitCount
        let moonHand = level >= 3 && Self.moonWorthy(all)
        var best = hLowest(h), bestScore = -Double.infinity
        for c in hCards(h) {
            let r = Double(c % 13), s = c / 13
            var sc = r
            if moonHand {
                sc = -r + (s == 2 ? -20 : 0)
            } else if level == 1 {
                if c == hQS { sc += 30 } else if c == hAS || c == hKS { sc += 20 } else if s == 2 { sc += 3 }
            } else {
                let protected = spades >= 5 && all & hBit(hQS) != 0
                if c == hQS { sc = protected ? -5 : 40 }
                else if c == hAS || c == hKS { sc = protected ? 2 : 25 }
                else if s == 3 { sc = -5 }                          // low spades guard against a passed Q♠
                else if s == 2 { sc = r + (r >= 9 ? 6 : 0) }
                else {
                    let n = (h & hSuit(s)).nonzeroBitCount
                    if n <= 3 { sc += Double(4 - n) * 4 }
                }
            }
            if sc > bestScore { bestScore = sc; best = c }
        }
        return best
    }

    static func moonWorthy(_ h: UInt64) -> Bool {
        let hearts = h & hSuit(2)
        let tops = [12, 11, 10].filter { hearts & hBit(26 + $0) != 0 }.count
        let aces = (0..<4).filter { h & hBit($0 * 13 + 12) != 0 }.count
        let kings = (0..<4).filter { h & hBit($0 * 13 + 11) != 0 }.count
        return hearts.nonzeroBitCount >= 6 && tops >= 2 && aces + kings >= 5
    }

    /// Level 3: sample the unseen cards (consistent with known voids and the cards I passed), play each candidate
    /// out with the level-2 policy for every seat, keep the cheapest. Also tries a moon line when no one else has
    /// points yet.
    private func monteCarlo<R: RandomNumberGenerator>(view: HeartsHand, rng: inout R, maxWorlds: Int, budget: Double?) -> Int {
        let me = view.turn
        let cands = hCards(view.legalMask())
        let start = Date()
        let size = (0..<4).map { hand.hands[$0].nonzeroBitCount }    // hand sizes are public
        let recipient = (me + passDir) % 4
        let known = passedCards[me] & ~view.played
        let pool = hAll & ~view.hands[me] & ~view.played & ~known
        let othersClean = (0..<4).allSatisfy { $0 == me || view.taken[$0] == 0 }
        let tryMoon = othersClean && (view.hands[me] & hSuit(2)).nonzeroBitCount + view.taken[me] / 2 >= 4
        var cost = [Double](repeating: 0, count: cands.count)
        var moonCost = [Double](repeating: 0, count: cands.count)
        var worlds = 0
        while worlds < maxWorlds {
            if let b = budget, worlds >= 8, Date().timeIntervalSince(start) > b { break }
            guard let w = Self.sample(view, me: me, size: size, known: known, recipient: recipient, pool: pool, rng: &rng) else { break }
            for (i, c) in cands.enumerated() {
                cost[i] += Self.rollout(w, me: me, first: c, moon: false)
                if tryMoon { moonCost[i] += Self.rollout(w, me: me, first: c, moon: true) }
            }
            worlds += 1
        }
        var best = 0, bestCost = Double.infinity
        for i in cands.indices {
            var c = cost[i]
            if tryMoon { c = min(c, moonCost[i] + 4 * Double(worlds)) }   // moon lines must clearly pay
            if c < bestCost { bestCost = c; best = i }
        }
        return cands[best]
    }

    private static func rollout(_ w: HeartsHand, me: Int, first: Int, moon: Bool) -> Double {
        var g = w
        g.play(first)
        while !g.done { g.play(g.policy(level: 2, moon: moon && g.turn == me)) }
        var pts = (0..<4).map { g.taken[$0] }
        if let s = pts.firstIndex(of: 26) { pts = (0..<4).map { $0 == s ? 0 : 26 } }
        let others = Double(pts.reduce(0, +) - pts[me]) / 3
        return Double(pts[me]) - others
    }

    /// Deal `pool` to the other seats (to their public hand sizes), respecting voids; known cards go to `recipient`.
    private static func sample<R: RandomNumberGenerator>(_ view: HeartsHand, me: Int, size: [Int], known: UInt64, recipient: Int,
                                                        pool: UInt64, rng: inout R) -> HeartsHand? {
        let cards = hCards(pool)
        for attempt in 0..<30 {
            var w = view
            var need = [0, 0, 0, 0]
            for s in 0..<4 where s != me { w.hands[s] = s == recipient ? known : 0; need[s] = size[s] - w.hands[s].nonzeroBitCount }
            var deck = cards
            deck.shuffle(using: &rng)
            let useVoids = attempt < 25
            func eligible(_ c: Int) -> Int {
                (0..<4).filter { $0 != me && (!useVoids || w.voids[$0] & UInt8(1 << (c / 13)) == 0) }.count
            }
            deck.sort { eligible($0) < eligible($1) }
            var ok = true
            for c in deck {
                var total = 0
                for s in 0..<4 where s != me && need[s] > 0 && (!useVoids || w.voids[s] & UInt8(1 << (c / 13)) == 0) { total += need[s] }
                guard total > 0 else { ok = false; break }
                var r = Int.random(in: 0..<total, using: &rng)
                for s in 0..<4 where s != me && need[s] > 0 && (!useVoids || w.voids[s] & UInt8(1 << (c / 13)) == 0) {
                    if r < need[s] { w.hands[s] |= hBit(c); need[s] -= 1; break }
                    r -= need[s]
                }
            }
            if ok { return w }
        }
        return nil
    }
}
