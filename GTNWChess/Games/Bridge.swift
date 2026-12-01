//
//  Bridge.swift
//  GTNW Games — Contract Bridge, Chicago (four deals), on the BoardGame core.
//
//  Partnerships: seats 0 + 2 are North-South, seats 1 + 3 East-West. Seats sit clockwise in play order: 0 bottom
//  (South), 1 left (West), 2 top (North), 3 right (East). Deal 1 is dealt by South with nobody vulnerable, deal 2 by
//  West with E-W vulnerable, deal 3 by North with N-S vulnerable, deal 4 by East with both vulnerable. A passed-out
//  deal is redealt by the same dealer.
//
//  Auction: every call is a button ("1♣" … "7NT", "pass", "double", "redouble"). To keep the list short, a bid is
//  offered only if it is legal AND (it is within two levels of the cheapest legal bid, OR it is a game bid — 3NT,
//  4♥, 4♠, 5♣, 5♦ — OR the auction has already reached the four level, after which every legal bid is offered).
//  So slams can't be bid directly from a low auction; you get there through a four-level bid.
//
//  Play: the declarer's left-hand opponent leads; dummy's hand is turned face up for everyone after the opening
//  lead, and the declarer plays it: on dummy's turn `current` is the DECLARER's seat while the legal moves are
//  dummy's cards. Duplicate-style scoring per deal (trick score, overtricks, undertricks, doubled / redoubled,
//  insult, game / part-score / slam bonuses). After four deals the partnership with more points wins; `winner` is
//  seat 0 for N-S and seat 1 for E-W, and `score(of:)` is the partnership total, equal for partners.
//
//  Cells: Cell(k, s) = seat s's hand slot k (0...12, sorted ♣ ♦ ♥ ♠, low to high); Cell(s, 4) = seat s's card in
//  the current trick (the previous trick stays on show until the next lead; during the auction its label is that
//  seat's last call).
//

import Foundation

// MARK: - Cards: 0...51 = suit * 13 + rank; suits ♣ ♦ ♥ ♠ (= strains 0...3, NT = 4), rank 0 = 2 ... 12 = A.

fileprivate let bSuitSym = ["♣", "♦", "♥", "♠", "NT"]
fileprivate let bRankSym = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"]
fileprivate func bName(_ c: Int) -> String { bRankSym[c % 13] + bSuitSym[c / 13] }
fileprivate func bBit(_ c: Int) -> UInt64 { 1 << UInt64(c) }
fileprivate func bSuit(_ s: Int) -> UInt64 { UInt64(0x1FFF) << UInt64(s * 13) }
fileprivate func bAbove(_ c: Int) -> UInt64 { bSuit(c / 13) & ~((bBit(c) << 1) - 1) }
fileprivate let bAll: UInt64 = (1 << 52) - 1
fileprivate func bCards(_ m: UInt64) -> [Int] {
    var out: [Int] = []; out.reserveCapacity(m.nonzeroBitCount)
    var x = m
    while x != 0 { out.append(x.trailingZeroBitCount); x &= x - 1 }
    return out
}
fileprivate func bHigh(_ m: UInt64) -> Int { 63 - m.leadingZeroBitCount }
fileprivate func bLow(_ m: UInt64) -> Int { m.trailingZeroBitCount }
fileprivate func bHCP(_ m: UInt64) -> Int {
    var p = 0
    for s in 0..<4 { for (r, v) in [(12, 4), (11, 3), (10, 2), (9, 1)] where m & bBit(s * 13 + r) != 0 { p += v } }
    return p
}
fileprivate func bLens(_ m: UInt64) -> [Int] { (0..<4).map { (m & bSuit($0)).nonzeroBitCount } }
fileprivate func bBidText(_ b: Int) -> String { "\(b / 5 + 1)" + bSuitSym[b % 5] }
fileprivate let bCompass = ["S", "W", "N", "E"]

/// Calls: 0...34 = bid (level - 1) * 5 + strain, then pass / double / redouble.
fileprivate let bPass = 35, bDouble = 36, bRedouble = 37

struct BridgeQuad<T: Sendable>: Sendable {
    var a: T, b: T, c: T, d: T
    init(_ v: T) { a = v; b = v; c = v; d = v }
    subscript(_ s: Int) -> T {
        get { switch s { case 0: return a; case 1: return b; case 2: return c; default: return d } }
        set { switch s { case 0: a = newValue; case 1: b = newValue; case 2: c = newValue; default: d = newValue } }
    }
}

/// The card play of one deal (what AI samples copy and play out).
struct BridgePlay: Sendable {
    var hands = BridgeQuad<UInt64>(0)
    var inTrick = BridgeQuad<Int>(-1)
    var last = BridgeQuad<Int>(-1)
    var count = 0
    var leader = 0
    var turn = 0
    var trump = 4
    var declarer = 0
    var played: UInt64 = 0
    var playedBy = BridgeQuad<UInt64>(0)   // public: what each seat has played
    var tricks = 0
    var won0 = 0, won1 = 0                  // tricks by N-S (side 0) and E-W (side 1)
    var voids = BridgeQuad<UInt8>(0)       // public
    var leads = BridgeQuad<UInt8>(0)       // public: suits each seat has led

    var dummy: Int { (declarer + 2) % 4 }
    var done: Bool { tricks == 13 }
    var dummyShown: Bool { tricks > 0 || count > 0 }
    var declTricks: Int { declarer % 2 == 0 ? won0 : won1 }

    func legalMask() -> UInt64 {
        let hand = hands[turn]
        guard count > 0 else { return hand }
        let f = hand & bSuit(inTrick[leader] / 13)
        return f != 0 ? f : hand
    }

    /// Seat currently winning the trick (count > 0).
    func winning() -> Int {
        var w = leader
        for k in 1..<count { let s = (leader + k) % 4; if beats(inTrick[s], inTrick[w]) { w = s } }
        return w
    }
    func beats(_ c: Int, _ cur: Int) -> Bool {
        if c / 13 == cur / 13 { return c > cur }
        return trump < 4 && c / 13 == trump
    }

    mutating func play(_ c: Int) {
        hands[turn] &= ~bBit(c)
        played |= bBit(c)
        playedBy[turn] |= bBit(c)
        if count == 0 { leads[turn] |= UInt8(1 << (c / 13)) }
        else { let led = inTrick[leader] / 13; if c / 13 != led { voids[turn] |= UInt8(1 << led) } }
        inTrick[turn] = c
        count += 1
        guard count == 4 else { turn = (turn + 1) % 4; return }
        let w = winning()
        if w % 2 == 0 { won0 += 1 } else { won1 += 1 }
        last = inTrick
        inTrick = BridgeQuad(-1)
        count = 0
        tricks += 1
        leader = w
        turn = w
    }

