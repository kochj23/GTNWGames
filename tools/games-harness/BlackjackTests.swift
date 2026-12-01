// Blackjack engine checks. Called from main.swift as testBlackjack().
import Foundation

/// Card helper: rank 1 = A, 2...10, 11 J, 12 Q, 13 K; suit 0 ♠ 1 ♥ 2 ♦ 3 ♣.
private func bc(_ r: Int, _ s: Int = 0) -> UInt8 { UInt8(s * 13 + r - 1) }

/// Plays the move whose text is `t` (fails the check if it isn't legal).
private func bjPlay(_ g: inout Blackjack, _ t: String) {
    let ms = g.legalMoves()
    guard let m = ms.first(where: { g.shape(of: $0).text == t }) else {
        check(false, "bj: '\(t)' is legal (have \(ms.map { g.shape(of: $0).text }))"); return
    }
    g.apply(m)
}

private func texts(_ g: Blackjack) -> [String] { g.legalMoves().map { g.shape(of: $0).text } }

func testBlackjack() {
    print("Blackjack:")
    let g0 = Blackjack(seed: 1)
    check(texts(g0) == ["bet 10", "bet 25", "bet 50", "bet 100"] && g0.current == 0 && g0.chips == 1000, "bj: opens with four bets, player to act, 1000 chips")
    check(g0.legalMoves().allSatisfy { g0.shape(of: $0).path.isEmpty }, "bj: every action is a button (empty path)")
    check(g0.marker(Cell(13, 0)) == "312" && g0.card(Cell(13, 0), viewer: 0) == "??", "bj: 6-deck shoe of 312, face down")
    check(g0.stack(Cell(13, 4)) == 1000 && g0.occupant(Cell(13, 4)) == 0 && g0.label(Cell(13, 4)) == "BANK", "bj: bank stack")

    // Plain hand: 10+6 vs 7 (hole 9). Hit a 5 -> 21 stands automatically; dealer 16 hits K, busts.
    var g = Blackjack(seed: 1, rigged: [bc(10), bc(7, 1), bc(6), bc(9, 2), bc(5), bc(13)])
    bjPlay(&g, "bet 10")
    check(g.chips == 990 && g.current == 0 && texts(g) == ["hit", "stand", "double"], "bj: dealt — hit/stand/double, no split on unpaired")
    check(g.card(Cell(0, 2), viewer: 0) == "10♠" && g.card(Cell(0, 0), viewer: 0) == "7♥", "bj: player and upcard face up")
    check(g.card(Cell(1, 0), viewer: 0) == "??" && g.card(Cell(1, 0), viewer: 1) == "??" && g.card(Cell(1, 0), viewer: nil) == "9♦", "bj: hole card hidden (spectator sees it)")
    check(g.runningCount == 0, "bj: count skips the hole card (10 -1, 7 0, 6 +1)")
    check(g.stack(Cell(13, 2)) == 10 && g.marker(Cell(13, 2)) == "16", "bj: bet stack and hand total shown")
    bjPlay(&g, "hit")
    check(g.current == 1 && texts(g) == ["hit"], "bj: 21 ends the player's turn; dealer on 16 must hit")
    check(g.card(Cell(1, 0), viewer: 0) == "9♦", "bj: hole card revealed for the dealer's turn")
    check(g.runningCount == 1, "bj: count = +1 after the 5 and the hole 9")
    bjPlay(&g, "hit")
    check(texts(g) == ["stand"], "bj: dealer 26 stands (busted)")
    bjPlay(&g, "stand")
    check(g.chips == 1010 && g.current == 0 && g.handsPlayed == 1 && texts(g).first == "bet 10", "bj: win pays 1:1, back to betting")
    check(g.statusNote?.contains("WIN +10") == true, "bj: status shows the result (\(g.statusNote ?? ""))")
    check(g.card(Cell(0, 2), viewer: 0) == "10♠", "bj: last hand's cards stay on the table until the next bet")

    // Blackjack pays 3:2
    var n = Blackjack(seed: 2, rigged: [bc(1), bc(9), bc(13), bc(8)])
    bjPlay(&n, "bet 25")
    check(n.chips == 1037 && n.handsPlayed == 1 && n.current == 0, "bj: natural pays 3:2 at once (25 -> +37)")
    var n2 = Blackjack(seed: 2, rigged: [bc(1), bc(9), bc(13), bc(8)])
    bjPlay(&n2, "bet 10")
    check(n2.chips == 1015, "bj: natural 10 -> +15")
    // Dealer peeks: dealer natural beats 19 at once; both naturals push
    var p = Blackjack(seed: 3, rigged: [bc(10), bc(1), bc(9), bc(12)])
    bjPlay(&p, "bet 50")
    check(p.chips == 950 && p.handsPlayed == 1 && p.card(Cell(1, 0), viewer: 0) == "Q♠", "bj: dealer blackjack wins at once, hole shown")
    var pp = Blackjack(seed: 3, rigged: [bc(1), bc(1, 1), bc(11), bc(12)])
    bjPlay(&pp, "bet 50")
    check(pp.chips == 1000 && pp.statusNote?.contains("PUSH") == true, "bj: natural vs natural pushes")

    // Dealer stands on soft 17; player 18 wins
    var s17 = Blackjack(seed: 4, rigged: [bc(10), bc(1), bc(8), bc(6)])
    bjPlay(&s17, "bet 10"); bjPlay(&s17, "stand")
    check(s17.current == 1 && texts(s17) == ["stand"], "bj: dealer stands on soft 17")
    bjPlay(&s17, "stand")
    check(s17.chips == 1010, "bj: 18 beats soft 17")
    // Push on equal totals
    var eq = Blackjack(seed: 4, rigged: [bc(10), bc(10, 1), bc(8), bc(8, 1)])
    bjPlay(&eq, "bet 10"); bjPlay(&eq, "stand"); bjPlay(&eq, "stand")
    check(eq.chips == 1000, "bj: 18 v 18 pushes")

    // Double: 5+6 v 6 (hole 10), double draws 10 = 21, dealer 16 hits a 10, busts
    var d = Blackjack(seed: 5, rigged: [bc(5), bc(6), bc(6, 1), bc(10), bc(10, 1), bc(10, 2)])
    bjPlay(&d, "bet 10"); bjPlay(&d, "double")
    check(d.current == 1 && d.chips == 980 && d.stack(Cell(13, 2)) == 20, "bj: double doubles the bet, one card, turn over")
    bjPlay(&d, "hit"); bjPlay(&d, "stand")
    check(d.chips == 1020, "bj: doubled win pays 2 x 20")

    // Split 8s v 9 (hole 10): hand A 8+3 doubles to 21, hand B 8+2 stands on 10 and loses to 19
    var sp = Blackjack(seed: 6, rigged: [bc(8), bc(9), bc(8, 1), bc(10), bc(3), bc(2), bc(10, 2)])
    bjPlay(&sp, "bet 10")
    check(texts(sp) == ["hit", "stand", "double", "split"], "bj: pair offers split")
    bjPlay(&sp, "split")
    check(sp.chips == 980 && sp.card(Cell(1, 2), viewer: 0) == "3♠" && sp.card(Cell(1, 3), viewer: 0) == "2♠", "bj: split makes two hands, one card each")
    check(!texts(sp).contains("split") && texts(sp).contains("double"), "bj: no resplit; double after split allowed")
    check(sp.label(Cell(13, 3)) == "SPLIT" && sp.stack(Cell(13, 3)) == 10, "bj: second bet shown")
    bjPlay(&sp, "double")
    check(sp.current == 0 && sp.card(Cell(2, 2), viewer: 0) == "10♦", "bj: after hand A, hand B plays")
    bjPlay(&sp, "stand")
    check(sp.current == 1 && texts(sp) == ["stand"], "bj: dealer 19 stands")
    bjPlay(&sp, "stand")
    check(sp.chips == 1010, "bj: split result +20 -10 (chips 1010, got \(sp.chips))")
    // Split aces: one card each, 21 after a split is not a natural (1:1)
    var sa = Blackjack(seed: 7, rigged: [bc(1), bc(9), bc(1, 1), bc(7), bc(13), bc(5), bc(2)])
    bjPlay(&sa, "bet 10"); bjPlay(&sa, "split")
    check(sa.current == 1, "bj: split aces get one card each and the dealer plays")
    bjPlay(&sa, "hit"); bjPlay(&sa, "stand")
    check(sa.chips == 1000, "bj: A+K after split pays 1:1, soft 16 loses to 18 (got \(sa.chips))")
    // Busting settles without the dealer's turn
    var bu = Blackjack(seed: 8, rigged: [bc(10), bc(7), bc(6), bc(9), bc(13)])
    bjPlay(&bu, "bet 10"); bjPlay(&bu, "hit")
    check(bu.current == 0 && bu.chips == 990 && bu.handsPlayed == 1 && bu.card(Cell(1, 0), viewer: 0) == "9♠", "bj: bust loses at once, hole shown")
    // Short stack: can't double or split without the chips; broke ends the match
    var sh = Blackjack(seed: 9, rigged: [bc(8), bc(9), bc(8, 1), bc(10), bc(5)], chips: 15)
    check(texts(sh) == ["bet 10"], "bj: only affordable bets")
    bjPlay(&sh, "bet 10")
    check(texts(sh) == ["hit", "stand"], "bj: no double/split without chips")
    bjPlay(&sh, "stand"); bjPlay(&sh, "stand")
    check(sh.isOver && sh.winner == 1 && sh.chips == 5 && sh.legalMoves().isEmpty, "bj: broke ends the match, house wins")

    // Ten hands end the match; winner by the 1000 line
    for seed in UInt64(1)...6 {
        var m = Blackjack(seed: seed)
        while !m.isOver { let i = m.customAI(level: 2)!; m.apply(m.legalMoves()[i]) }
        let expect: Int? = m.chips > 1000 ? 0 : (m.chips < 1000 ? 1 : nil)
        check((m.handsPlayed == 10 || m.chips < 10) && m.winner == expect, "bj: match ends after 10 hands or broke, winner by chips (\(m.chips))")
        check(m.evaluate(for: 0) == Double(m.chips - 1000) && m.evaluate(for: 1) == -m.evaluate(for: 0), "bj: evaluate is the zero-sum chip lead")
        check(m.score(of: 0) + m.score(of: 1) == 1000, "bj: scores are bankroll / house winnings")
    }

    // Reshuffle at the cut card
    var rs = Blackjack(seed: 10)
    var shuffled = false, last = 312
    for _ in 0..<200 {
        if rs.isOver { rs = Blackjack(seed: rs.chips == 0 ? 11 : UInt64(rs.chips)) }
        rs.apply(rs.legalMoves()[rs.customAI(level: 1)!])
        let left = Int(rs.marker(Cell(13, 0))!)!
        check(left >= 0, "bj: shoe never runs dry")
        if left > last { shuffled = true }
        last = left
    }
    check(shuffled, "bj: the shoe reshuffles")

    // AI: basic strategy spots (level 2), simple (level 1), the house, bet sizing (level 3)
    func spot(_ p1: Int, _ p2: Int, _ up: Int, level: Int = 2, chips: Int = 1000, count: Int = 0) -> String {
        var t = Blackjack(seed: 20, rigged: [bc(p1), bc(up), bc(p2, 1), bc(2, 2)], chips: chips, count: count)
        bjPlay(&t, "bet 10")
        var sys = SystemRandomNumberGenerator()
        return t.shape(of: t.legalMoves()[t.decide(level: level, using: &sys)!]).text
    }
    check(spot(10, 6, 10) == "hit" && spot(10, 6, 6) == "stand", "bj basic: 16 hits v 10, stands v 6")
    check(spot(10, 2, 4) == "stand" && spot(10, 2, 2) == "hit", "bj basic: 12 stands v 4, hits v 2")
    check(spot(5, 6, 6) == "double" && spot(5, 6, 1) == "hit", "bj basic: 11 doubles v 6, hits v A (S17)")
    check(spot(8, 8, 10) == "split" && spot(10, 10, 6) == "stand" && spot(5, 5, 6) == "double", "bj basic: split 8s, never 10s, 5s double")
    check(spot(1, 7, 9) == "hit" && spot(1, 7, 2) == "stand" && spot(1, 7, 5) == "double", "bj basic: soft 18 hit v 9, stand v 2, double v 5")
    check(spot(9, 9, 7) == "stand" && spot(9, 9, 8) == "split", "bj basic: 9s stand v 7, split v 8")
    check(spot(10, 6, 6, level: 1) == "hit" && spot(10, 7, 10, level: 1) == "stand", "bj simple: hits below 17")
    check(spot(10, 6, 10, level: 3, count: 2) == "stand" && spot(10, 6, 10, level: 3, count: -6) == "hit", "bj count: 16 v 10 stands at true count >= 0 (index play)")
    var house = Blackjack(seed: 1, rigged: [bc(10), bc(7, 1), bc(6), bc(9, 2), bc(5), bc(13)])
    bjPlay(&house, "bet 10"); bjPlay(&house, "hit")
    for lv in 0...3 { check(house.customAI(level: lv) == 0, "bj: the house plays its rule at level \(lv)") }
    func betAt(_ count: Int) -> String {
        let t = Blackjack(seed: 21, rigged: [], count: count)
        var sys = SystemRandomNumberGenerator()
        return t.shape(of: t.legalMoves()[t.decide(level: 3, using: &sys)!]).text
    }
    check(betAt(0) == "bet 10" && betAt(-10) == "bet 10" && betAt(13) == "bet 25" && betAt(25) == "bet 100", "bj count: bets ramp with the true count")
    for lv in 0...3 {
        for seed in UInt64(30)...33 {
            var t = Blackjack(seed: seed)
            for _ in 0..<12 where !t.isOver {
                let i = t.customAI(level: lv)
                check(i != nil && (0..<t.legalMoves().count).contains(i!), "bj: level \(lv) returns a legal index")
                t.apply(t.legalMoves()[i!])
            }
        }
    }

    // The AI sees only its cards, the upcard and the count: changing the hole card and the rest of the shoe
    // must not change its choice.
    for lv in 0...3 {
        for (p1, p2, up) in [(10, 6, 10), (5, 6, 6), (8, 8, 9), (1, 6, 3), (10, 2, 3)] {
            var a = Blackjack(seed: 40, rigged: [bc(p1), bc(up), bc(p2, 1), bc(2, 2)])
            var b = Blackjack(seed: 41, rigged: [bc(p1), bc(up), bc(p2, 1), bc(13, 3)])
            bjPlay(&a, "bet 10"); bjPlay(&b, "bet 10")
            var r1 = SeededRNG(seed: 9), r2 = SeededRNG(seed: 9)
            check(a.decide(level: lv, using: &r1) == b.decide(level: lv, using: &r2), "bj: level \(lv) ignores the hole card (\(p1),\(p2) v \(up))")
        }
    }

    // Determinism + random playouts
    for seed in UInt64(1)...8 {
        var a = Blackjack(seed: seed), b = Blackjack(seed: seed)
        var k = 0
        while !a.isOver { let i = rnd(a.legalMoves().count); a.apply(a.legalMoves()[i]); b.apply(b.legalMoves()[i]); k += 1 }
        check(b.isOver && a.chips == b.chips && a.winner == b.winner && a.statusNote == b.statusNote, "bj: seed \(seed) + indices replay identically (\(k) plies)")
        _ = randomPlayout(Blackjack(seed: seed &* 77))
    }
    check(Blackjack(seed: 5).card(Cell(13, 0), viewer: nil) == "??", "bj: seeded")
    var x = Blackjack(seed: 5), y = Blackjack(seed: 6)
    x.apply(.bet(10)); y.apply(.bet(10))
    check(x.card(Cell(0, 2), viewer: nil) != y.card(Cell(0, 2), viewer: nil) || x.card(Cell(1, 2), viewer: nil) != y.card(Cell(1, 2), viewer: nil)
          || x.card(Cell(0, 0), viewer: nil) != y.card(Cell(0, 0), viewer: nil), "bj: different seeds deal differently")

    // Strength: over many matches basic strategy + count loses less than the random player
    func avg(_ lv: Int) -> Double {
        var total = 0
        for seed in UInt64(100)..<UInt64(400) {
            var m = Blackjack(seed: seed)
            while !m.isOver { m.apply(m.legalMoves()[m.customAI(level: lv)!]) }
            total += m.chips - 1000
        }
        return Double(total) / 300
    }
    let a0 = avg(0), a2 = avg(2)
    print(String(format: "    avg result per match: L0 %.1f, L2 %.1f", a0, a2))
    check(a2 > a0, "bj: basic strategy beats random play on average")

    var worst = 0.0
    var t = Blackjack(seed: 50)
    while !t.isOver { let s = Date(); let i = t.customAI(level: 3)!; worst = max(worst, Date().timeIntervalSince(s)); t.apply(t.legalMoves()[i]) }
    print("    Nova move: worst \(String(format: "%.5f", worst)) s")
    check(worst < 0.1, "bj: Nova answers instantly")
}
