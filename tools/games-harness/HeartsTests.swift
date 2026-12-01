import Foundation

/// c("Q♠") -> card id for Hearts / Bridge numbering (rank 0 = 2 ... 12 = A; suits ♣ ♦ ♥ ♠).
private func hc(_ s: String) -> Int {
    let suit = ["♣": 0, "♦": 1, "♥": 2, "♠": 3][String(s.last!)]!
    let r = String(s.dropLast())
    let rank = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"].firstIndex(of: r)!
    return suit * 13 + rank
}
private func hcs(_ s: String) -> [Int] { s.split(separator: " ").map { hc(String($0)) } }

/// Seeded rng for deterministic level-3 checks.
private struct HTestRNG: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; return z ^ (z >> 31) }
}

func testHearts() {
    print("Hearts:")
    // Deal + passing.
    var g = Hearts(seed: 7)
    let all = (0..<4).reduce(UInt64(0)) { $0 | g.hand.hands[$1] }
    check(all == (1 << 52) - 1 && (0..<4).allSatisfy { g.hand.hands[$0].nonzeroBitCount == 13 }, "hearts: 52 distinct cards, 13 each")
    check(g.phase == .passing && g.current == 0 && g.legalMoves().count == 13, "hearts: hand 1 starts with seat 0 passing")
    let sel = Array(g.legalMoves().suffix(3))
    g.apply(sel[0]); check(g.current == 0 && g.legalMoves().count == 12, "hearts: passing keeps the turn until 3 chosen")
    check(g.card(Cell(13, 0), viewer: 0) != "??" && g.card(Cell(13, 0), viewer: 1) == "??", "hearts: chosen pass card hidden from others")
    g.apply(sel[1]); g.apply(sel[2])
    check(g.current == 1, "hearts: after 3 cards the next seat passes")
    for _ in 0..<9 { g.apply(g.legalMoves()[0]) }
    check(g.phase == .playing && (0..<4).allSatisfy { g.hand.hands[$0].nonzeroBitCount == 13 }, "hearts: exchange done, 13 each")
    check(sel.allSatisfy { g.hand.hands[1] & (1 << UInt64($0)) != 0 }, "hearts: hand 1 passes left (seat 0 -> seat 1)")
    check(g.legalMoves() == [0] && g.hand.hands[g.current] & 1 != 0, "hearts: the 2♣ holder must lead it")
    check(g.shape(of: 0).text == "2♣" && g.shape(of: 0).path.count == 1, "hearts: card shape")

    // Fixed hands, no-pass hand (handNo 3).
    let hands = [hcs("2♣ 3♣ 4♣ 5♣ 6♣ 2♦ 3♦ 2♥ 3♥ 4♥ 5♥ 6♥ 7♥"),
                 hcs("7♣ 8♣ 4♦ 5♦ 6♦ 7♦ 8♦ 9♦ 10♦ J♦ Q♦ K♦ A♦"),
                 hcs("9♣ 10♣ J♣ Q♣ K♣ A♣ 8♥ 9♥ 10♥ J♥ Q♥ K♥ A♥"),
                 hcs("2♠ 3♠ 4♠ 5♠ 6♠ 7♠ 8♠ 9♠ 10♠ J♠ Q♠ K♠ A♠")]
    var f = Hearts(hands: hands)
    check(f.phase == .playing && f.current == 0 && f.legalMoves() == [hc("2♣")], "hearts: no-pass hand, 2♣ leads")
    f.apply(hc("2♣"))
    check(f.legalMoves() == hcs("7♣ 8♣"), "hearts: must follow suit")
    f.apply(hc("7♣")); f.apply(hc("9♣"))
    check(!f.legalMoves().contains(hc("Q♠")) && f.legalMoves().count == 12, "hearts: no Q♠ on the first trick when void")
    f.apply(hc("2♠"))
    check(f.current == 2 && f.hand.taken[2] == 0, "hearts: 9♣ wins trick 1")
    f.apply(hc("10♣"))       // seat 2 leads clubs
    f.apply(hc("3♠")); f.apply(hc("3♣")); f.apply(hc("8♣"))
    check(f.current == 2, "hearts: 10♣ wins again")
    check(!f.legalMoves().contains(where: { $0 / 13 == 2 }), "hearts: hearts can't be led before broken")
    // Seat 2 leads J♣; seat 3 (void) dumps Q♠ — 13 points to seat 2.
    f.apply(hc("J♣")); f.apply(hc("Q♠")); f.apply(hc("4♣"))
    check(f.current == 1 && f.legalMoves().count == 11, "hearts: seat 1, void in clubs, may play anything")
    f.apply(hc("4♦"))
    check(f.hand.taken[2] == 13 && f.current == 2, "hearts: Q♠ counts 13")
    // Only hearts may be led when that's all you hold.
    var oh = Hearts(hands: hands)
    oh.hand.hands[0] = (1 << UInt64(hc("2♥"))) | (1 << UInt64(hc("3♥")))
    oh.hand.tricks = 1; oh.hand.turn = 0; oh.hand.leader = 0
    check(oh.legalMoves() == hcs("2♥ 3♥"), "hearts: hearts may be led when only hearts are left")

    // Scoring: moon, normal, game end.
    var m = Hearts(hands: hands, scores: [10, 20, 30, 40])
    m.hand.taken = HeartsQuad(0); m.hand.taken[1] = 26
    m.endHand()
    check(m.scores == [36, 20, 56, 66], "hearts: shooting the moon gives the others 26")
    var e = Hearts(hands: hands, scores: [95, 60, 40, 70])
    e.hand.taken = HeartsQuad(0); e.hand.taken[0] = 6; e.hand.taken[3] = 20
    e.endHand()
    check(e.isOver && e.winner == 2 && e.scores == [101, 60, 40, 90], "hearts: 100 ends it, lowest wins")
    var t = Hearts(hands: hands, scores: [95, 40, 40, 70])
    t.hand.taken = HeartsQuad(0); t.hand.taken[0] = 26 - 13; t.hand.taken[3] = 13
    t.endHand()
    check(!t.isOver, "hearts: a tie for lowest plays on")

    // Random playouts.
    for seed in [1, 2, 3, 99] as [UInt64] {
        let r = randomPlayout(Hearts(seed: seed), cap: 20000)
        check(r.winner != nil && r.scores.max()! >= 100 && r.scores.min()! == r.scores[r.winner!], "hearts: seed \(seed) ends with the lowest score winning")
    }
    // Determinism.
    var d1 = Hearts(seed: 42), d2 = Hearts(seed: 42)
    for _ in 0..<120 { let n = d1.legalMoves().count; let i = rnd(n); d1.apply(d1.legalMoves()[i]); d2.apply(d2.legalMoves()[i]) }
    check((0..<4).allSatisfy { d1.hand.hands[$0] == d2.hand.hands[$0] } && d1.scores == d2.scores && d1.current == d2.current, "hearts: same seed + moves replays")
    check(Hearts(seed: 1).hand.hands[0] != Hearts(seed: 2).hand.hands[0], "hearts: seeds differ")

    // AI basics.
    var a = Hearts(seed: 5)
    for _ in 0..<60 {
        for lv in 0...2 { let i = a.customAI(level: lv)!; check(i >= 0 && i < a.legalMoves().count, "hearts: AI L\(lv) legal") }
        a.apply(a.legalMoves()[a.customAI(level: 2)!])
    }
    // Dump Q♠ when void: seat 3 holds only spades and hearts, clubs led.
    var q = Hearts(hands: hands)
    q.apply(hc("2♣")); q.apply(hc("7♣")); q.apply(hc("9♣"))
    q.hand.tricks = 1   // past the first trick: points may be dumped
    for lv in 1...2 { check(q.legalMoves()[q.customAI(level: lv)!] == hc("Q♠"), "hearts: AI L\(lv) dumps Q♠ when void") }
    // Duck: K♦ led, seat 1 holds Q♦ and A♦ among others -> stays under with Q♦, never the A♦.
    var kh = hands
    kh[0][kh[0].firstIndex(of: hc("3♦"))!] = hc("K♦"); kh[1][kh[1].firstIndex(of: hc("K♦"))!] = hc("3♦")
    var k = Hearts(hands: kh)
    k.hand.tricks = 1; k.hand.turn = 0; k.hand.leader = 0
    k.apply(hc("K♦"))
    for lv in 1...3 { check(k.legalMoves()[k.customAI(level: lv)!] != hc("A♦"), "hearts: AI L\(lv) ducks under the lead") }
    // Passing: Q♠ (unprotected) goes.
    var p = Hearts(hands: [hcs("2♣ 3♣ 4♣ 5♣ 6♣ 2♦ 3♦ 4♦ 2♥ 3♥ 4♥ 5♥ Q♠")] + Array(hands[1...]), handNo: 0)
    p.hand.hands[3] &= ~(UInt64(1) << UInt64(hc("Q♠"))); p.hand.hands[3] |= 1 << UInt64(hc("7♦"))
    for lv in 1...3 { check(p.legalMoves()[p.customAI(level: lv)!] == hc("Q♠"), "hearts: AI L\(lv) passes the bare Q♠") }

    // AI decides only on what it can see: swap cards between two other hands.
    var h = Hearts(seed: 11)
    for _ in 0..<12 { h.apply(h.legalMoves()[h.customAI(level: 1)!]) }    // passing done
    for _ in 0..<9 { h.apply(h.legalMoves()[h.customAI(level: 2)!]) }
    let me = h.current, x = (me + 1) % 4, y = (me + 2) % 4
    var h2 = h
    let cx = h2.hand.hands[x].trailingZeroBitCount, cy = h2.hand.hands[y].trailingZeroBitCount
    h2.hand.hands[x] ^= (1 << UInt64(cx)) | (1 << UInt64(cy)); h2.hand.hands[y] ^= (1 << UInt64(cx)) | (1 << UInt64(cy))
    // The swap must not touch cards `me` passed to a known seat.
    for lv in 1...2 { check(h.customAI(level: lv) == h2.customAI(level: lv), "hearts: L\(lv) ignores hidden cards") }
    var r1 = HTestRNG(s: 9), r2 = HTestRNG(s: 9)
    let known = h.passedCards[me]
    if (known & ((1 << UInt64(cx)) | (1 << UInt64(cy)))) == 0 {
        check(h.aiChoice(level: 3, rng: &r1, maxWorlds: 30, budget: nil) == h2.aiChoice(level: 3, rng: &r2, maxWorlds: 30, budget: nil),
              "hearts: L3 sampling ignores hidden cards")
    }

    // Strength: level 2 at seat 0 vs level 0 elsewhere, over several hands.
    var ptsL2 = 0, ptsL0 = 0
    for seed in 100..<112 as Range<UInt64> {
        var s = Hearts(seed: seed)
        while s.handNo == 0 { s.apply(s.legalMoves()[s.customAI(level: s.current == 0 ? 2 : 0)!]) }
        ptsL2 += s.scores[0]; ptsL0 += s.scores[1] + s.scores[2] + s.scores[3]
    }
    print("    L2 seat avg \(Double(ptsL2) / 12) vs L0 seats avg \(Double(ptsL0) / 36)")
    check(Double(ptsL2) / 12 < Double(ptsL0) / 36, "hearts: L2 beats L0 on points")

    // Nova timing over a whole hand (seat 0 level 3, others level 2).
    var n = Hearts(seed: 77)
    var worst = 0.0, total = 0.0, calls = 0
    var l3pts = 0, l2pts = 0
    for seed in [77, 78, 79] as [UInt64] {
        n = Hearts(seed: seed)
        while n.handNo == 0 {
            let t0 = Date()
            let i = n.customAI(level: n.current == 0 ? 3 : 2)!
            if n.current == 0 && n.phase == .playing { let dt = Date().timeIntervalSince(t0); worst = max(worst, dt); total += dt; calls += 1 }
            n.apply(n.legalMoves()[i])
        }
        l3pts += n.scores[0]; l2pts += n.scores[1] + n.scores[2] + n.scores[3]
    }
    print(String(format: "    Nova: worst %.3f s, mean %.3f s over %d decisions; L3 %d pts vs L2 avg %.1f", worst, total / Double(max(1, calls)), calls, l3pts, Double(l2pts) / 3))
    check(worst < 1.5, "hearts: Nova < 1.5 s")
}
