// Hex checks: adjacency, edge-to-edge wins for both seats, no draws, AI takes/blocks a winning cell, Nova timing.
import Foundation

func testHex() {
    print("Hex:")
    func c(_ col: Int, _ row: Int) -> Int { row * 11 + col }

    let g = Hex()
    check(g.legalMoves().count == 121 && g.current == 0 && !g.isOver, "hex: 121 opening moves, seat 0 first")
    check(Hex.neighbours[c(0, 0)].count == 2 && Hex.neighbours[c(10, 0)].count == 3 && Hex.neighbours[c(5, 5)].count == 6,
          "hex: corner/edge/inner neighbour counts")
    check(Hex.neighbours[c(5, 5)].contains(c(6, 4)) && Hex.neighbours[c(5, 5)].contains(c(4, 6)) && !Hex.neighbours[c(5, 5)].contains(c(6, 6)),
          "hex: (c+1,r-1) and (c-1,r+1) touch, (c+1,r+1) doesn't")
    let p0 = g.point(Cell(0, 0)), p1 = g.point(Cell(0, 1)), p2 = g.point(Cell(1, 0))
    check(abs(hypot(p1.x - p0.x, p1.y - p0.y) - 1) < 0.01 && abs(hypot(p2.x - p0.x, p2.y - p0.y) - 1) < 0.01, "hex: neighbours sit 1 unit apart")
    check(g.shape(of: c(0, 0)).text == "a1" && g.shape(of: c(10, 10)).text == "k11", "hex: notation a1 / k11")
    check(g.cellStyle(Cell(1, 1)) == .hex, "hex: hex cells")
    check(Hex.distance(Array(repeating: 0, count: 121), 0) == 11, "hex: empty-board distance is 11")

    // Seat 0: straight column top -> bottom (seat 1 plays harmless cells)
    var v = Hex()
    for r in 0..<10 { v.apply(c(3, r)); v.apply(c(9, r)) }
    check(!v.isOver && v.evaluate(for: 0) > 30, "hex: one short is not a win but is clearly winning")
    v.apply(c(3, 10))
    check(v.isOver && v.winner == 0 && v.legalMoves().isEmpty, "hex: seat 0 wins top-to-bottom")

    // Seat 1: zig-zag left -> right using the (c+1, r-1) adjacency
    var z = Hex()
    for k in 0..<11 { z.apply(k < 10 ? c(0, k) : c(1, 0)); z.apply(c(k, 10 - k)) }   // seat 1: each step (c+1, r-1)
    check(z.isOver && z.winner == 1, "hex: seat 1 wins left-to-right along the long diagonal")

    // The (c+1, r+1) diagonal is NOT connected
    var stones: [Cell: PlayerIndex] = [:]
    for k in 0..<11 { stones[Cell(k, k)] = 0 }
    check(!Hex(stones: stones, current: 1).isOver, "hex: the short diagonal does not connect")

    // No draws: random games always have a winner
    for seed in 1...6 {
        _rng = UInt64(seed) &* 104729
        let end = randomPlayout(Hex())
        check(end.winner != nil, "hex: random game \(seed) has a winner")
    }

    // AI takes the win: seat 0 column 5 rows 0..9
    var s: [Cell: PlayerIndex] = [:]
    for r in 0..<10 { s[Cell(5, r)] = 0; s[Cell(1, r)] = 1 }
    let winPos = Hex(stones: s, current: 0)
    for level in 1...3 {
        var t = winPos; t.apply(t.legalMoves()[t.customAI(level: level)!])
        check(t.isOver && t.winner == 0, "hex AI L\(level) takes the winning cell")
    }
    // AI blocks: seat 1 to move, seat 0 needs only (5,10) because (4,10) is seat 1's
    var bl = s; bl[Cell(4, 10)] = 1
    let blockPos = Hex(stones: bl, current: 1)
    for level in 1...3 {
        check(blockPos.legalMoves()[blockPos.customAI(level: level)!] == c(5, 10), "hex AI L\(level) blocks the winning cell")
    }
    check(Hex().legalMoves().indices.contains(Hex().customAI(level: 0)!), "hex AI L0 returns a legal index")

    // Nova vs Easy (both seats), timing
    var novaWins = 0, worst = 0.0
    for game in 0..<2 {
        var m = Hex()
        let nova = game % 2
        while !m.isOver {
            let lv = m.current == nova ? 3 : 0
            let t0 = Date()
            let i = m.customAI(level: lv)!
            if lv == 3 { worst = max(worst, Date().timeIntervalSince(t0)) }
            m.apply(m.legalMoves()[i])
        }
        if m.winner == nova { novaWins += 1 }
    }
    print("  Nova beat Easy \(novaWins)/2, slowest Nova move \(String(format: "%.3f", worst)) s")
    check(novaWins == 2, "hex: Nova beats Easy")
    check(worst < 1.5, "hex: Nova answers in < 1.5 s")
    // Medium vs Easy
    var medWins = 0
    for game in 0..<2 {
        var m = Hex(); let med = game % 2
        while !m.isOver { m.apply(m.legalMoves()[m.customAI(level: m.current == med ? 1 : 0)!]) }
        if m.winner == med { medWins += 1 }
    }
    check(medWins == 2, "hex: Medium beats Easy")
    let e = Hex().evaluate(for: 0)
    check(e == -Hex().evaluate(for: 1), "hex: evaluate is zero-sum")
}
