// Backgammon engine checks. Called from main.swift as testBackgammon().
import Foundation

/// counts per seat: rel points (0 = off, 25 = bar); unlisted checkers are borne off.
private func bgCounts(_ pts: [Int: Int]) -> [Int] {
    var a = Array(repeating: 0, count: 26)
    for (r, k) in pts { a[r] = k }
    a[0] += 15 - a.reduce(0, +)
    return a
}

private func bgSnapshot(_ g: Backgammon) -> [Int] { g.layout.cells.flatMap { [g.occupant($0) ?? -1, g.stack($0)] } + [g.current] }

func testBackgammon() {
    print("Backgammon:")
    let g = Backgammon(seed: 1)
    check(g.pips(0) == 167 && g.pips(1) == 167, "bg: both sides start at 167 pips")
    check(g.layout.cells.filter { g.occupant($0) == 0 }.map(g.stack).reduce(0, +) == 15, "bg: seat 0 has 15 checkers on the board")
    check(g.stack(Backgammon.pointCell(6)) == 5 && g.occupant(Backgammon.pointCell(6)) == 0, "bg: seat 0 has 5 on its 6-point")
    check(g.stack(Backgammon.pointCell(19)) == 5 && g.occupant(Backgammon.pointCell(19)) == 1, "bg: seat 1 has 5 on point 19")
    check(Backgammon.pointCell(1) == Cell(12, 1) && Backgammon.pointCell(12) == Cell(0, 1)
          && Backgammon.pointCell(13) == Cell(0, 0) && Backgammon.pointCell(24) == Cell(12, 0), "bg: points 1-12 bottom right->left, 13-24 top left->right")
    check(g.point(Backgammon.pointCell(1)).y > g.point(Backgammon.pointCell(24)).y, "bg: seat 0's home is at the bottom")
    check(g.cellStyle(Backgammon.pointCell(3)) == .triangle(up: true) && g.cellStyle(Backgammon.pointCell(20)) == .triangle(up: false), "bg: triangles point inward")
    check(g.cellStyle(Cell(6, 0)) == .blank && g.cellStyle(Cell(14, 1)) == .blank, "bg: bar and tray are blank cells")
    check(Set(g.layout.cells).count == 28, "bg: 24 points + 2 bars + 2 trays")
    check(g.statusNote == "ROLL \(g.roll.0)·\(g.roll.1)", "bg: statusNote shows the roll (\(g.statusNote ?? ""))")
    check(g.pieceStyle == .disc && g.score(of: 0) == 0, "bg: discs, score = borne off")

    // a turn: current stays until the dice are used
    var t = Backgammon(seed: 1)
    let n = t.dice.count
    for k in 0..<n {
        check(t.current == 0, "bg: still seat 0 for sub-move \(k + 1)/\(n)")
        t.apply(t.legalMoves()[0])
    }
    check(t.current == 1, "bg: turn passes once the dice are used")

    // doubles = four moves
    var dbl = Backgammon(counts: [bgCounts([13: 4, 6: 5, 8: 3, 24: 2]), bgCounts([13: 5, 6: 5, 8: 3, 24: 2])], dice: [3, 3])
    check(dbl.dice.count == 4, "bg: doubles give four moves")
    for _ in 0..<3 { dbl.apply(dbl.legalMoves()[0]); check(dbl.current == 0, "bg: doubles keep the turn") }
    check(dbl.statusNote == "ROLL 3·3 — LEFT 3", "bg: statusNote shows the dice left (\(dbl.statusNote ?? ""))")
    dbl.apply(dbl.legalMoves()[0]); check(dbl.current == 1, "bg: doubles end after four")

    // must use both dice: 8/2 is blocked, so 8/7 then 7/1 is forced
    let opp1 = bgCounts([23: 2, 15: 13])   // seat 1 blocks MY rel 2 (its rel 23); its others on my rel 10
    var both = Backgammon(counts: [bgCounts([8: 1, 24: 0]), opp1], dice: [6, 1])
    let bm = both.legalMoves()
    check(bm.count == 1 && bm[0] == BackgammonMove(from: 8, to: 7, die: 1), "bg: must play the order that uses both dice")
    both.apply(bm[0]); check(both.current == 0 && both.legalMoves() == [BackgammonMove(from: 7, to: 1, die: 6)], "bg: ...then the 6")

    // only one die playable -> must use the larger
    let me2 = bgCounts([13: 1, 24: 14])
    let op2 = bgCounts([7: 2, 6: 2, 23: 2, 10: 9])          // blocks my 18, 19, 2; its rest on my 15
    let one = Backgammon(counts: [me2, op2], dice: [6, 5])
    check(one.legalMoves() == [BackgammonMove(from: 13, to: 7, die: 6)], "bg: if only one die can be used, it must be the larger")

    // no move at all -> exactly one empty-path pass
    var closed = Backgammon(counts: [bgCounts([25: 1, 13: 14]), bgCounts([1: 2, 2: 2, 3: 2, 4: 2, 5: 2, 6: 2, 24: 3])], dice: [4, 2])
    let pm = closed.legalMoves()
    check(pm.count == 1 && closed.shape(of: pm[0]).path.isEmpty && closed.shape(of: pm[0]).text == "no move", "bg: closed board offers one 'no move'")
    closed.apply(pm[0]); check(closed.current == 1 && !closed.legalMoves().isEmpty, "bg: 'no move' passes the turn and rolls for the other side")

    // bar entry is forced, and hitting sends a blot to the bar
    let barG = Backgammon(counts: [bgCounts([25: 1, 13: 14]), bgCounts([4: 1, 1: 14])], dice: [3, 5])
    let barM = barG.legalMoves()
    check(!barM.isEmpty && barM.allSatisfy { $0.from == 25 }, "bg: a checker on the bar must enter first")
    var hitG = Backgammon(counts: [bgCounts([13: 15]), bgCounts([17: 1, 1: 14])], dice: [5, 1])   // their 17 = my 8
    let hm = hitG.legalMoves().first { $0.to == 8 }!
    check(hitG.shape(of: hm).isCapture && hitG.shape(of: hm).text == "13/8*", "bg: hitting a blot is a capture (13/8*)")
    hitG.apply(hm)
    check(hitG.onBar(1) == 1 && hitG.stack(Cell(6, 1)) == 1 && hitG.occupant(Cell(6, 1)) == 1, "bg: the hit checker is on the bar")
    check(hitG.current == 0, "bg: still my turn for the 1")

    // bearing off
    let off = Backgammon(counts: [bgCounts([5: 1, 3: 1]), bgCounts([24: 1, 1: 1])], dice: [6, 4])
    let om = off.legalMoves()
    check(om.contains(BackgammonMove(from: 5, to: 0, die: 6)) && !om.contains(BackgammonMove(from: 3, to: 0, die: 6)), "bg: a high die bears off the highest checker only")
    check(!om.contains(BackgammonMove(from: 3, to: 0, die: 4)), "bg: can't over-bear from 3 while 5 is occupied")
    let os = off.shape(of: BackgammonMove(from: 5, to: 0, die: 6))
    check(os.path == [Backgammon.pointCell(5), Cell(14, 1)], "bg: bear-off path is [point, tray]")
    let noOff = Backgammon(counts: [bgCounts([7: 1, 3: 1]), bgCounts([24: 1, 1: 1])], dice: [3, 4])
    check(!noOff.legalMoves().contains { $0.to == 0 && $0.from == 3 }, "bg: no bearing off with a checker outside home")
    // seat 1 bears off to the TOP tray
    // bearing off the last checker counts as using every die (2/off is legal although 2/1, 1/off uses both)
    let off1 = Backgammon(counts: [bgCounts([20: 1]), bgCounts([2: 1])], dice: [2, 1], current: 1)
    check(off1.legalMoves().contains(BackgammonMove(from: 2, to: 0, die: 2)), "bg: bearing off the last checker is legal even with a die left")
    check(off1.shape(of: off1.legalMoves().first { $0.to == 0 }!).path.last == Cell(14, 0), "bg: seat 1's tray is top right")

    // win
    var win = Backgammon(counts: [bgCounts([2: 1, 1: 1]), bgCounts([20: 3])], dice: [2, 1])
    win.apply(win.legalMoves()[0]); win.apply(win.legalMoves()[0])
    check(win.isOver && win.winner == 0 && win.score(of: 0) == 15 && win.legalMoves().isEmpty, "bg: last checker off wins")

    // AI: legal index at all levels, takes the win: 5/off + 1/off wins; 5/4 first doesn't
    let ai0 = Backgammon(seed: 3)
    for lv in 0...3 { check((0..<ai0.legalMoves().count).contains(ai0.customAI(level: lv)!), "bg: AI level \(lv) returns a legal index") }
    let fin = Backgammon(counts: [bgCounts([5: 1, 1: 1]), bgCounts([12: 3, 13: 2])], dice: [5, 1])
    check(fin.legalMoves().contains(BackgammonMove(from: 5, to: 4, die: 1)), "bg: the losing alternative 5/4 is legal")
    for lv in 1...3 {
        var s = fin
        while !s.isOver && s.current == 0 { s.apply(s.legalMoves()[s.customAI(level: lv)!]) }
        check(s.isOver && s.winner == 0, "bg: AI level \(lv) finds the winning sequence")
    }
    // AI hits a blot in its home board when it can make the point at the same time (the classic good play)
    let hp = Backgammon(counts: [bgCounts([8: 3, 6: 5, 13: 5, 24: 2]), bgCounts([20: 1, 24: 2, 13: 5, 8: 3, 6: 4])], dice: [3, 1])
    for lv in 2...3 {
        var s = hp
        let a = s.legalMoves()[s.customAI(level: lv)!]; s.apply(a)
        let b = s.legalMoves()[s.customAI(level: lv)!]; s.apply(b)
        check(s.count(seat: 0, point: 5) == 2 && s.onBar(1) == 1, "bg: AI level \(lv) hits and makes the 5-point (\(a.from)/\(a.to) \(b.from)/\(b.to))")
    }

    // determinism + random playouts (legalMoves never empty)
    for seed: UInt64 in [1, 2, 3, 77, 4242] { randomPlayout(Backgammon(seed: seed), cap: 6000) }
    var r1 = Backgammon(seed: 9), r2 = Backgammon(seed: 9), same = true
    for k in 0..<400 where !r1.isOver {
        let i = (k * 31) % r1.legalMoves().count
        r1.apply(r1.legalMoves()[i]); r2.apply(r2.legalMoves()[i])
        same = same && bgSnapshot(r1) == bgSnapshot(r2) && r1.statusNote == r2.statusNote
    }
    check(same, "bg: same seed + same indices replay identically")
    check(Backgammon(seed: 9).statusNote == Backgammon(seed: 9).statusNote, "bg: same seed, same first roll")

    // strength: AI level vs level, full games
    func match(_ a: Int, _ b: Int, games: Int) -> Int {
        var wins = 0
        for s in 0..<games {
            var x = Backgammon(seed: UInt64(1000 + s))
            let lv = s % 2 == 0 ? [a, b] : [b, a]       // swap seats
            while !x.isOver { x.apply(x.legalMoves()[x.customAI(level: lv[x.current])!]) }
            if x.winner == (s % 2 == 0 ? 0 : 1) { wins += 1 }
        }
        return wins
    }
    let w10 = match(1, 0, games: 20), w21 = match(2, 1, games: 100)
    print("    level 1 vs level 0: \(w10)/20, level 2 vs level 1: \(w21)/100 (L3 vs L2 measured offline: 280/500)")
    check(w10 >= 16, "bg: level 1 clearly beats level 0")
    check(w21 >= 52, "bg: level 2 beats level 1")

    // Nova timing over a full game, worst move
    var tg = Backgammon(seed: 31)
    var worst = 0.0, total = 0.0, calls = 0
    while !tg.isOver {
        let s = Date(); let i = tg.customAI(level: 3)!; let dt = Date().timeIntervalSince(s)
        worst = max(worst, dt); total += dt; calls += 1
        tg.apply(tg.legalMoves()[i])
    }
    print("    Nova: \(calls) sub-moves, worst \(String(format: "%.3f", worst)) s, mean \(String(format: "%.4f", total / Double(calls))) s")
    check(worst < 1.5, "bg: Nova answers < 1.5 s")
}
