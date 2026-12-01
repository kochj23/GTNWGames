import Foundation

/// Gin numbering: rank 0 = A ... 12 = K; suits ♣ ♦ ♥ ♠.
private func gc(_ s: String) -> Int {
    let suit = ["♣": 0, "♦": 1, "♥": 2, "♠": 3][String(s.last!)]!
    let rank = ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"].firstIndex(of: String(s.dropLast()))!
    return suit * 13 + rank
}
private func gcs(_ s: String) -> [Int] { s.split(separator: " ").map { gc(String($0)) } }
private func gmask(_ s: String) -> UInt64 { gcs(s).reduce(0) { $0 | (1 << UInt64($1)) } }

private struct GTestRNG: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; return z ^ (z >> 31) }
}

func testGinRummy() {
    print("GinRummy:")
    // Deadwood arithmetic.
    check(GinMelds.deadwood(gmask("A♣ 2♣ 3♣ 7♥ 7♦ 7♠ J♠ Q♠ K♠ 5♦")) == 5, "gin: three melds + 5♦ = 5 deadwood")
    check(GinMelds.deadwood(gmask("7♣ 8♣ 9♣ 7♥ 7♦")) == 14, "gin: run 789♣ beats the 7s set here (7+7)")
    check(GinMelds.deadwood(gmask("7♣ 8♣ 9♣ 7♥ 7♦ 7♠")) == 0, "gin: a run and a set side by side")
    check(GinMelds.deadwood(gmask("Q♠ K♠ A♠ 2♥")) == 23, "gin: ace is low (Q-K-A is no run)")
    check(GinMelds.deadwood(gmask("A♠ 2♠ 3♠ 4♠ 5♠ 6♠ 7♠ 8♠ 9♠ 10♠")) == 0, "gin: one long run")

    // Lay-offs and settlement.
    let k1 = GinMelds.settle(knocker: gmask("4♥ 5♥ 6♥ 9♣ 9♦ 9♠ 2♣ 3♦ A♠ A♦"), defender: gmask("7♥ 9♥ 3♠ 4♠ 5♠ K♣ K♦ K♥ Q♦ J♠"))
    check(k1.kdw == 7 && k1.ddw == 20, "gin: defender lays off 7♥ on 456♥ and 9♥ on the 9s, keeps Q♦ J♠")
    let k3 = GinMelds.settle(knocker: gmask("4♥ 5♥ 6♥ 9♣ 9♦ 9♠ 2♣ 3♦ A♠ A♦"), defender: gmask("3♥ 9♥ 2♠ 3♠ 4♠ 5♠ K♣ K♦ K♥ 2♦"))
    check(k3.ddw == 2 && k3.laid & (1 << UInt64(gc("3♥"))) != 0 && k3.laid & (1 << UInt64(gc("9♥"))) != 0, "gin: lay off 3♥ on the run and 9♥ on the set")

    // Knock rules + scoring through apply.
    var g = GinRummy(hands: [gcs("4♥ 5♥ 6♥ 9♣ 9♦ 9♠ 2♣ 3♦ A♠ A♦"), gcs("7♥ 9♥ 3♠ 4♠ 5♠ K♣ K♦ K♥ Q♦ J♠")],
                     pile: [gc("Q♣")], stock: gcs("8♦ 8♣ 7♣ 6♣ 5♣ 4♣ A♣"))
    check(g.legalMoves() == [0, 1], "gin: draw from stock or pile")
    g.apply(1)
    check(!g.legalMoves().contains(100 + gc("Q♣")), "gin: can't discard the card just taken")
    check(g.legalMoves().contains(200 + gc("2♣")) == false, "gin: no knock at 15 deadwood after discarding 2♣ (Q♣ kept)")
    var g2 = GinRummy(hands: [gcs("4♥ 5♥ 6♥ 9♣ 9♦ 9♠ 2♣ 3♦ A♠ A♦"), gcs("7♥ 9♥ 3♠ 4♠ 5♠ K♣ K♦ K♥ Q♦ J♠")],
                      pile: [gc("Q♣")], stock: gcs("8♦ 8♣ 7♣ 6♣ 5♣ 4♣ A♣"))
    g2.apply(0)   // draws A♣
    check(g2.legalMoves().contains(200 + gc("3♦")), "gin: knock legal at deadwood ≤ 10")
    g2.apply(200 + gc("3♦"))      // knocker deadwood 2+1+1+1 = 5 ... A♣ 2♣ + A♠ A♦ -> set of aces! deadwood 2
    check(g2.phase == .showdown && g2.scores[0] > 0, "gin: knock scores for the knocker (\(g2.scores))")
    check(g2.card(Cell(0, 1), viewer: 0) != "??", "gin: hands face up at showdown")
    check(g2.legalMoves() == [2] && g2.shape(of: 2).path.isEmpty, "gin: next-deal button")
    let before = g2.scores
    g2.apply(2)
    check(g2.phase == .draw && g2.hands.allSatisfy { $0.nonzeroBitCount == 10 } && g2.scores == before, "gin: next deal dealt")

    // Gin bonus.
    var gg = GinRummy(hands: [gcs("A♣ 2♣ 3♣ 7♥ 7♦ 7♠ J♠ Q♠ K♠ 5♦"), gcs("2♥ 4♥ 6♥ 8♥ 10♥ 3♠ 5♠ 9♦ J♦ K♣")],
                      pile: [gc("5♣")], stock: gcs("8♦ 8♣ 7♣ 6♣ 4♦ 4♣ 4♠"))
    gg.apply(0)    // 4♠ — no help
    gg.apply(1); gg.apply(0)        // not legal (discard phase): ignored
    check(gg.phase == .discard, "gin: illegal moves are ignored")
    gg = GinRummy(hands: [gcs("A♣ 2♣ 3♣ 7♥ 7♦ 7♠ J♠ Q♠ K♠ 5♦"), gcs("2♥ 4♥ 6♥ 8♥ 10♥ 3♠ 5♠ 9♦ J♦ K♣")],
                  pile: [gc("4♣")], stock: gcs("8♦ 8♣ 7♣ 6♣ 4♦"))
    gg.apply(1)    // take 4♣ -> A234♣
    let ginMove = 200 + gc("5♦")
    check(gg.legalMoves().contains(ginMove) && gg.shape(of: ginMove).text == "gin 5♦", "gin: gin offered")
    for lv in 1...3 { check(gg.legalMoves()[gg.customAI(level: lv)!] == ginMove, "gin: AI L\(lv) goes gin") }
    gg.apply(ginMove)
    let defDW = 2 + 4 + 6 + 8 + 10 + 3 + 5 + 9 + 10 + 10
    check(gg.scores == [defDW + 25, 0], "gin: gin = defender deadwood + 25")

    // Undercut.
    var u = GinRummy(hands: [gcs("4♥ 5♥ 6♥ 9♣ 9♦ 9♠ 2♣ 3♦ 4♠ A♦"), gcs("A♥ 2♥ 3♥ 3♠ 2♠ A♣ K♣ K♦ K♥ 7♥")],
                     pile: [gc("Q♣")], stock: gcs("8♦ 8♣ 7♣ 6♣ 5♣ A♠"))
    u.apply(0)   // A♠: deadwood 2♣ 3♦ 4♠ A♦ A♠ = 11 -> discard 4♠ -> 7
    u.apply(200 + gc("4♠"))
    check(u.scores == [0, 7 - 6 + 25], "gin: undercut — defender 6 (7♥ laid off) vs knocker 7 scores 1 + 25")

    // Stock exhaustion = wash.
    var w = GinRummy(hands: [gcs("2♥ 4♥ 6♥ 8♥ 10♥ 3♠ 5♠ 9♦ J♦ K♣"), gcs("2♣ 4♣ 6♣ 8♣ 10♣ 3♦ 5♦ 7♦ J♠ K♦")],
                     pile: [gc("Q♣")], stock: gcs("A♠ 2♠ Q♥"))
    w.apply(0); w.apply(100 + gc("Q♥"))
    check(w.phase == .showdown && w.scores == [0, 0] && (w.statusNote ?? "").contains("WASH"), "gin: stock down to 2 = wash")

    // Game end.
    var e = GinRummy(hands: [gcs("A♣ 2♣ 3♣ 7♥ 7♦ 7♠ J♠ Q♠ K♠ 5♦"), gcs("2♥ 4♥ 6♥ 8♥ 10♥ 3♠ 5♠ 9♦ J♦ K♣")],
                     pile: [gc("4♣")], stock: gcs("8♦ 8♣ 7♣ 6♣ 4♦"), scores: [40, 90])
    e.apply(1); e.apply(200 + gc("5♦"))
    check(e.isOver && e.winner == 0 && e.scores[0] == 40 + defDW + 25 + 100, "gin: reaching 100 wins (+100 game bonus)")

    // Random playouts + determinism.
    for seed in [1, 2, 3, 4] as [UInt64] { let r = randomPlayout(GinRummy(seed: seed), cap: 20000); check(r.isOver, "gin: seed \(seed) finishes") }
    var d1 = GinRummy(seed: 9), d2 = GinRummy(seed: 9)
    for _ in 0..<200 where !d1.isOver { let i = rnd(d1.legalMoves().count); d1.apply(d1.legalMoves()[i]); d2.apply(d2.legalMoves()[i]) }
    check(d1.hands == d2.hands && d1.stock == d2.stock && d1.scores == d2.scores, "gin: same seed + moves replays")

    // AI: legal; takes a discard that completes a meld; level 2 avoids feeding a known pickup.
    var a = GinRummy(seed: 3)
    for _ in 0..<80 where !a.isOver {
        for lv in 0...3 { let i = a.customAI(level: lv)!; check(i >= 0 && i < a.legalMoves().count, "gin: AI L\(lv) legal") }
        a.apply(a.legalMoves()[a.customAI(level: 2)!])
    }
    let t = GinRummy(hands: [gcs("7♥ 7♦ 2♣ 4♦ 6♠ 8♣ 10♥ Q♠ K♦ J♣"), gcs("2♥ 4♥ 6♥ 8♥ 10♣ 3♠ 5♠ 9♦ J♦ K♣")],
                     pile: [gc("7♠")], stock: gcs("8♦ 8♠ 7♣ 6♣ 4♣"))
    for lv in 1...3 { check(t.customAI(level: lv) == 1, "gin: AI L\(lv) takes the 7♠ for a set") }
    var dz = GinRummy(hands: [gcs("2♥ 3♥ 4♥ 9♣ 9♦ 9♠ K♣ K♦ 5♣ Q♥"), gcs("2♣ 4♣ 6♣ 8♣ 10♣ 3♦ 5♦ 7♦ J♠ 8♠")],
                      pile: [gc("A♠")], stock: gcs("A♦ 2♦ 3♣ 4♠ 6♦ 7♣ J♥"))
    dz.known[1] = 1 << UInt64(gc("Q♣"))      // the opponent picked up the Q♣ earlier (and holds it)
    dz.hands[1] |= 1 << UInt64(gc("Q♣")); dz.hands[1] &= ~(1 << UInt64(gc("8♠")))
    dz.apply(0)     // draws J♥ -> deadwood candidates K♣ K♦ 5♣ Q♥ J♥
    check(dz.legalMoves()[dz.customAI(level: 2)!] % 100 == gc("K♦"), "gin: L2 won't feed the opponent's Q♣ (K♦, not K♣/Q♥)")
    check(dz.legalMoves()[dz.customAI(level: 1)!] % 100 != gc("5♣"), "gin: L1 sheds high deadwood first")

    // Hidden information: swap an opponent card with a stock card -> same choice.
    var hgame = GinRummy(seed: 21)
    for _ in 0..<9 { hgame.apply(hgame.legalMoves()[hgame.customAI(level: 2)!]) }
    if hgame.phase != .discard { hgame.apply(0) }
    var h2 = hgame
    let opp = 1 - h2.turn
    let oc = (h2.hands[opp] & ~h2.known[opp]).trailingZeroBitCount
    let sc = h2.stock[0]
    h2.hands[opp] = (h2.hands[opp] & ~(1 << UInt64(oc))) | (1 << UInt64(sc)); h2.stock[0] = oc
    for lv in 1...2 { check(hgame.customAI(level: lv) == h2.customAI(level: lv), "gin: L\(lv) ignores hidden cards") }
    var r1 = GTestRNG(s: 5), r2 = GTestRNG(s: 5)
    check(hgame.aiChoice(level: 3, rng: &r1, samples: 40) == h2.aiChoice(level: 3, rng: &r2, samples: 40), "gin: L3 sampling ignores hidden cards")

    // Strength + timing: games of L3 vs L1 and L2 vs L0.
    func match(_ l0: Int, _ l1: Int, seeds: Range<UInt64>) -> (Int, Double) {
        var wins = 0, worst = 0.0
        for s in seeds {
            var m = GinRummy(seed: s)
            while !m.isOver {
                let t0 = Date()
                let i = m.customAI(level: m.current == 0 ? l0 : l1)!
                worst = max(worst, Date().timeIntervalSince(t0))
                m.apply(m.legalMoves()[i])
            }
            if m.winner == 0 { wins += 1 }
        }
        return (wins, worst)
    }
    let (w20, _) = match(2, 0, seeds: 0..<10)
    print("    L2 vs L0: \(w20)/10")
    check(w20 >= 7, "gin: L2 beats L0")
    let (w31, worst) = match(3, 1, seeds: 0..<8)
    print(String(format: "    L3 vs L1: %d/8, worst decision %.3f s", w31, worst))
    check(worst < 1.5, "gin: Nova < 1.5 s")
}
