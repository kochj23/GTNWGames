//
//  GinRummy.swift
//  GTNW Games — two-player Gin Rummy on the BoardGame core.
//
//  Rules: 10 cards each, one upcard starts the discard pile, the rest is the stock. On your turn draw the top of
//  the stock or the top discard, then discard one card (not the one you just took from the pile). Melds are sets
//  (3-4 of a rank) and runs (3+ in a suit, ace low). Deadwood = unmelded cards (A 1, 2-10 face, J Q K 10). With
//  deadwood ≤ 10 after your discard you may knock: the opponent lays off what they can on your melds (done for
//  them, optimally), then the lower deadwood scores the difference. Gin (0 deadwood): +25 and no lay-offs. An
//  undercut (defender ≤ knocker) gives the defender the difference +25. If the stock is down to 2 cards after a
//  discard the hand is a wash. First to 100 wins and gets +100 (no box bonuses); after 15 deals the higher total
//  wins regardless.
//
//  Cells: Cell(k, 0) = seat 0's hand slot k (bottom), Cell(k, 1) = seat 1's (top), k 0...10, shown melds first;
//  Cell(0, 2) = stock, Cell(1, 2) = discard pile. After a hand ends both hands are shown with deadwood marked "•"
//  and laid-off cards "+", and a "next deal" button continues.
//

import Foundation

// MARK: - Cards: 0...51 = suit * 13 + rank; suits ♣ ♦ ♥ ♠, rank 0 = A ... 12 = K (ace low for runs).

fileprivate let gSuitSym = ["♣", "♦", "♥", "♠"]
fileprivate let gRankSym = ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]
fileprivate func gName(_ c: Int) -> String { gRankSym[c % 13] + gSuitSym[c / 13] }
fileprivate func gBit(_ c: Int) -> UInt64 { 1 << UInt64(c) }
fileprivate let gAll: UInt64 = (1 << 52) - 1
fileprivate func gCards(_ m: UInt64) -> [Int] {
    var out: [Int] = []; out.reserveCapacity(m.nonzeroBitCount)
    var x = m
    while x != 0 { out.append(x.trailingZeroBitCount); x &= x - 1 }
    return out
}
fileprivate func gValue(_ c: Int) -> Int { min(c % 13 + 1, 10) }
fileprivate func gSum(_ m: UInt64) -> Int { gCards(m).reduce(0) { $0 + gValue($1) } }

/// Meld arithmetic (static, pure: shared by the rules, the showdown and the AI).
enum GinMelds {
    /// Every set (3 or 4 of a rank) and run (3+ consecutive in a suit) inside `hand`.
    static func melds(_ hand: UInt64) -> [UInt64] {
        var out: [UInt64] = []
        for r in 0..<13 {
            let cs = (0..<4).map { $0 * 13 + r }.filter { hand & gBit($0) != 0 }
            if cs.count == 3 { out.append(cs.reduce(0) { $0 | gBit($1) }) }
            if cs.count == 4 {
                let m = cs.reduce(UInt64(0)) { $0 | gBit($1) }
                out.append(m)
                for c in cs { out.append(m & ~gBit(c)) }
            }
        }
        for s in 0..<4 {
            var r = 0
            while r < 13 {
                guard hand & gBit(s * 13 + r) != 0 else { r += 1; continue }
                var e = r
                while e + 1 < 13 && hand & gBit(s * 13 + e + 1) != 0 { e += 1 }
                if e - r >= 2 {
                    for a in r...(e - 2) { for b in (a + 2)...e {
                        var m: UInt64 = 0
                        for k in a...b { m |= gBit(s * 13 + k) }
                        out.append(m)
                    } }
                }
                r = e + 1
            }
        }
        return out
    }

    /// Minimum deadwood of `hand`.
    static func deadwood(_ hand: UInt64) -> Int {
        let ms = melds(hand)
        if ms.isEmpty { return gSum(hand) }
        return minDW(hand, ms)
    }