    // MARK: card-play policy (levels 1-2). Reads only what the seat deciding can see: its own hand, dummy once it
    // is face up, and (for the declarer side) both of its hands. Everything else is "out".

    func policy(level: Int, partnerSuit: Int? = nil) -> Int {
        let s = turn, hand = hands[s]
        let legal = legalMask()
        if legal.nonzeroBitCount == 1 { return bLow(legal) }
        let declSide = s % 2 == declarer % 2
        let partner = (s + 2) % 4
        let ours = hand | (declSide && dummyShown ? hands[partner] : 0)
        let visible = ours | (dummyShown ? hands[dummy] : 0)
        let out = bAll & ~played & ~visible
        let threats = bAll & ~played & ~ours            // cards that might beat ours
        func master(_ c: Int) -> Bool { threats & bAbove(c) == 0 }
        func higherThreats(_ c: Int) -> Int { (threats & bAbove(c)).nonzeroBitCount }

        if count == 0 { return lead(level, legal, ours, out, threats, partnerSuit: partnerSuit) }

        let led = inTrick[leader] / 13
        let w = winning(), cur = inTrick[w]
        let partnerWinning = w == partner
        let following = legal & bSuit(led) == legal
        let toCome = 3 - count                           // players after me
        let lastSeat = (s + 1) % 4                       // next to play (if any)

        // Partner already has it: play low.
        if partnerWinning {
            var safe = master(cur) || toCome == 0
            if toCome == 1 && lastSeat == dummy && dummyShown && !declSide {
                // Dummy plays last and we can see it: is partner's card beaten by anything dummy can play?
                let dh = hands[dummy]
                let dFollow = dh & bSuit(led)
                if dFollow != 0 { safe = !beats(bHigh(dFollow), cur) }
                else { safe = trump == 4 || dh & bSuit(trump) == 0 || cur / 13 == trump && !beats(bHigh(dh & bSuit(trump)), cur) }
            }
            if safe || (level <= 1 && count == 2 && cur % 13 >= 9) { return following ? bLow(legal) : discard(level, legal, ours) }
        }

        let winners = bCards(legal).filter { beats($0, cur) }
        if !following {
            // Void: ruff with the cheapest trump that wins (if the opponents are winning), else discard.
            let ruffs = winners.filter { $0 / 13 == trump }
            if !partnerWinning, let r = ruffs.first {
                if level <= 1 || toCome == 0 { return r }
                // Over-ruff risk: a later opponent also void with trumps out — ruff higher if we can still win cheaply.
                return ruffs.first { master($0) || higherThreats($0) == 0 } ?? r
            }
            return discard(level, legal, ours)
        }

        switch count {
        case 1:   // second hand: low, but cover an honour with an honour (level 2)
            if level >= 2 && cur % 13 >= 9, let c = winners.first, !partnerWinning {
                if toCome >= 1 && lastSeat == dummy && dummyShown && !declSide {
                    // Dummy (4th) will play over us if it can: cover only with a card dummy can't beat.
                    let df = hands[dummy] & bSuit(led)
                    if let c2 = winners.first(where: { df & bAbove($0) == 0 }) { return c2 }
                    return bLow(legal)
                }
                return c
            }
            return bLow(legal)
        case 2:   // third hand
            if winners.isEmpty { return bLow(legal) }
            if level <= 1 { return winners.last! }
            if lastSeat == dummy && dummyShown && !declSide {
                let df = hands[dummy] & bSuit(led)
                if df == 0 { return winners.first! }
                return winners.first { $0 > bHigh(df) } ?? bLow(legal)
            }
            if declSide {
                // Finesse-friendly: the cheapest card with at most one outstanding higher card.
                return winners.first { higherThreats($0) <= 1 } ?? winners.first { master($0) } ?? bLow(legal)
            }
            // Defender: cheapest of equals with my best card.
            var c = winners.last!
            for x in winners.reversed() {
                let between = bAbove(x) & ~bAbove(c) & ~bBit(c)
                if between & ~hand & ~played != 0 { break }
                c = x
            }
            return c
        default:  // fourth hand: win as cheaply as possible, or play low
            return winners.first ?? bLow(legal)
        }
    }

    private func discard(_ level: Int, _ legal: UInt64, _ ours: UInt64) -> Int {
        let threats = bAll & ~played & ~ours
        var best = bLow(legal), bestScore = Double.infinity
        for c in bCards(legal) {
            let suit = c / 13
            var sc = Double(c % 13)
            if suit == trump { sc += 30 }
            if level >= 2 {
                if threats & bAbove(c) == 0 { sc += 20 }                     // a winner: keep it
                let len = (hands[turn] & bSuit(suit)).nonzeroBitCount
                sc -= Double(len) * 0.5
                // Keep a guard on an honour: don't bare K-x, Q-x-x.
                let honours = hands[turn] & bSuit(suit) & ~((bBit(suit * 13 + 10)) - 1)
                if honours != 0 && len <= 3 { sc += 6 }
            } else {
                sc -= Double((legal & bSuit(suit)).nonzeroBitCount) * 0.3
            }
            if sc < bestScore { bestScore = sc; best = c }
        }
        return best
    }

