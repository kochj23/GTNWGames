// Texas Hold'em engine checks. Called from main.swift as testPoker().
import Foundation

/// Card helper: rank 2...14 (J 11, Q 12, K 13, A 14); suit 0 ♠ 1 ♥ 2 ♦ 3 ♣.
private func pc(_ r: Int, _ s: Int = 0) -> UInt8 { UInt8(s * 13 + r - 2) }

private func ptexts(_ g: Poker) -> [String] { g.legalMoves().map { g.shape(of: $0).text } }

private func pPlay(_ g: inout Poker, _ t: String) {
    let ms = g.legalMoves()
    guard let m = ms.first(where: { g.shape(of: $0).text == t }) else {
        check(false, "poker: '\(t)' is legal for seat \(g.current) (have \(ptexts(g)))"); return
    }
    g.apply(m)
}

private func chipsTotal(_ g: Poker) -> Int { (0..<g.playerCount).map { g.score(of: $0) }.reduce(0, +) }

func testPoker() {
    print("Poker:")
    // Hand evaluator
    let E = Poker.eval7
    func cat(_ cs: [UInt8]) -> Int { E(cs) >> 20 }
    check(cat([pc(14), pc(13), pc(12), pc(11), pc(10), pc(2, 1), pc(3, 2)]) == 8, "eval: royal flush is a straight flush")
    check(cat([pc(14, 1), pc(2), pc(3, 2), pc(4), pc(5, 3), pc(9), pc(13, 1)]) == 4, "eval: wheel A-5 straight")
    check(E([pc(14, 1), pc(2), pc(3, 2), pc(4), pc(5, 3)]) < E([pc(2), pc(3, 2), pc(4), pc(5, 3), pc(6)]), "eval: wheel loses to 6-high straight")
    check(cat([pc(9), pc(9, 1), pc(9, 2), pc(9, 3), pc(2)]) == 7 && cat([pc(9), pc(9, 1), pc(9, 2), pc(4), pc(4, 1)]) == 6, "eval: quads, full house")
    check(cat([pc(9), pc(9, 1), pc(9, 2), pc(4), pc(4, 1), pc(4, 2), pc(2)]) == 6, "eval: two trips make a full house")
    check(cat([pc(2), pc(7), pc(9), pc(11), pc(13), pc(14, 1)]) == 5 && cat([pc(5), pc(6, 1), pc(7), pc(8), pc(9, 2)]) == 4, "eval: flush, straight")
    check(E([pc(14), pc(14, 1), pc(13), pc(5), pc(4, 2)]) > E([pc(14, 2), pc(14, 3), pc(12), pc(5, 1), pc(4, 3)]), "eval: pair kicker decides")
    check(E([pc(10), pc(10, 1), pc(4), pc(4, 1), pc(4, 2), pc(14)]) > E([pc(3), pc(3, 1), pc(3, 2), pc(2), pc(14)]), "eval: full house beats trips")
    check(cat([pc(8), pc(8, 1), pc(5), pc(5, 1), pc(3), pc(3, 1), pc(14)]) == 2 && E([pc(8), pc(8, 1), pc(5), pc(5, 1), pc(3), pc(3, 1), pc(14)]) > E([pc(8, 2), pc(8, 3), pc(5, 2), pc(5, 3), pc(13)]),
          "eval: best two of three pairs, ace kicker")

    // Heads-up: button posts the small blind and acts first pre-flop
    var g = Poker(players: 2, seed: 1)
    check(g.button == 0 && g.current == 0 && g.pot == 30 && g.stacks == [990, 980], "hu: button = SB 10, BB 20, SB to act")
    check(ptexts(g) == ["fold", "call 10", "raise to 40", "raise to 60", "all-in 1000"], "hu: fold/call/min/pot/all-in (\(ptexts(g)))")
    check(g.legalMoves().allSatisfy { g.shape(of: $0).path.isEmpty }, "poker: every action is a button")
    pPlay(&g, "call 10")
    check(g.current == 1 && ptexts(g).first == "check" && !ptexts(g).contains("fold"), "hu: big blind gets the option, no fold when checking is free")
    pPlay(&g, "check")
    check(g.board.count == 3 && g.current == 1, "hu: flop dealt, big blind acts first after the flop")
    check(ptexts(g) == ["check", "bet 20", "bet 40", "all-in 980"], "hu: bet sizes min / ½ pot / pot / all-in (\(ptexts(g)))")
    pPlay(&g, "check"); pPlay(&g, "check")
    check(g.board.count == 4, "hu: turn"); pPlay(&g, "check"); pPlay(&g, "check")
    check(g.board.count == 5, "hu: river"); pPlay(&g, "check"); pPlay(&g, "check")
    check(ptexts(g) == ["deal"] && chipsTotal(g) == 2000 && g.pot == 40, "hu: showdown, then the deal button (pot \(g.pot))")
    check(g.card(Cell(0, 1), viewer: 0) != "??" && g.card(Cell(0, 0), viewer: 1) != "??", "hu: showdown reveals both hands")
    check(g.statusNote?.contains("WINS") == true, "hu: result in the status line (\(g.statusNote ?? ""))")
    let dealer = g.current
    pPlay(&g, "deal")
    check(g.handNumber == 2 && g.button == 1 && dealer == 1 && g.current == 1, "hu: button moves, new hand")
    check(g.card(Cell(0, 0), viewer: 1) == "??" && g.card(Cell(0, 1), viewer: 1) != "??" && g.card(Cell(0, 0), viewer: nil) != "??", "hu: opponent's cards hidden, own shown, spectator sees all")
    pPlay(&g, "fold")
    check(g.stacks.reduce(0, +) == 2000 && g.legalMoves() == [.deal] && g.card(Cell(0, 1), viewer: 0) == nil, "hu: fold ends the hand, folded cards mucked")

    // Three-handed order: button 0, SB 1, BB 2, seat 0 first pre-flop; seat 1 first after the flop
    var t = Poker(players: 3, seed: 2)
    check(t.stacks == [1000, 990, 980] && t.current == 0, "3p: blinds left of the button, UTG acts first")
    pPlay(&t, "raise to 40")
    check(ptexts(t).contains("raise to 60") && !ptexts(t).contains("raise to 50"), "3p: min re-raise = last raise size")
    pPlay(&t, "fold")
    check(ptexts(t).contains("raise to 60") && ptexts(t).contains("raise to 85"), "3p: BB may re-raise (\(ptexts(t)))")
    pPlay(&t, "raise to 85")
    check(ptexts(t).contains("raise to 130") && ptexts(t).first == "fold", "3p: re-raise of 45 makes the next min 130 (\(ptexts(t)))")
    pPlay(&t, "call 45")
    check(t.board.count == 3 && t.current == 2, "3p: folded SB skipped, BB first on the flop")
    check(t.label(Cell(2, 1)) == "FOLD", "3p: folded seat labelled")

    // Showdown: aces beat kings; all-in runs the board out and ends a heads-up match
    let aa = [pc(14), pc(14, 1)], kk = [pc(13), pc(13, 1)], board = [pc(2, 2), pc(7, 3), pc(9, 1), pc(11, 2), pc(3)]
    var s = Poker(players: 2, seed: 3, preset: aa + kk + board)
    pPlay(&s, "all-in 1000"); pPlay(&s, "call 980")
    check(s.board.count == 5 && s.isOver && s.winner == 0 && s.stacks == [2000, 0] && s.legalMoves().isEmpty, "showdown: AA beats KK, match over")
    check(s.card(Cell(0, 1), viewer: 0) == "K♠", "showdown: loser's hand shown")
    // Split pot on a board straight flush
    var sp = Poker(players: 2, seed: 4, preset: [pc(2), pc(3, 1), pc(4, 3), pc(5, 1), pc(14, 2), pc(13, 2), pc(12, 2), pc(11, 2), pc(10, 2)])
    pPlay(&sp, "all-in 1000"); pPlay(&sp, "call 980")
    check(sp.stacks == [1000, 1000] && !sp.isOver, "showdown: board plays, pot split")

    // Side pots: stacks 100 / 300 / 1000. Seat 0 best, seat 1 second, seat 2 worst.
    let h0 = [pc(14), pc(14, 1)], h1 = [pc(13), pc(13, 1)], h2 = [pc(7, 2), pc(2, 3)]
    let dry = [pc(4, 2), pc(9, 3), pc(11, 1), pc(6, 3), pc(3, 1)]
    var sd = Poker(players: 3, seed: 5, preset: h0 + h1 + h2 + dry, stacks: [100, 300, 1000])
    pPlay(&sd, "all-in 100")
    pPlay(&sd, "all-in 300")
    check(ptexts(sd).contains("call 280") && !ptexts(sd).contains(where: { $0.hasPrefix("raise") || $0.hasPrefix("all-in") }), "side pot: nobody left to raise against")
    pPlay(&sd, "call 280")
    check(sd.stacks == [300, 400, 700] && chipsTotal(sd) == 1400, "side pot: main 300 to seat 0, side 400 to seat 1, seat 2 keeps 700 (\(sd.stacks))")
    var sd2 = Poker(players: 3, seed: 5, preset: h2 + h1 + h0 + dry, stacks: [100, 300, 1000])
    pPlay(&sd2, "all-in 100"); pPlay(&sd2, "all-in 300"); pPlay(&sd2, "call 280")
    check(sd2.stacks == [0, 0, 1400] && sd2.isOver && sd2.winner == 2, "side pot: big stack with the best hand takes every pot")
    var sd3 = Poker(players: 3, seed: 5, preset: h1 + h0 + h2 + dry, stacks: [100, 300, 1000])
    pPlay(&sd3, "all-in 100"); pPlay(&sd3, "all-in 300"); pPlay(&sd3, "call 280")
    check(sd3.stacks == [0, 700, 700], "side pot: middle stack wins main + side (\(sd3.stacks))")
    // Uncalled chips come back: big stack bets more than the all-in can call
    var un = Poker(players: 2, seed: 6, preset: kk + aa + board, stacks: [1000, 200])
    pPlay(&un, "all-in 1000"); pPlay(&un, "call 180")
    check(un.stacks == [800, 400] && un.isOver == false, "side pot: uncalled 800 returned (\(un.stacks))")

    // Incomplete all-in raise doesn't reopen the betting
    var ic = Poker(players: 3, seed: 7, preset: [], stacks: [1000, 1000, 50])
    pPlay(&ic, "raise to 40"); pPlay(&ic, "call 30")
    check(ptexts(ic) == ["fold", "call 20", "all-in 50"], "incomplete: short BB can only shove for 50")
    pPlay(&ic, "all-in 50")
    check(ic.current == 0 && ptexts(ic) == ["fold", "call 10"], "incomplete: raiser may only call/fold (\(ptexts(ic)))")
    pPlay(&ic, "call 10"); pPlay(&ic, "call 10")
    check(ic.board.count == 3 && ic.pot == 150 && ic.label(Cell(2, 2)) == "ALL-IN", "incomplete: then the flop")

    // Blinds rise every 10 hands; the 60-hand cap ends the match with the biggest stack
    var b = Poker(players: 2, seed: 8)
    while b.handNumber < 11 { pPlay(&b, b.legalMoves().contains(.deal) ? "deal" : "fold") }
    check(b.blinds.small == 15 && b.blinds.big == 30 && b.statusNote?.contains("15/30") == true, "blinds rise to 15/30 at hand 11")
    while !b.isOver { pPlay(&b, b.legalMoves().contains(.deal) ? "deal" : (ptexts(b).contains("check") ? "check" : "call \(min(b.blinds.small, b.stacks[b.current]))")) }
    check(b.handNumber <= 60 && b.isOver, "cap: match over by hand 60 (\(b.handNumber))")
    let most = b.stacks.max()!
    check(b.winner == (b.stacks.filter { $0 == most }.count == 1 ? b.stacks.firstIndex(of: most) : nil), "cap: most chips wins (\(b.stacks))")
    check(chipsTotal(b) == 2000, "cap: chips conserved")

    // Random playouts: chips conserved, all seat counts, determinism
    for n in 2...6 {
        for seed in UInt64(1)...3 {
            var a = Poker(players: n, seed: seed * 31 + UInt64(n)), c = a
            var k = 0
            while !a.isOver {
                let i = rnd(a.legalMoves().count); a.apply(a.legalMoves()[i]); c.apply(c.legalMoves()[i]); k += 1
                if chipsTotal(a) != n * 1000 { check(false, "poker \(n)p: chips conserved (ply \(k))") }
                if a.legalMoves().isEmpty != a.isOver { check(false, "poker \(n)p: moves exist while not over") }
            }
            check(a.winner == c.winner && a.stacks == c.stacks && a.handNumber == c.handNumber, "poker \(n)p: seed + indices replay identically (\(k) plies, \(a.handNumber) hands)")
            if let w = a.winner { check(a.stacks[w] == a.stacks.max()!, "poker \(n)p: winner has the most chips") }
            _ = randomPlayout(Poker(players: n, seed: seed &* 99))
        }
    }
    let d1 = Poker(players: 4, seed: 11), d2 = Poker(players: 4, seed: 12)
    check((0..<4).contains { d1.card(Cell(0, $0), viewer: nil) != d2.card(Cell(0, $0), viewer: nil) }, "poker: different seeds deal differently")
    check(d1.evaluate(for: 0) + d1.evaluate(for: 1) + d1.evaluate(for: 2) + d1.evaluate(for: 3) == 0, "poker: evaluate is zero-sum")

    // AI
    for n in [2, 6] {
        for lv in 0...3 {
            var a = Poker(players: n, seed: 20 + UInt64(lv))
            for _ in 0..<30 where !a.isOver {
                let i = a.customAI(level: lv)
                check(i != nil && (0..<a.legalMoves().count).contains(i!), "poker \(n)p: level \(lv) returns a legal index")
                a.apply(a.legalMoves()[i!])
            }
        }
    }
    // Strong hands don't fold; trash folds to a shove (levels 1-3)
    for lv in 1...3 {
        var sys = SystemRandomNumberGenerator()
        let x = Poker(players: 2, seed: 30, preset: aa + [pc(7, 2), pc(2, 3)])
        check(x.shape(of: x.legalMoves()[x.decide(level: lv, using: &sys)!]).text.hasPrefix("raise") || x.shape(of: x.legalMoves()[x.decide(level: lv, using: &sys)!]).text.hasPrefix("all-in"), "poker L\(lv): aces raise pre-flop")
        var y = Poker(players: 2, seed: 31, preset: aa + [pc(7, 2), pc(2, 3)])
        pPlay(&y, "all-in 1000")
        check(y.shape(of: y.legalMoves()[y.decide(level: lv, using: &sys)!]).text == "fold", "poker L\(lv): 7-2 folds to a shove")
        var z = Poker(players: 2, seed: 32, preset: [pc(7, 2), pc(2, 3)] + aa)
        pPlay(&z, "all-in 1000")
        check(z.shape(of: z.legalMoves()[z.decide(level: lv, using: &sys)!]).text == "call 980", "poker L\(lv): aces call a shove")
    }
    // The nuts on the river bets/raises (levels 2-3)
    for lv in 2...3 {
        var r = Poker(players: 2, seed: 33, preset: [pc(14), pc(13)] + [pc(4, 1), pc(4, 2)] + [pc(12), pc(11), pc(10), pc(2, 1), pc(7, 3)])
        pPlay(&r, "call 10"); pPlay(&r, "check")
        for _ in 0..<4 { pPlay(&r, "check") }
        var sys = SystemRandomNumberGenerator()
        let txt = r.shape(of: r.legalMoves()[r.decide(level: lv, using: &sys)!]).text
        check(r.board.count == 5 && r.current == 1, "poker: river reached")
        pPlay(&r, "check")
        let txt2 = r.shape(of: r.legalMoves()[r.decide(level: lv, using: &sys)!]).text
        check(!txt.isEmpty && (txt2.hasPrefix("bet") || txt2.hasPrefix("all-in")), "poker L\(lv): royal flush bets the river (\(txt2))")
    }
    // Hidden information: only the unseen cards differ -> same choice (same sampling RNG)
    for lv in 0...3 {
        for (mine, tbl) in [(aa, board), ([pc(9), pc(8)], board), ([pc(7, 2), pc(2, 3)], [pc(7), pc(7, 1), pc(9, 1), pc(5, 2), pc(13, 3)])] {
            let othersA = [pc(13), pc(13, 1), pc(5), pc(6)], othersB = [pc(3), pc(4), pc(12, 3), pc(12, 1)]
            var a = Poker(players: 3, seed: 40, preset: mine + othersA + tbl)
            var c = Poker(players: 3, seed: 41, preset: mine + othersB + tbl)
            var r1 = SeededRNG(seed: 5), r2 = SeededRNG(seed: 5)
            check(a.decide(level: lv, using: &r1) == c.decide(level: lv, using: &r2), "poker L\(lv): pre-flop choice ignores unseen cards")
            // to the flop, then seat 1 (fixed cards) decides
            let p1 = [pc(10, 2), pc(10, 3)]
            a = Poker(players: 3, seed: 40, preset: [pc(5), pc(6)] + p1 + [pc(13), pc(13, 1)] + tbl)
            c = Poker(players: 3, seed: 41, preset: [pc(3), pc(4)] + p1 + [pc(12, 3), pc(12, 1)] + tbl)
            pPlay(&a, "call 20"); pPlay(&a, "call 10"); pPlay(&a, "check")
            pPlay(&c, "call 20"); pPlay(&c, "call 10"); pPlay(&c, "check")
            check(a.current == 1 && a.board == c.board && a.board.count == 3, "poker: flop with seat 1 to act")
            var r3 = SeededRNG(seed: 6), r4 = SeededRNG(seed: 6)
            check(a.decide(level: lv, using: &r3) == c.decide(level: lv, using: &r4), "poker L\(lv): flop choice ignores unseen cards")
        }
    }
    // Strength: level 2 beats loose-random heads-up most of the time
    var l2wins = 0
    for m in 0..<6 {
        var a = Poker(players: 2, seed: 60 + UInt64(m))
        let strong = m % 2
        while !a.isOver { a.apply(a.legalMoves()[a.customAI(level: a.current == strong ? 2 : 0)!]) }
        if a.winner == strong { l2wins += 1 }
    }
    check(l2wins >= 4, "poker: level 2 beats level 0 heads-up (\(l2wins)/6)")
    var l3wins = 0
    for m in 0..<4 {
        var a = Poker(players: 3, seed: 70 + UInt64(m))
        while !a.isOver { a.apply(a.legalMoves()[a.customAI(level: a.current == 0 ? 3 : 1)!]) }
        if a.winner == 0 { l3wins += 1 }
    }
    print("    level 3 vs two level-1 seats: \(l3wins)/4 matches")

    // Nova timing: 6 seats, pre-flop and later streets
    var worst = 0.0, total = 0.0, moves = 0
    for seed in UInt64(80)...82 {
        var a = Poker(players: 6, seed: seed)
        for _ in 0..<60 where !a.isOver {
            let st = Date(); let i = a.customAI(level: 3)!; let dt = Date().timeIntervalSince(st)
            worst = max(worst, dt); total += dt; moves += 1
            a.apply(a.legalMoves()[i])
        }
    }
    print("    Nova move (6 seats): worst \(String(format: "%.4f", worst)) s, mean \(String(format: "%.4f", total / Double(moves))) s")
    check(worst < 1.5, "poker: Nova answers in < 1.5 s")
}