    private static func minDW(_ rem: UInt64, _ ms: [UInt64]) -> Int {
        if rem == 0 { return 0 }
        let c = rem.trailingZeroBitCount
        var best = gValue(c) + minDW(rem & ~gBit(c), ms)
        for m in ms where m & gBit(c) != 0 && m & rem == m { best = min(best, minDW(rem & ~m, ms)) }
        return best
    }

    /// Every way to split `hand` into disjoint melds + deadwood (each card either deadwood or in one meld).
    static func arrangements(_ hand: UInt64) -> [[UInt64]] {
        let ms = melds(hand)
        var out: [[UInt64]] = []
        func rec(_ rem: UInt64, _ chosen: [UInt64]) {
            if rem == 0 { out.append(chosen); return }
            let c = rem.trailingZeroBitCount
            rec(rem & ~gBit(c), chosen)
            for m in ms where m & gBit(c) != 0 && m & rem == m { rec(rem & ~m, chosen + [m]) }
        }
        rec(hand, [])
        return out
    }

    /// One minimum-deadwood arrangement (melds).
    static func best(_ hand: UInt64) -> [UInt64] {
        var bestM: [UInt64] = [], bestD = Int.max
        for a in arrangements(hand) {
            let d = gSum(hand & ~a.reduce(0, |))
            if d < bestD { bestD = d; bestM = a }
        }
        return bestM
    }

    /// Lay `cards` off onto `melds` until nothing more fits. Returns (cards left, cards laid off).
    static func layoff(_ cards: UInt64, onto melds: [UInt64]) -> (left: UInt64, laid: UInt64) {
        var ms = melds, left = cards, laid: UInt64 = 0
        var changed = true
        while changed {
            changed = false
            for i in ms.indices {
                let cs = gCards(ms[i])
                let isSet = cs.count >= 2 && cs[0] % 13 == cs[1] % 13
                var fits: [Int] = []
                if isSet {
                    if cs.count == 3 { fits = (0..<4).map { $0 * 13 + cs[0] % 13 } }
                } else {
                    let s = cs[0] / 13, lo = cs.first! % 13, hi = cs.last! % 13
                    if lo > 0 { fits.append(s * 13 + lo - 1) }
                    if hi < 12 { fits.append(s * 13 + hi + 1) }
                }
                for f in fits where left & gBit(f) != 0 {
                    left &= ~gBit(f); laid |= gBit(f); ms[i] |= gBit(f); changed = true
                }
            }
        }
        return (left, laid)
    }

    /// The defender's best result against the knocker's melds: (deadwood, its melds, cards laid off).
    static func defend(_ hand: UInt64, against kMelds: [UInt64]) -> (dw: Int, melds: [UInt64], laid: UInt64) {
        var best = (dw: Int.max, melds: [UInt64](), laid: UInt64(0))
        for a in arrangements(hand) {
            let rest = hand & ~a.reduce(0, |)
            let (left, laid) = layoff(rest, onto: kMelds)
            let d = gSum(left)
            if d < best.dw { best = (d, a, laid) }
        }
        return best
    }

    /// Settle a knock: knocker arranges (min deadwood, then the arrangement that leaves the defender worst off).
    static func settle(knocker kh: UInt64, defender dh: UInt64)
        -> (kdw: Int, ddw: Int, kMelds: [UInt64], dMelds: [UInt64], laid: UInt64) {
        let arrs = arrangements(kh)
        let kdw = arrs.map { gSum(kh & ~$0.reduce(0, |)) }.min() ?? gSum(kh)
        var out = (kdw: kdw, ddw: -1, kMelds: [UInt64](), dMelds: [UInt64](), laid: UInt64(0))
        for a in arrs where gSum(kh & ~a.reduce(0, |)) == kdw {
            if kdw == 0 {
                let dm = best(dh)
                return (0, gSum(dh & ~dm.reduce(0, |)), a, dm, 0)
            }
            let d = defend(dh, against: a)
            if d.dw > out.ddw { out = (kdw, d.dw, a, d.melds, d.laid) }
        }
        return out
    }
}