    private func lead(_ level: Int, _ legal: UInt64, _ ours: UInt64, _ out: UInt64, _ threats: UInt64, partnerSuit: Int?) -> Int {
        let s = turn
        let declSide = s % 2 == declarer % 2
        let partner = (s + 2) % 4
        func master(_ c: Int) -> Bool { threats & bAbove(c) == 0 }
        let trumpsOut = trump < 4 ? (out & bSuit(trump)).nonzeroBitCount : 0

        if declSide {
            // 1. Draw trumps with masters (level 2: also with low trumps when we hold a big majority).
            if trump < 4 && trumpsOut > 0 {
                let t = legal & bSuit(trump)
                if t != 0 {
                    if master(bHigh(t)) { return bHigh(t) }
                    if level >= 2 && (ours & bSuit(trump)).nonzeroBitCount >= 2 * trumpsOut + 2 { return bLow(t) }
                }
            }
            // 2. Cash a master in a suit the defenders still follow (or any once trumps are drawn / in NT).
            let oppVoid = voids[(s + 1) % 4] | voids[(s + 3) % 4]
            for su in [3, 2, 1, 0] where su != trump {
                let mine = legal & bSuit(su)
                guard mine != 0, master(bHigh(mine)) else { continue }
                if trumpsOut > 0 && oppVoid & UInt8(1 << su) != 0 { continue }   // they would ruff it
                return bHigh(mine)
            }
            if level >= 2 {
                let other = hands[partner]
                // 3. Ruff a loser in the other hand: lead a suit it is void in while it has trumps.
                if trump < 4 && other & bSuit(trump) != 0 {
                    for su in 0..<4 where su != trump && other & bSuit(su) == 0 && legal & bSuit(su) != 0 {
                        return bLow(legal & bSuit(su))
                    }
                }
                // 4. Finesse: lead low toward a tenace (a master plus a card with exactly one higher threat).
                for su in 0..<4 where legal & bSuit(su) != 0 {
                    let o = other & bSuit(su)
                    guard o.nonzeroBitCount >= 2 else { continue }
                    let tenace = bCards(o).contains { (threats & bAbove($0)).nonzeroBitCount == 1 } && master(bHigh(o))
                    let mine = legal & bSuit(su)
                    if tenace && !master(bHigh(mine)) { return bLow(mine) }
                }
            }
            // 5. Low from the longest side suit.
            return lowFromLongest(legal, avoidTrump: true)
        }

        // Defence.
        if tricks == 0 && count == 0 {
            if level >= 2, let ps = partnerSuit, legal & bSuit(ps) != 0 {
                let m = legal & bSuit(ps)
                let hasHonour = m & ~((bBit(ps * 13 + 9)) - 1) != 0
                return hasHonour && m.nonzeroBitCount >= 3 ? bLow(m) : bHigh(m)
            }
            return openingLead(legal)
        }
        // Cash masters (level 2 avoids suits the declarer side can ruff).
        let dVoid = voids[declarer] | voids[dummy]
        for su in [3, 2, 1, 0] {
            let mine = legal & bSuit(su)
            guard mine != 0, master(bHigh(mine)) else { continue }
            if level >= 2 && trump < 4 && su != trump && dVoid & UInt8(1 << su) != 0 { continue }
            if su == trump && level >= 2 { continue }
            return bHigh(mine)
        }
        if level >= 2 {
            // Return partner's suit.
            for su in 0..<4 where leads[partner] & UInt8(1 << su) != 0 && legal & bSuit(su) != 0 && su != trump {
                return bHigh(legal & bSuit(su))
            }
            if let ps = partnerSuit, legal & bSuit(ps) != 0 { return bHigh(legal & bSuit(ps)) }
        }
        return lowFromLongest(legal, avoidTrump: true)
    }

    /// Top of a sequence (two touching honours), else fourth best from the longest side suit.
    private func openingLead(_ legal: UInt64) -> Int {
        var bestSuit = -1, bestLen = -1
        for su in 0..<4 where su != trump {
            let n = (legal & bSuit(su)).nonzeroBitCount
            if n > bestLen || (n == bestLen && su > bestSuit) { bestLen = n; bestSuit = su }
        }
        if bestSuit < 0 || bestLen == 0 { return bLow(legal) }
        // Any suit headed by a sequence is preferred.
        for su in [3, 2, 1, 0] where su != trump {
            let m = legal & bSuit(su)
            guard m.nonzeroBitCount >= 2 else { continue }
            let h = bHigh(m)
            if h % 13 >= 10 && m & bBit(h - 1) != 0 { return h }
        }
        let cs = bCards(legal & bSuit(bestSuit)).reversed().map { $0 }
        return cs.count >= 4 ? cs[3] : cs[0]
    }

    private func lowFromLongest(_ legal: UInt64, avoidTrump: Bool) -> Int {
        var bestSuit = -1, bestLen = 0
        for su in 0..<4 where !(avoidTrump && su == trump) {
            let n = (legal & bSuit(su)).nonzeroBitCount
            if n > bestLen { bestLen = n; bestSuit = su }
        }
        return bestSuit >= 0 ? bLow(legal & bSuit(bestSuit)) : bLow(legal)
    }

    // MARK: double-dummy (perfect information) solver for small endings

    /// Final declarer-side tricks with best play by both sides from here.
    static func solve(_ p: BridgePlay, _ alpha: Int, _ beta: Int) -> Int {
        if p.done { return p.declTricks }
        let maxSide = p.turn % 2 == p.declarer % 2
        var a = alpha, b = beta
        var best = maxSide ? -1 : 14
        let legal = p.legalMask()
        let blockers = ~p.played & ~p.hands[p.turn]
        for c in bCards(legal) {
            // Skip a card equivalent to the next higher one in the same hand (nothing unplayed between them).
            let nxt = c + 1
            if nxt / 13 == c / 13 && legal & bBit(nxt) != 0 && blockers & bBit(nxt) == 0 { continue }
            var q = p
            q.play(c)
            let v = solve(q, a, b)
            if maxSide { best = max(best, v); a = max(a, v) } else { best = min(best, v); b = min(b, v) }
            if a >= b { break }
        }
        return best
    }
}

public struct Bridge: HeuristicGame {
    /// Auction: 0...34 bids, 35 pass, 36 double, 37 redouble. Play: 100 + card.
    public typealias Move = Int
    enum Phase: Sendable { case auction, play }

    var rng: SeededRNG
    var dealNo = 0
    var phase: Phase = .auction
    var auction: [Int] = []
    var deal0 = BridgeQuad<UInt64>(0)       // the hands as dealt (auction AI, display during the auction)
    var play = BridgePlay()
    var contract: (level: Int, strain: Int, doubled: Int)?
    public internal(set) var teamScore = [0, 0]
    var note: String?
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?

    public var name: String { "Bridge" }
    public var playerCount: Int { 4 }
    var dealer: Int { dealNo % 4 }
    var auctionTurn: Int { (dealer + auction.count) % 4 }
    public var current: PlayerIndex {
        if phase == .auction { return auctionTurn }
        return play.turn == play.dummy ? play.declarer : play.turn
    }
    func vulnerable(_ side: Int) -> Bool { dealNo == 3 || (dealNo == 1 && side == 1) || (dealNo == 2 && side == 0) }

    public init(seed: UInt64) {
        rng = SeededRNG(seed: seed)
        deal()
    }

    /// Test setup: explicit hands for the current deal (auction starts with `dealNo`'s dealer).
    init(hands: [[Int]], dealNo: Int = 0, seed: UInt64 = 0) {
        rng = SeededRNG(seed: seed)
        self.dealNo = dealNo
        for s in 0..<4 { deal0[s] = hands[s].reduce(0) { $0 | bBit($1) } }
        play = BridgePlay(); play.hands = deal0
    }

    mutating func deal() {
        var deck = Array(0..<52)
        for i in stride(from: 51, to: 0, by: -1) { deck.swapAt(i, Int(rng.next() % UInt64(i + 1))) }
        for s in 0..<4 { deal0[s] = deck[(s * 13)..<(s * 13 + 13)].reduce(0) { $0 | bBit($1) } }
        play = BridgePlay(); play.hands = deal0
        auction = []; contract = nil
        phase = .auction
    }

    // MARK: auction

