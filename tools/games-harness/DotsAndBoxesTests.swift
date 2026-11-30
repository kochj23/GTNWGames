// Dots & Boxes checks: grid styles, extra turns, double boxes, scoring/end, random playouts, chain-aware AI, timing.
import Foundation

func testDotsAndBoxes() {
    print("Dots & Boxes:")
    func i(_ c: Int, _ r: Int) -> Int { r * 11 + c }
    // box (bx,by) -> its edges
    func top(_ bx: Int, _ by: Int) -> Cell { Cell(2 * bx + 1, 2 * by) }
    func bottom(_ bx: Int, _ by: Int) -> Cell { Cell(2 * bx + 1, 2 * by + 2) }
    func left(_ bx: Int, _ by: Int) -> Cell { Cell(2 * bx, 2 * by + 1) }
    func right(_ bx: Int, _ by: Int) -> Cell { Cell(2 * bx + 2, 2 * by + 1) }
    func idx(_ c: Cell) -> Int { c.row * 11 + c.col }

    var g = DotsAndBoxes()
    check(g.legalMoves().count == 60 && g.current == 0, "dab: 60 edges, seat 0 first")
    check(g.cellStyle(Cell(0, 0)) == .point && g.cellStyle(Cell(1, 0)) == .slot(horizontal: true)
          && g.cellStyle(Cell(0, 1)) == .slot(horizontal: false) && g.cellStyle(Cell(1, 1)) == .box, "dab: dot / slots / box styles")
    check(g.shape(of: i(1, 0)).text == "a6-b6" && g.shape(of: i(0, 1)).text == "a5-a6", "dab: notation")
    check(!g.legalMoves().contains(i(0, 0)) && !g.legalMoves().contains(i(1, 1)), "dab: dots and boxes aren't moves")

    // box (0,0): three sides by alternating players, the fourth claims it and keeps the turn
    g.apply(idx(top(0, 0))); g.apply(idx(left(0, 0))); g.apply(idx(bottom(0, 0)))
    check(g.current == 1 && g.occupant(top(0, 0)) == 0 && g.occupant(left(0, 0)) == 1, "dab: turns alternate, edge occupant = drawer")
    check(g.shape(of: idx(right(0, 0))).isCapture, "dab: the closing edge is marked as a capture")
    g.apply(idx(right(0, 0)))
    check(g.occupant(Cell(1, 1)) == 1 && g.score(of: 1) == 1 && g.current == 1 && g.statusNote != nil, "dab: completing a box claims it and moves again")
    g.apply(idx(top(3, 3)))
    check(g.current == 0 && g.statusNote == nil, "dab: no box, turn passes")

    // one edge completing two boxes
    let two = DotsAndBoxes(drawn: [top(1, 2), bottom(1, 2), left(1, 2), top(2, 2), bottom(2, 2), right(2, 2)], current: 1)
    var t = two
    t.apply(idx(right(1, 2)))
    check(t.score(of: 1) == 2 && t.current == 1, "dab: one edge closes two boxes, same player again")

    // full random games: 25 boxes shared, winner has more
    for seed in 1...6 {
        _rng = UInt64(seed) &* 2_654_435_761
        let end = randomPlayout(DotsAndBoxes())
        check(end.score(of: 0) + end.score(of: 1) == 25 && end.winner == (end.score(of: 0) > end.score(of: 1) ? 0 : 1), "dab: game \(seed) scores add to 25, most boxes wins")
    }

    // AI takes a free box
    let free = DotsAndBoxes(drawn: [top(2, 2), left(2, 2), bottom(2, 2), top(0, 4)], current: 1)
    for level in 1...3 { check(free.legalMoves()[free.customAI(level: level)!] == idx(right(2, 2)), "dab AI L\(level) takes the free box") }
    // AI doesn't give a box away while safe edges exist
    let early = DotsAndBoxes(drawn: [top(2, 2), left(2, 2)], current: 1)
    for level in 1...3 {
        for _ in 0..<10 {
            let m = early.legalMoves()[early.customAI(level: level)!]
            check(m != idx(bottom(2, 2)) && m != idx(right(2, 2)), "dab AI L\(level) plays safe")
        }
    }

    // Loony endgame: every box has 2 open sides. Chains: A = (0,0) alone, B = (1,0)-(2,0), C = 7 boxes, three rows of 5.
    var open: Set<Cell> = [top(0, 0), left(0, 0), top(1, 0), right(1, 0), top(2, 0),
                           top(3, 0), right(3, 0), bottom(4, 0), left(4, 1), left(3, 1), left(2, 1), left(1, 1), left(0, 1)]
    for by in 2...4 { for bx in 0...5 { open.insert(Cell(2 * bx, 2 * by + 1)) } }
    func position(_ open: Set<Cell>, extra: [Cell] = []) -> DotsAndBoxes {
        let all = DotsAndBoxes().legalMoves().map { Cell($0 % 11, $0 / 11) }
        return DotsAndBoxes(drawn: all.filter { !open.contains($0) } + extra, current: 1)
    }
    let loony = position(open)
    check(loony.score(of: 0) == 0 && loony.legalMoves().count == open.count, "dab: loony setup has no claimed boxes")
    for level in 1...3 {
        let m = loony.legalMoves()[loony.customAI(level: level)!]
        check(m == idx(top(0, 0)) || m == idx(left(0, 0)), "dab AI L\(level) sacrifices the single box first")
    }
    // Merge A into C (C = 8 boxes): the cheapest sacrifice is the 2-chain, opened in the middle (hard-hearted)
    var merged = open
    merged.remove(left(0, 0)); merged.remove(left(0, 1)); merged.insert(bottom(0, 0))
    let m2 = position(merged)
    for level in 2...3 { check(m2.legalMoves()[m2.customAI(level: level)!] == idx(right(1, 0)), "dab AI L\(level) opens the 2-chain in the middle") }
    // Opponent opened the 2-chain at its end: Nova double-deals (declines both, keeps control), Medium grabs.
    let dd = position(merged, extra: [top(1, 0)])
    check(dd.legalMoves()[dd.customAI(level: 3)!] == idx(top(2, 0)), "dab AI Nova double-deals to keep control")
    check(dd.legalMoves()[dd.customAI(level: 1)!] == idx(right(1, 0)), "dab AI Medium takes the free box")
    // ...but with nothing long left it just takes everything
    let tail = position([top(1, 0), right(1, 0), top(2, 0)], extra: [top(1, 0)])
    check(tail.legalMoves()[tail.customAI(level: 3)!] == idx(right(1, 0)), "dab AI Nova takes the last boxes")

    // Matches: Nova vs Medium and Medium vs Easy; timing
    func match(_ a: Int, _ b: Int, _ games: Int) -> (Int, Double) {
        var wins = 0, worst = 0.0
        for game in 0..<games {
            var m = DotsAndBoxes(); let seatA = game % 2
            while !m.isOver {
                let lv = m.current == seatA ? a : b
                let t0 = Date()
                let k = m.customAI(level: lv)!
                if lv == 3 { worst = max(worst, Date().timeIntervalSince(t0)) }
                m.apply(m.legalMoves()[k])
            }
            if m.winner == seatA { wins += 1 }
        }
        return (wins, worst)
    }
    let (novaWins, worst) = match(3, 1, 30)
    let (medWins, _) = match(1, 0, 10)
    print("  Nova beat Medium \(novaWins)/30, Medium beat Easy \(medWins)/10, slowest Nova move \(String(format: "%.4f", worst)) s")
    check(novaWins >= 16, "dab: Nova beats Medium most of the time")
    check(medWins >= 8, "dab: Medium beats Easy")
    check(worst < 1.0, "dab: Nova answers in < 1 s")
    check(free.evaluate(for: 1) == -free.evaluate(for: 0) && free.evaluate(for: 1) > 0, "dab: evaluate is zero-sum, credits the free box to the mover")
}