public struct GinRummy: HeuristicGame {
    /// 0 draw from the stock, 1 take the top discard, 2 next deal, 100 + c discard c, 200 + c knock discarding c.
    public typealias Move = Int
    enum Phase: Sendable { case draw, discard, showdown }

    static let target = 100, maxDeals = 15

    var rng: SeededRNG
    var hands: [UInt64] = [0, 0]
    var stock: [Int] = []
    var pile: [Int] = []
    var phase: Phase = .draw
    var turn = 0
    var dealer = 1
    var deals = 0
    var tookCard = -1
    var known: [UInt64] = [0, 0]        // public: cards a seat took from the pile and still holds
    var discarded: [UInt64] = [0, 0]    // public: everything a seat has discarded this deal
    var stockDraws: [Int] = [0, 0]      // public: stock draws this deal
    public internal(set) var scores = [0, 0]
    var reveal: (melds: [[UInt64]], laid: UInt64)?
    var note: String?
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?

    public var name: String { "Gin Rummy" }
    public var playerCount: Int { 2 }
    public var current: PlayerIndex { turn }

    public init(seed: UInt64) {
        rng = SeededRNG(seed: seed)
        deal()
    }

    /// Test setup: explicit hands, upcard and stock (top of stock = last).
    init(hands: [[Int]], pile: [Int], stock: [Int], turn: Int = 0, scores: [Int] = [0, 0]) {
        rng = SeededRNG(seed: 0)
        self.hands = hands.map { $0.reduce(0) { $0 | gBit($1) } }
        self.pile = pile; self.stock = stock; self.turn = turn; self.scores = scores
        dealer = 1 - turn; deals = 1
    }

    mutating func deal() {
        var deck = Array(0..<52)
        for i in stride(from: 51, to: 0, by: -1) { deck.swapAt(i, Int(rng.next() % UInt64(i + 1))) }
        hands = [deck[0..<10].reduce(0) { $0 | gBit($1) }, deck[10..<20].reduce(0) { $0 | gBit($1) }]
        pile = [deck[20]]
        stock = Array(deck[21...])
        known = [0, 0]; discarded = [0, 0]; stockDraws = [0, 0]
        tookCard = -1; reveal = nil
        phase = .draw
        turn = 1 - dealer
        deals += 1
    }