    /// (last bid, its bidder, doubled state 0/1/2 since it).
    func lastBid() -> (bid: Int, by: Int, dbl: Int)? {
        var out: (bid: Int, by: Int, dbl: Int)?
        for (i, c) in auction.enumerated() {
            let seat = (dealer + i) % 4
            if c < 35 { out = (c, seat, 0) } else if c == bDouble { out?.dbl = 1 } else if c == bRedouble { out?.dbl = 2 }
        }
        return out
    }

    static let gameBids: Set<Int> = [14, 17, 18, 20, 21]    // 3NT 4♥ 4♠ 5♣ 5♦

    func legalCalls() -> [Int] {
        let lb = lastBid()
        let first = (lb?.bid ?? -1) + 1
        var out: [Int] = []
        if first < 35 {
            let minLevel = first / 5 + 1, curLevel = lb.map { $0.bid / 5 + 1 } ?? 0
            for b in first..<35 {
                let l = b / 5 + 1
                if l <= minLevel + 2 || Self.gameBids.contains(b) || curLevel >= 4 { out.append(b) }
            }
        }
        out.append(bPass)
        let t = auctionTurn
        if let lb = lb {
            if lb.dbl == 0 && lb.by % 2 != t % 2 { out.append(bDouble) }
            if lb.dbl == 1 && lb.by % 2 == t % 2 { out.append(bRedouble) }
        }
        return out
    }

    private mutating func call(_ c: Int) {
        auction.append(c)
        let n = auction.count
        guard n >= 4, auction.suffix(3).allSatisfy({ $0 == bPass }) else { return }
        guard let lb = lastBid() else {
            if n == 4 { note = "PASSED OUT — redeal"; deal() }
            return
        }
        // Declarer: the first of the bidding side to name the final strain.
        let strain = lb.bid % 5
        var decl = lb.by
        for (i, x) in auction.enumerated() where x < 35 && x % 5 == strain {
            let seat = (dealer + i) % 4
            if seat % 2 == lb.by % 2 { decl = seat; break }
        }
        contract = (lb.bid / 5 + 1, strain, lb.dbl)
        play.trump = strain
        play.declarer = decl
        play.leader = (decl + 1) % 4
        play.turn = play.leader
        phase = .play
    }