    // MARK: rules

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        switch phase {
        case .draw: return pile.isEmpty ? [0] : [0, 1]
        case .showdown: return [2]
        case .discard:
            let h = hands[turn]
            let cs = gCards(h).filter { $0 != tookCard }
            return cs.map { 100 + $0 } + cs.filter { GinMelds.deadwood(h & ~gBit($0)) <= 10 }.map { 200 + $0 }
        }
    }

    public mutating func apply(_ move: Move) {
        guard !isOver else { return }
        let t = turn
        switch (phase, move) {
        case (.draw, 0):
            guard let c = stock.popLast() else { return }
            hands[t] |= gBit(c); tookCard = -1; stockDraws[t] += 1; phase = .discard
        case (.draw, 1):
            guard let c = pile.popLast() else { return }
            hands[t] |= gBit(c); tookCard = c; known[t] |= gBit(c); phase = .discard
        case (.showdown, 2):
            dealer = 1 - dealer
            deal()
        case (.discard, 100..<152), (.discard, 200..<252):
            let c = move % 100
            guard hands[t] & gBit(c) != 0, c != tookCard else { return }
            let knock = move >= 200
            if knock && GinMelds.deadwood(hands[t] & ~gBit(c)) > 10 { return }
            hands[t] &= ~gBit(c); pile.append(c); discarded[t] |= gBit(c); known[t] &= ~gBit(c); tookCard = -1
            if knock { settle(knocker: t); return }
            if stock.count <= 2 {
                note = "WASH: stock ran out"
                reveal = ([GinMelds.best(hands[0]), GinMelds.best(hands[1])], 0)
                endHand()
                return
            }
            turn = 1 - t; phase = .draw
        default: return
        }
    }

    mutating func settle(knocker k: Int) {
        let r = GinMelds.settle(knocker: hands[k], defender: hands[1 - k])
        var melds: [[UInt64]] = [[], []]
        melds[k] = r.kMelds; melds[1 - k] = r.dMelds
        reveal = (melds, r.laid)
        let who = ["BLUE", "RED"]
        if r.kdw == 0 {
            scores[k] += r.ddw + 25; note = "GIN \(who[k]) +\(r.ddw + 25)"
        } else if r.ddw <= r.kdw {
            scores[1 - k] += r.kdw - r.ddw + 25; note = "UNDERCUT \(who[1 - k]) +\(r.kdw - r.ddw + 25)"
        } else {
            scores[k] += r.ddw - r.kdw; note = "KNOCK \(who[k]) +\(r.ddw - r.kdw)"
        }
        endHand()
    }

    private mutating func endHand() {
        phase = .showdown
        turn = dealer          // the next deal's first player (dealer alternates)
        if let w = (0..<2).first(where: { scores[$0] >= Self.target }) {
            scores[w] += 100
            isOver = true; winner = w
        } else if deals >= Self.maxDeals {
            isOver = true
            winner = scores[0] == scores[1] ? nil : (scores[0] > scores[1] ? 0 : 1)
        }
    }

    public func shape(of move: Move) -> MoveShape {
        switch move {
        case 0: return MoveShape(path: [Cell(0, 2)], text: "draw")
        case 1: return MoveShape(path: [Cell(1, 2)], text: "take \(gName(pile.last ?? 0))")
        case 2: return MoveShape(path: [], text: "next deal")
        default:
            let c = move % 100
            if move >= 200 {
                let gin = GinMelds.deadwood(hands[turn] & ~gBit(c)) == 0
                return MoveShape(path: [], text: (gin ? "gin " : "knock ") + gName(c))
            }
            return MoveShape(path: [slot(of: c, seat: turn)], text: gName(c))
        }
    }

    // MARK: table

    /// Display order of a hand: melds (best arrangement, or the showdown's), then laid-off cards, then deadwood.
    func order(_ s: Int) -> [Int] {
        let h = hands[s]
        let ms = reveal?.melds[s] ?? GinMelds.best(h)
        var out: [Int] = []
        for m in ms { out += gCards(m) }
        let rest = h & ~ms.reduce(0, |)
        let laid = rest & (reveal?.laid ?? 0)
        out += gCards(laid)
        out += gCards(rest & ~laid).sorted { ($0 % 13, $0) < ($1 % 13, $1) }
        return out
    }
    func slot(of c: Int, seat: Int) -> Cell { Cell(order(seat).firstIndex(of: c) ?? 0, seat) }

    static let cellsAll: [Cell] = (0..<2).flatMap { s in (0..<11).map { Cell($0, s) } } + [Cell(0, 2), Cell(1, 2)]
    public var layout: BoardLayout { BoardLayout(cols: 12, rows: 7, cells: Self.cellsAll) }

    public func point(_ c: Cell) -> (x: Double, y: Double) {
        switch c.row {
        case 0: return (0.5 + Double(c.col), 6)
        case 1: return (0.5 + Double(c.col), 0)
        default: return (c.col == 0 ? 4.5 : 6.5, 3)
        }
    }

    public func occupant(_ cell: Cell) -> PlayerIndex? { nil }
    public func cellStyle(_ cell: Cell) -> CellStyle { cell.row == 2 ? .slot(horizontal: true) : .blank }

    public func card(_ cell: Cell, viewer: PlayerIndex?) -> String? {
        if cell.row == 2 {
            if cell.col == 0 { return stock.isEmpty ? nil : "??" }
            return pile.last.map(gName)
        }
        let s = cell.row
        let o = order(s)
        guard cell.col < o.count else { return nil }
        return viewer == nil || viewer == s || phase == .showdown ? gName(o[cell.col]) : "??"
    }

    /// Showdown only (melds would leak otherwise): "•" deadwood, "+" laid off.
    public func marker(_ cell: Cell) -> String? {
        if cell.row == 2 { return cell.col == 0 ? (stock.isEmpty ? nil : "\(stock.count)") : (pile.isEmpty ? nil : "\(pile.count)") }
        guard phase == .showdown, let r = reveal else { return nil }
        let o = order(cell.row)
        guard cell.col < o.count else { return nil }
        let c = o[cell.col]
        if r.laid & gBit(c) != 0 { return "+" }
        return r.melds[cell.row].reduce(0, |) & gBit(c) == 0 ? "•" : nil
    }

    public func label(_ cell: Cell) -> String? {
        guard cell.row == 2 else { return nil }
        return cell.col == 0 ? "STOCK" : "DISCARD"
    }

    public func score(of player: PlayerIndex) -> Int { scores[player] }

    public var statusNote: String? {
        var s = "DEAL \(deals) · " + (phase == .draw ? "DRAW" : phase == .discard ? "DISCARD" : "HAND OVER")
        if let n = note { s += " · " + n }
        return s
    }

    /// Score difference; ±50 is clearly winning (a game is 100 + a 100 bonus).
    public func evaluate(for player: PlayerIndex) -> Double { Double(scores[player] - scores[1 - player]) }

    // MARK: AI (sees: own hand, the pile, cards the opponent took from the pile, all discards, stock size)

    public func customAI(level: Int) -> Int? {
        var sys = SystemRandomNumberGenerator()
        return aiChoice(level: level, rng: &sys, samples: 200)
    }

    func aiChoice<R: RandomNumberGenerator>(level: Int, rng: inout R, samples: Int) -> Int? {
        let moves = legalMoves()
        guard !moves.isEmpty else { return nil }
        if moves.count == 1 { return 0 }
        let l = min(3, max(0, level))
        let me = turn, opp = 1 - turn
        let h = hands[me]
        let pileMask = pile.reduce(UInt64(0)) { $0 | gBit($1) }
        let unseen = gAll & ~h & ~pileMask & ~known[opp]

        if phase == .draw {
            guard let top = pile.last else { return 0 }
            let now = GinMelds.deadwood(h)
            let withTop = h | gBit(top)
            let takeDW = gCards(h).map { GinMelds.deadwood(withTop & ~gBit($0)) }.min() ?? now
            switch l {
            case 0: return takeDW < now && Bool.random(using: &rng) ? 1 : 0
            case 1: return takeDW < now ? 1 : 0
            default:
                // Compare with the average result of a blind stock draw over the unseen cards.
                let us = gCards(unseen)
                guard !us.isEmpty else { return takeDW < now ? 1 : 0 }
                var tot = 0
                for u in us {
                    let hu = h | gBit(u)
                    tot += gCards(hu).map { GinMelds.deadwood(hu & ~gBit($0)) }.min()!
                }
                let stockDW = Double(tot) / Double(us.count)
                return Double(takeDW) <= stockDW - 1 && takeDW < now ? 1 : 0
            }
        }

        // Discard phase: candidates exclude the card just taken.
        let cands = gCards(h).filter { $0 != tookCard }
        let dw = cands.map { GinMelds.deadwood(h & ~gBit($0)) }
        if l == 0 {
            if let g = cands.indices.first(where: { dw[$0] == 0 }) { return moves.firstIndex(of: 200 + cands[g]) }
            let melded = GinMelds.best(h).reduce(0, |)
            var pool = cands.filter { melded & gBit($0) == 0 }
            if pool.isEmpty { pool = cands }
            let c = pool.randomElement(using: &rng)!
            if GinMelds.deadwood(h & ~gBit(c)) <= 10 && Bool.random(using: &rng) { return moves.firstIndex(of: 200 + c) }
            return moves.firstIndex(of: 100 + c)
        }

        var score = [Double](repeating: 0, count: cands.count)
        for i in cands.indices { score[i] = Double(dw[i]) - Double(gValue(cands[i])) * 0.01 }
        var oppSamples: [UInt64] = []
        if l >= 2 {
            for (i, c) in cands.enumerated() {
                let rest = h & ~gBit(c)
                let base = GinMelds.deadwood(rest)
                var outs = 0
                for u in gCards(unseen) where GinMelds.deadwood(rest | gBit(u)) < base + gValue(u) { outs += 1 }
                score[i] -= Double(outs) * 0.6
                if l == 2 { score[i] += danger(c, opp: opp) }
            }
        }
        if l >= 3 {
            oppSamples = sampleOpponent(opp: opp, unseen: unseen, count: samples, rng: &rng)
            for (i, c) in cands.enumerated() {
                var uses = 0
                for o in oppSamples where GinMelds.deadwood(o | gBit(c)) < GinMelds.deadwood(o) + gValue(c) { uses += 1 }
                score[i] += 10 * Double(uses) / Double(max(1, oppSamples.count))
            }
        }
        let bi = score.indices.min { score[$0] < score[$1] }!
        let c = cands[bi]

        // Knock?
        let ki = dw.indices.min { (dw[$0], score[$0]) < (dw[$1], score[$1]) }!
        if dw[ki] == 0 { return moves.firstIndex(of: 200 + cands[ki]) }
        if dw[ki] <= 10 {
            if l <= 2 {
                if l == 1 || stock.count < 16 || dw[ki] <= 6 { return moves.firstIndex(of: 200 + cands[ki]) }
            } else {
                let kh = h & ~gBit(cands[ki])
                let melds = GinMelds.best(kh)
                var gain = 0.0, under = 0
                for o in oppSamples {
                    let d = GinMelds.defend(o, against: melds).dw
                    if d <= dw[ki] { gain -= Double(dw[ki] - d + 25); under += 1 } else { gain += Double(d - dw[ki]) }
                }
                let n = Double(max(1, oppSamples.count))
                gain /= n
                let pUnder = Double(under) / n
                if (gain > 0 && (pUnder < 0.25 || stock.count < 10)) || (stock.count <= 4 && gain > -10) {
                    return moves.firstIndex(of: 200 + cands[ki])
                }
            }
        }
        return moves.firstIndex(of: 100 + c)
    }

    /// Level 2: a discard next to what the opponent picked up is dangerous, one matching their discards is safe.
    private func danger(_ c: Int, opp: Int) -> Double {
        var d = 0.0
        for k in gCards(known[opp]) {
            if k % 13 == c % 13 { d += 4 }
            if k / 13 == c / 13 && abs(k % 13 - c % 13) <= 2 { d += 3 }
        }
        for k in gCards(discarded[opp]) {
            if k % 13 == c % 13 { d -= 1.5 }
            if k / 13 == c / 13 && abs(k % 13 - c % 13) == 1 { d -= 1 }
        }
        return max(-2, d)
    }

    /// Level 3: plausible opponent hands — the cards they took from the pile plus unseen cards, "drafted" by letting
    /// them keep the best 10 of (10 + their stock draws) as a real player would have.
    private func sampleOpponent<R: RandomNumberGenerator>(opp: Int, unseen: UInt64, count: Int, rng: inout R) -> [UInt64] {
        let size = hands[opp].nonzeroBitCount          // public
        let fixed = known[opp]
        var pool = gCards(unseen)
        let need = size - fixed.nonzeroBitCount
        let extra = min(4, stockDraws[opp], max(0, pool.count - need))
        var out: [UInt64] = []
        guard need >= 0, pool.count >= need else { return [] }
        for _ in 0..<count {
            pool.shuffle(using: &rng)
            var h = fixed
            for c in pool.prefix(need + extra) { h |= gBit(c) }
            for _ in 0..<extra {
                let drop = gCards(h & ~fixed).min { GinMelds.deadwood(h & ~gBit($0)) < GinMelds.deadwood(h & ~gBit($1)) }!
                h &= ~gBit(drop)
            }
            out.append(h)
        }
        return out
    }
}