    // MARK: rules

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        if phase == .auction { return legalCalls() }
        return bCards(play.legalMask()).map { 100 + $0 }
    }

    public mutating func apply(_ move: Move) {
        guard !isOver else { return }
        if phase == .auction {
            guard legalCalls().contains(move) else { return }
            call(move)
            return
        }
        let c = move - 100
        guard (0..<52).contains(c), play.legalMask() & bBit(c) != 0 else { return }
        play.play(c)
        if play.done { finishDeal() }
    }

    private mutating func finishDeal() {
        guard let k = contract else { return }
        let side = play.declarer % 2
        let pts = Self.dealScore(level: k.level, strain: k.strain, doubled: k.doubled, vulnerable: vulnerable(side),
                                 tricks: play.declTricks)
        if pts >= 0 { teamScore[side] += pts } else { teamScore[1 - side] -= pts }
        let made = play.declTricks - (k.level + 6)
        note = "\(contractText) " + (made >= 0 ? (made == 0 ? "made" : "+\(made)") : "\(made)") + " · \(pts >= 0 ? (side == 0 ? "N-S" : "E-W") : (side == 0 ? "E-W" : "N-S")) +\(abs(pts))"
        let shown = play.last
        dealNo += 1
        if dealNo == 4 {
            isOver = true
            winner = teamScore[0] == teamScore[1] ? nil : (teamScore[0] > teamScore[1] ? 0 : 1)
            return
        }
        deal()
        play.last = shown
    }

    /// Duplicate score for the declaring side (negative = the defenders' score).
    static func dealScore(level: Int, strain: Int, doubled: Int, vulnerable vul: Bool, tricks: Int) -> Int {
        let need = level + 6
        let mult = [1, 2, 4][doubled]
        if tricks >= need {
            let per = strain >= 2 ? 30 : 20
            let base = (strain == 4 ? 40 + 30 * (level - 1) : per * level) * mult
            var s = base + (base >= 100 ? (vul ? 500 : 300) : 50)
            if level == 6 { s += vul ? 750 : 500 }
            if level == 7 { s += vul ? 1500 : 1000 }
            s += [0, 50, 100][doubled]
            let over = tricks - need
            s += doubled == 0 ? over * (strain == 4 ? 30 : per) : over * (vul ? 200 : 100) * (doubled == 2 ? 2 : 1)
            return s
        }
        let down = need - tricks
        if doubled == 0 { return -down * (vul ? 100 : 50) }
        var p = 0
        for i in 1...down { p += vul ? (i == 1 ? 200 : 300) : (i == 1 ? 100 : (i <= 3 ? 200 : 300)) }
        return -p * (doubled == 2 ? 2 : 1)
    }

    var contractText: String {
        guard let k = contract else { return "" }
        return "\(k.level)\(bSuitSym[k.strain])" + ["", "X", "XX"][k.doubled] + " by \(bCompass[play.declarer])"
    }

    public func shape(of move: Move) -> MoveShape {
        if move < 100 {
            switch move {
            case bPass: return MoveShape(path: [], text: "pass")
            case bDouble: return MoveShape(path: [], text: "double")
            case bRedouble: return MoveShape(path: [], text: "redouble")
            default: return MoveShape(path: [], text: bBidText(move))
            }
        }
        let c = move - 100, s = play.turn
        guard (0..<52).contains(c) else { return MoveShape(path: [], text: "?") }
        let k = (play.hands[s] & (bBit(c) - 1)).nonzeroBitCount
        return MoveShape(path: [Cell(k, s)], text: bName(c))
    }

    // MARK: table

    static let cellsAll: [Cell] = (0..<4).flatMap { s in (0..<13).map { Cell($0, s) } } + (0..<4).map { Cell($0, 4) }
    public var layout: BoardLayout { BoardLayout(cols: 17, rows: 17, cells: Self.cellsAll) }

    public func point(_ c: Cell) -> (x: Double, y: Double) {
        if c.row == 4 { return [(8, 10), (6.5, 8), (8, 6), (9.5, 8)][c.col] }
        let k = Double(c.col)
        switch c.row {
        case 0: return (2 + k, 16)
        case 1: return (0, 2 + k)
        case 2: return (14 - k, 0)
        default: return (16, 14 - k)
        }
    }

    public func occupant(_ cell: Cell) -> PlayerIndex? { nil }
    public func cellStyle(_ cell: Cell) -> CellStyle { cell.row == 4 ? .slot(horizontal: true) : .blank }

    public func card(_ cell: Cell, viewer: PlayerIndex?) -> String? {
        if cell.row == 4 {
            guard phase == .play || play.last[cell.col] >= 0 else { return nil }
            let c = play.count > 0 ? play.inTrick[cell.col] : play.last[cell.col]
            return c >= 0 ? bName(c) : nil
        }
        guard (0..<4).contains(cell.row) else { return nil }
        let s = cell.row
        let cs = bCards(play.hands[s])
        guard cell.col < cs.count else { return nil }
        let faceUp = viewer == nil || viewer == s || (phase == .play && s == play.dummy && play.dummyShown)
        return faceUp ? bName(cs[cell.col]) : "??"
    }

    /// Under each seat's trick spot: its last call during the auction, DECLARER / DUMMY during play.
    public func label(_ cell: Cell) -> String? {
        guard cell.row == 4 else { return nil }
        let s = cell.col
        if phase == .play { return s == play.declarer ? "DECLARER" : (s == play.dummy ? "DUMMY" : nil) }
        let mine = auction.indices.filter { (dealer + $0) % 4 == s }
        guard let i = mine.last else { return s == dealer ? "DEALER" : nil }
        let c = auction[i]
        return c == bPass ? "pass" : c == bDouble ? "X" : c == bRedouble ? "XX" : bBidText(c)
    }

    /// Partnership total (equal for partners).
    public func score(of player: PlayerIndex) -> Int { teamScore[player % 2] }

    public var statusNote: String? {
        let vul = vulnerable(0) && vulnerable(1) ? "BOTH" : vulnerable(0) ? "N-S" : vulnerable(1) ? "E-W" : "NONE"
        var s = "DEAL \(min(4, dealNo + 1))/4 · VUL \(vul)"
        if phase == .auction {
            s += " · DEALER \(bCompass[dealer]) · " + (auction.isEmpty ? "BIDDING"
                : auction.suffix(8).map { $0 == bPass ? "P" : $0 == bDouble ? "X" : $0 == bRedouble ? "XX" : bBidText($0) }.joined(separator: " "))
        } else {
            s += " · \(contractText) · N-S \(play.won0) E-W \(play.won1)"
        }
        if let n = note { s += " · " + n }
        return s
    }

    /// Partnership score difference plus 40 a trick in the deal being played; ±400 is clearly winning.
    public func evaluate(for player: PlayerIndex) -> Double {
        let side = player % 2
        var d = Double(teamScore[side] - teamScore[1 - side])
        if phase == .play { d += 40 * Double(side == 0 ? play.won0 - play.won1 : play.won1 - play.won0) }
        return d
    }

    // MARK: AI

    public func customAI(level: Int) -> Int? {
        var sys = SystemRandomNumberGenerator()
        return aiChoice(level: level, rng: &sys, maxSamples: 1000, budget: 1.0)
    }

    func aiChoice<R: RandomNumberGenerator>(level: Int, rng: inout R, maxSamples: Int, budget: Double?) -> Int? {
        let moves = legalMoves()
        guard !moves.isEmpty else { return nil }
        if moves.count == 1 { return 0 }
        let l = min(3, max(0, level))
        if phase == .auction { return moves.firstIndex(of: bid(level: l)) ?? moves.firstIndex(of: bPass) }
        if l == 0 { return Int.random(in: 0..<moves.count, using: &rng) }
        let view = sanitized()
        let ps = partnerSuit()
        if l <= 2 { return moves.firstIndex(of: 100 + view.policy(level: l, partnerSuit: ps)) ?? 0 }
        return moves.firstIndex(of: 100 + sampledPlay(view, partnerSuit: ps, rng: &rng, maxSamples: maxSamples, budget: budget)) ?? 0
    }

    /// The play state as the seat deciding now may see it: other hands blanked.
    func sanitized() -> BridgePlay {
        var v = play
        let s = play.turn
        let declSide = s % 2 == play.declarer % 2
        for q in 0..<4 {
            let visible = q == s || (play.dummyShown && q == play.dummy) || (declSide && q % 2 == s % 2 && play.dummyShown)
            if !visible { v.hands[q] = 0 }
        }
        return v
    }

    /// The suit the deciding seat's partner bid first (defenders lead it).
    func partnerSuit() -> Int? {
        let p = (play.turn + 2) % 4
        for (i, c) in auction.enumerated() where (dealer + i) % 4 == p && c < 35 && c % 5 < 4 { return c % 5 }
        return nil
    }

    /// Endings this short are solved exactly (double dummy) per sample; longer ones are played out by policy.
    static var exactTricks: Int { 4 }

    // MARK: level 3 — sample hidden hands consistent with voids and the auction, then evaluate every card

    private func sampledPlay<R: RandomNumberGenerator>(_ view: BridgePlay, partnerSuit: Int?, rng: inout R, maxSamples: Int, budget: Double?) -> Int {
        let me = view.turn
        let cands = bCards(view.legalMask())
        let start = Date()
        let hidden = (0..<4).filter { view.hands[$0] == 0 && play.hands[$0] != 0 }
        let size = (0..<4).map { play.hands[$0].nonzeroBitCount }           // public: 13 - cards played
        var known: UInt64 = 0
        for q in 0..<4 where !hidden.contains(q) { known |= view.hands[q] }
        let pool = bAll & ~view.played & ~known
        let cons = hidden.map { constraints(of: $0) }
        let mySide = me % 2 == view.declarer % 2
        let k = contract ?? (1, 4, 0)
        var value = [Double](repeating: 0, count: cands.count)
        var n = 0
        let exact = 13 - view.tricks <= Self.exactTricks
        while n < maxSamples {
            if let b = budget, n >= 6, Date().timeIntervalSince(start) > b { break }
            let w = Self.sample(view, hidden: hidden, size: size, pool: pool, cons: cons, rng: &rng)
            for (i, c) in cands.enumerated() {
                var q = w
                q.play(c)
                var decl: Int
                if exact { decl = BridgePlay.solve(q, -1, 14) }
                else {
                    while !q.done { q.play(q.policy(level: 2, partnerSuit: nil)) }
                    decl = q.declTricks
                }
                let made = decl >= k.level + 6
                let mine = mySide ? decl : 13 - decl
                value[i] += Double(mine) + ((mySide ? made : !made) ? 3 : 0)
            }
            n += 1
        }
        // Ties: keep the level-2 choice.
        let fallback = view.policy(level: 2, partnerSuit: partnerSuit)
        var best = cands.firstIndex(of: fallback) ?? 0
        for i in cands.indices where value[i] > value[best] + 1e-9 { best = i }
        return cands[best]
    }

    /// What a seat's own calls said: HCP range and minimum suit lengths (for the original 13 cards).
    struct HandConstraint: Sendable { var minHCP = 0, maxHCP = 37; var minLen = [0, 0, 0, 0] }

    func constraints(of seat: Int) -> HandConstraint {
        var c = HandConstraint()
        var opened = false
        for (i, x) in auction.enumerated() {
            let s = (dealer + i) % 4
            let before = auction[..<i]
            let anyBid = before.contains { $0 < 35 }
            guard s == seat else { continue }
            if x == bPass {
                if !anyBid && !opened { c.maxHCP = min(c.maxHCP, 12) }
                continue
            }
            guard x < 35 else { continue }
            let l = x / 5 + 1, st = x % 5
            let mySideBid = before.enumerated().contains { ($0.offset + dealer) % 2 == seat % 2 && $0.element < 35 }
            if !anyBid {
                opened = true
                if st == 4 { c.minHCP = max(c.minHCP, l == 1 ? 15 : 20); c.maxHCP = min(c.maxHCP, l == 1 ? 17 : 21) }
                else if l == 1 { c.minHCP = max(c.minHCP, 10); c.minLen[st] = max(c.minLen[st], st >= 2 ? 5 : 3) }
                else { c.maxHCP = min(c.maxHCP, 11); c.minLen[st] = max(c.minLen[st], l == 2 ? 6 : 7) }
            } else if !mySideBid {
                if st < 4 { c.minLen[st] = max(c.minLen[st], 5); c.minHCP = max(c.minHCP, 7) }
            } else if st < 4 {
                c.minLen[st] = max(c.minLen[st], 3)
            }
        }
        return c
    }

    private static func sample<R: RandomNumberGenerator>(_ view: BridgePlay, hidden: [Int], size: [Int], pool: UInt64,
                                                        cons: [HandConstraint], rng: inout R) -> BridgePlay {
        let cards = bCards(pool)
        var best = view, bestBad = Int.max
        for attempt in 0..<40 {
            var w = view
            var need = [0, 0, 0, 0]
            for q in hidden { need[q] = size[q]; w.hands[q] = 0 }
            var deck = cards
            deck.shuffle(using: &rng)
            let useVoids = attempt < 36
            func ok(_ q: Int, _ c: Int) -> Bool { !useVoids || view.voids[q] & UInt8(1 << (c / 13)) == 0 }
            deck.sort { a, b in hidden.filter { ok($0, a) }.count < hidden.filter { ok($0, b) }.count }
            var failed = false
            for c in deck {
                var total = 0
                for q in hidden where need[q] > 0 && ok(q, c) { total += need[q] }
                if total == 0 {
                    // Relax: give it to anyone with room.
                    guard let q = hidden.first(where: { need[$0] > 0 }) else { failed = true; break }
                    w.hands[q] |= bBit(c); need[q] -= 1; continue
                }
                var r = Int.random(in: 0..<total, using: &rng)
                for q in hidden where need[q] > 0 && ok(q, c) {
                    if r < need[q] { w.hands[q] |= bBit(c); need[q] -= 1; break }
                    r -= need[q]
                }
            }
            if failed { continue }
            var bad = 0
            for (j, q) in hidden.enumerated() {
                let orig = w.hands[q] | view.playedBy[q]
                let h = bHCP(orig), ln = bLens(orig)
                let c = cons[j]
                if h < c.minHCP { bad += c.minHCP - h }
                if h > c.maxHCP { bad += h - c.maxHCP }
                for su in 0..<4 where ln[su] < c.minLen[su] { bad += 2 * (c.minLen[su] - ln[su]) }
            }
            if bad < bestBad { bestBad = bad; best = w }
            if bad == 0 { break }
        }
        return best
    }

    // MARK: bidding (natural: 5-card majors, 1NT 15-17, 2NT 20-21, Stayman, weak twos / preempts at level 2+)

    /// What partner's calls promise.
    struct PartnerInfo { var minPts = 0; var len = [0, 0, 0, 0]; var balanced = false; var signoff = false; var bid = false }

    func bid(level: Int) -> Int {
        let t = auctionTurn, p = (t + 2) % 4
        let hand = deal0[t]
        let hcp = bHCP(hand), len = bLens(hand)
        let balanced = len.allSatisfy { $0 >= 2 } && len.filter { $0 == 2 }.count <= 1
        let lengthPts = len.reduce(0) { $0 + max(0, $1 - 4) }
        let legal = Set(legalCalls())
        let lb = lastBid()
        func cheapest(_ st: Int) -> Int? {
            let from = (lb?.bid ?? -1) + 1
            return stride(from: from, to: 35, by: 1).first { $0 % 5 == st && legal.contains($0) }
        }
        func lv(_ b: Int) -> Int { b / 5 + 1 }
        func at(_ l: Int, _ st: Int) -> Int? { let b = (l - 1) * 5 + st; return legal.contains(b) ? b : nil }

        // Calls by seat (with index).
        let calls = auction.enumerated().map { (seat: (dealer + $0.offset) % 4, call: $0.element, i: $0.offset) }
        let firstBid = calls.first { $0.call < 35 }
        let myBids = calls.filter { $0.seat == t && $0.call < 35 }
        let partnerBids = calls.filter { $0.seat == p && $0.call < 35 }
        let partnerCalls = calls.filter { $0.seat == p }

        // Opening.
        guard let opening = firstBid else {
            if level == 0 {
                guard hcp >= 13 else { return bPass }
                let s = (0..<4).max { (len[$0], $0) < (len[$1], $1) }!
                return at(1, s) ?? bPass
            }
            if balanced && (15...17).contains(hcp) { return at(1, 4) ?? bPass }
            if level >= 2 && balanced && (20...21).contains(hcp) { return at(2, 4) ?? bPass }
            if hcp >= 12 || (hcp >= 10 && hcp + lengthPts >= 12 && len.max()! >= 6) {
                if len[3] >= 5 && len[3] >= len[2] { return at(1, 3)! }
                if len[2] >= 5 { return at(1, 2)! }
                return len[1] > len[0] || (len[1] == len[0] && len[1] >= 4) ? at(1, 1)! : at(1, 0)!
            }
            if level >= 2 && (5...10).contains(hcp) {
                if let s = (0..<4).first(where: { len[$0] >= 7 }) { return at(3, s) ?? bPass }
                if let s = [3, 2, 1].first(where: { len[$0] == 6 }), hcp >= 6 { return at(2, s) ?? bPass }
            }
            return bPass
        }

        let pi = partnerInfo(partnerCalls: partnerCalls, me: t, opening: opening)
        let weOpened = opening.seat % 2 == t % 2

        // Opponents opened, our side hasn't bid: overcall / takeout double.
        if !weOpened && myBids.isEmpty && partnerBids.isEmpty && !partnerCalls.contains(where: { $0.call == bDouble }) {
            guard level >= 1 else { return bPass }
            if balanced && (15...18).contains(hcp), let b = at(1, 4) { return b }
            let oppSuits = Set(calls.filter { $0.seat % 2 != t % 2 && $0.call < 35 }.map { $0.call % 5 })
            if let s = (0..<4).filter({ len[$0] >= 5 && !oppSuits.contains($0) }).max(by: { (len[$0], $0) < (len[$1], $1) }),
               let b = cheapest(s), (lv(b) == 1 && hcp >= 8 || lv(b) == 2 && hcp >= 11) && hcp <= 17 {
                return b
            }
            if level >= 2 && hcp >= 12 && legal.contains(bDouble), let l = lb, lv(l.bid) <= 2, l.bid % 5 < 4,
               oppSuits.count == 1, len[l.bid % 5] <= 1,
               (0..<4).allSatisfy({ $0 == l.bid % 5 || len[$0] >= 3 }) {
                return bDouble
            }
            return bPass
        }

        // Partner made a takeout double and I haven't bid: advance in my longest unbid suit (must bid if RHO passed).
        if myBids.isEmpty, partnerCalls.last?.call == bDouble, partnerBids.isEmpty, auction.last == bPass {
            let oppSuits = Set(calls.filter { $0.seat % 2 != t % 2 && $0.call < 35 }.map { $0.call % 5 })
            let s = [3, 2, 1, 0].filter { !oppSuits.contains($0) }.max { len[$0] < len[$1] } ?? 4
            if hcp >= 12, let b = at(4, s), s >= 2 { return b }
            return cheapest(s) ?? bPass
        }

        if level == 0 {
            // Raise partner's suit once with support, else pass.
            if myBids.isEmpty, let pb = partnerBids.first, pb.call % 5 < 4, len[pb.call % 5] >= 3, hcp >= 6,
               let b = cheapest(pb.call % 5), lv(b) <= 3 { return b }
            return bPass
        }
        if pi.signoff { return bPass }

        let pOpen = opening.seat == p
        // Responding to partner's 1NT.
        if pOpen && myBids.isEmpty && opening.call == 4 && level >= 1 && lb?.by == p {
            let maj = [3, 2].first { len[$0] >= 5 }
            if let m = maj {
                if hcp >= 10 { return len[m] >= 6 ? (at(4, m) ?? bPass) : (at(3, m) ?? bPass) }
                if hcp <= 7 { return at(2, m) ?? bPass }
            }
            if level >= 2 && hcp >= 8 && (len[2] == 4 || len[3] == 4) { return at(2, 0) ?? bPass }     // Stayman
            switch hcp {
            case ..<8: return bPass
            case 8...9: return at(2, 4) ?? bPass
            case 10...15: return at(3, 4) ?? bPass
            case 16...17: return at(4, 4) ?? at(3, 4) ?? bPass
            default: return at(6, 4) ?? at(4, 4) ?? bPass
            }
        }
        // I opened 1NT and partner bid 2♣ (Stayman, level 2+): show a 4-card major.
        if level >= 2, let mo = myBids.first, mo.call == 4, myBids.count == 1, opening.seat == t,
           partnerBids.count == 1, partnerBids[0].call == 5, lb?.by == p {
            if len[2] >= 4 { return at(2, 2) ?? bPass }
            if len[3] >= 4 { return at(2, 3) ?? bPass }
            return at(2, 1) ?? bPass
        }
        // First response to partner's one-of-a-suit opening.
        if pOpen && myBids.isEmpty && opening.call < 4 {
            let ps = opening.call % 5
            if hcp < 6 { return bPass }
            let support = len[ps] >= (ps >= 2 ? 3 : 5)
            if !(ps >= 2 && support) {
                // A new major at the one level (longest; hearts first with 4-4).
                let majors = [2, 3].filter { len[$0] >= 4 && $0 != ps }.sorted { len[$0] != len[$1] ? len[$0] > len[$1] : $0 < $1 }
                if let m = majors.first, let b = cheapest(m), lv(b) == 1 { return b }
                if hcp >= 10, let s = (0..<4).filter({ $0 != ps && len[$0] >= 4 }).max(by: { (len[$0], $0) < (len[$1], $1) }),
                   let b = cheapest(s), lv(b) == 2 { return b }
                if !support {
                    if (6...10).contains(hcp), let b = at(1, 4) { return b }
                    if (11...12).contains(hcp) && balanced, let b = at(2, 4) { return b }
                    if (13...15).contains(hcp) && balanced, let b = at(3, 4) { return b }
                }
            }
        }
        // Opener's first rebid after a forcing new-suit response.
        if opening.seat == t, myBids.count == 1, opening.call < 4, let pr = partnerBids.first, partnerBids.count == 1 {
            let os = opening.call % 5, ps = pr.call % 5
            if ps != os && ps != 4 && lb?.by == p {
                if ps >= 2 && len[ps] >= 4 {
                    let sp = hcp + len.reduce(0) { $0 + ($1 == 0 ? 5 : $1 == 1 ? 3 : $1 == 2 ? 1 : 0) }
                    let l0 = lv(cheapest(ps) ?? 34)
                    let target = sp >= 19 ? 4 : sp >= 16 ? l0 + 1 : l0
                    return at(min(4, target), ps) ?? cheapest(ps) ?? bPass
                }
                if balanced {
                    if hcp <= 14, let b = cheapest(4), lv(b) <= 2 { return b }
                    if hcp >= 18 { return at(lv(pr.call) == 1 ? 2 : 3, 4) ?? bPass }
                }
                if len[os] >= 6, let b = cheapest(os) { return hcp >= 16 ? (at(lv(b) + 1, os) ?? b) : b }
                if let s2 = (0..<4).first(where: { $0 != os && $0 != ps && len[$0] >= 4 && (cheapest($0).map { lv($0) == 1 || $0 % 5 < os } ?? false) }),
                   let b = cheapest(s2), lv(b) <= 2 { return b }
                if let b = cheapest(os), lv(b) <= 2 { return b }
                return cheapest(4) ?? bPass
            }
        }

        return placeContract(level: level, hand: hand, hcp: hcp, len: len, balanced: balanced, pi: pi, legal: legal, lb: lb)
    }

    /// Generic captaincy: estimate the partnership's points and fit, pick a strain and level, bid towards it.
    private func placeContract(level: Int, hand: UInt64, hcp: Int, len: [Int], balanced: Bool, pi: PartnerInfo,
                               legal: Set<Int>, lb: (bid: Int, by: Int, dbl: Int)?) -> Int {
        let t = auctionTurn
        let ours = lb.map { $0.by % 2 == t % 2 } ?? false
        let curLevel = lb.map { $0.bid / 5 + 1 } ?? 0
        // Fit.
        var fit = -1
        for s in [3, 2, 1, 0] where len[s] + pi.len[s] >= 8 {
            if fit < 0 || (s >= 2 && fit < 2) || (s >= 2) == (fit >= 2) && len[s] + pi.len[s] > len[fit] + pi.len[fit] { fit = s }
        }
        let shortness = len.reduce(0) { $0 + ($1 == 0 ? 5 : $1 == 1 ? 3 : $1 == 2 ? 1 : 0) }
        let myPts = fit >= 0 && pi.len[fit] >= len[fit] ? hcp + shortness : hcp + len.reduce(0) { $0 + max(0, $1 - 4) }
        let combined = myPts + pi.minPts + (pi.bid ? 1 : 0)
        var strain: Int
        if fit >= 2 { strain = fit }
        else if (balanced || pi.balanced) && combined >= 23 { strain = 4 }
        else if fit >= 0 { strain = fit }
        else if let s = (0..<4).first(where: { len[$0] >= 6 }) { strain = s }
        else { strain = 4 }
        if strain < 2 && strain >= 0 && combined < 29 && (balanced || pi.balanced) { strain = 4 }
        let game = strain == 4 ? 3 : strain >= 2 ? 4 : 5
        var target: Int
        if level >= 2 && combined >= 37 { target = 7 }
        else if level >= 2 && combined >= 33 { target = 6 }
        else if combined >= 25 { target = game }
        else if level >= 2 && combined >= 23 { target = game - 1 }
        else {
            // Part score: as low as possible; in competition up to the total-tricks level with a fit.
            target = fit >= 0 && strain == fit ? max(1, min(3, len[fit] + pi.len[fit] - 6)) : 1
            if !pi.bid { target = 1 }
        }
        if ours && curLevel >= target { return bPass }
        if ours, let l = lb, l.bid % 5 == strain, curLevel >= min(target, game) { return bPass }
        // Bid: jump straight to a game/slam target, else the cheapest bid in the strain.
        let direct = (target - 1) * 5 + strain
        if target >= game, legal.contains(direct) { return direct }
        let from = (lb?.bid ?? -1) + 1
        if let b = stride(from: from, to: 35, by: 1).first(where: { $0 % 5 == strain && legal.contains($0) }), b / 5 + 1 <= target {
            if !pi.bid && ours { return bPass }
            return b
        }
        // Penalty double (level 3): the opponents are too high and we have the values.
        if level >= 3, let l = lb, !ours, l.dbl == 0, legal.contains(bDouble), combined >= 23,
           curLevel >= 3, l.bid % 5 == 4 || len[l.bid % 5] >= 3 {
            return bDouble
        }
        return bPass
    }

    private func partnerInfo(partnerCalls: [(seat: Int, call: Int, i: Int)], me: Int, opening: (seat: Int, call: Int, i: Int)) -> PartnerInfo {
        var pi = PartnerInfo()
        let p = (me + 2) % 4
        for pc in partnerCalls {
            let x = pc.call
            let before = Array(auction[..<pc.i])
            let mineBefore = before.enumerated().filter { ($0.offset + dealer) % 4 == me && $0.element < 35 }.map { $0.element }
            let partnerBefore = before.enumerated().filter { ($0.offset + dealer) % 4 == p && $0.element < 35 }.map { $0.element }
            if x == bDouble && mineBefore.isEmpty && partnerBefore.isEmpty, let lastOpp = before.last(where: { $0 < 35 }) {
                pi.minPts = max(pi.minPts, 12); pi.bid = true
                for s in 0..<4 where s != lastOpp % 5 { pi.len[s] = max(pi.len[s], 3) }
                continue
            }
            guard x < 35 else { continue }
            pi.bid = true
            pi.signoff = false
            let l = x / 5 + 1, st = x % 5
            if pc.i == opening.i {
                if st == 4 { pi.minPts = max(pi.minPts, l == 1 ? 15 : 20); pi.balanced = true; for s in 0..<4 { pi.len[s] = max(pi.len[s], 2) } }
                else if l == 1 { pi.minPts = max(pi.minPts, 12); pi.len[st] = max(pi.len[st], st >= 2 ? 5 : 3) }
                else { pi.minPts = max(pi.minPts, 6); pi.len[st] = max(pi.len[st], l == 2 ? 6 : 7) }
                continue
            }
            if mineBefore.isEmpty && partnerBefore.isEmpty {
                // Overcall.
                if st == 4 { pi.minPts = max(pi.minPts, 15); pi.balanced = true } else { pi.minPts = max(pi.minPts, l == 1 ? 8 : 11); pi.len[st] = max(pi.len[st], 5) }
                continue
            }
            if let my = mineBefore.first, partnerBefore.isEmpty {
                // Partner's first response to my opening/overcall.
                if my == 4 && mineBefore.count == 1 {
                    switch x {
                    case 5: pi.minPts = max(pi.minPts, 8)                               // Stayman
                    case 6, 7, 8: pi.len[st] = max(pi.len[st], 5); pi.signoff = true      // 2♦/2♥/2♠ to play
                    case 9: pi.minPts = max(pi.minPts, 8)
                    case 14: pi.minPts = max(pi.minPts, 10)
                    case 12, 13: pi.len[st] = max(pi.len[st], 5); pi.minPts = max(pi.minPts, 10)
                    case 17, 18: pi.len[st] = max(pi.len[st], 6); pi.minPts = max(pi.minPts, 10)
                    case 19: pi.minPts = max(pi.minPts, 16)
                    default: pi.minPts = max(pi.minPts, 18)
                    }
                    continue
                }
                if st == my % 5 && st < 4 {
                    pi.len[st] = max(pi.len[st], 3); pi.minPts = max(pi.minPts, l <= 2 ? 6 : l == 3 ? 10 : 13)
                } else if st == 4 {
                    pi.minPts = max(pi.minPts, l == 1 ? 6 : l == 2 ? 11 : 13); pi.balanced = l >= 2 || pi.balanced
                } else {
                    pi.len[st] = max(pi.len[st], 4); pi.minPts = max(pi.minPts, l == 1 ? 6 : l == 2 ? 10 : 13)
                }
                continue
            }
            // Later bids by partner.
            if partnerBefore.first == 4 && mineBefore.first == 5 && partnerBefore.count == 1 && l == 2 {
                if st == 2 || st == 3 { pi.len[st] = max(pi.len[st], 4) }      // Stayman answer (2♦ = no major)
                continue
            }
            if partnerBefore.contains(where: { $0 % 5 == st }) && st < 4 { pi.len[st] = max(pi.len[st] + 1, 6) }
            else if mineBefore.contains(where: { $0 % 5 == st }) && st < 4 { pi.len[st] = max(pi.len[st], 4) }
            else if st == 4 { pi.balanced = true; if l >= 2 && partnerBefore.allSatisfy({ $0 / 5 == 0 }) { pi.minPts = max(pi.minPts, l == 2 ? 12 : 18) } }
            else { pi.len[st] = max(pi.len[st], 4) }
        }
        return pi
    }
}
