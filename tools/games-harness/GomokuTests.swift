// Gomoku checks: win/draw detection, overlines, notation, random playouts, AI takes/blocks fives, Nova timing.
import Foundation

func testGomoku() {
    print("Gomoku:")
    func c(_ col: Int, _ row: Int) -> Int { row * 15 + col }

    var g = Gomoku()
    check(g.legalMoves().count == 225 && g.current == 0, "gomoku: 225 opening moves, seat 0 first")
    check(g.shape(of: c(7, 7)).text == "h8" && g.shape(of: c(0, 14)).text == "a1", "gomoku: notation h8 / a1")
    check(g.cellStyle(Cell(3, 3)) == .point && g.pieceStyle == .stone && g.lines.count == 30, "gomoku: point grid, stones, 30 lines")
    // horizontal five for seat 0 (seat 1 plays elsewhere)
    for k in 0..<4 { g.apply(c(3 + k, 7)); g.apply(c(3 + k, 9)) }
    check(!g.isOver, "gomoku: four is not a win")
    let before = g.legalMoves().count
    g.apply(c(7, 7))
    check(g.isOver && g.winner == 0 && g.legalMoves().isEmpty && before == 225 - 8, "gomoku: horizontal five wins")

    // diagonal five for seat 1
    var d = Gomoku()
    d.apply(c(0, 0))
    for k in 0..<5 { d.apply(c(5 + k, 5 + k)); if k < 4 { d.apply(c(0, 2 + k * 2)) } }
    check(d.isOver && d.winner == 1, "gomoku: diagonal five wins for seat 1")

    // anti-diagonal
    var a = Gomoku()
    for k in 0..<5 { a.apply(c(10 - k, 2 + k)); if k < 4 { a.apply(c(0, 2 + k * 2)) } }
    check(a.isOver && a.winner == 0, "gomoku: anti-diagonal five wins")

    // overline (freestyle): XX_XXX filled in the gap makes six
    var o = Gomoku(stones: [Cell(2, 4): 0, Cell(3, 4): 0, Cell(5, 4): 0, Cell(6, 4): 0, Cell(7, 4): 0], current: 0)
    o.apply(c(4, 4))
    check(o.isOver && o.winner == 0, "gomoku: six in a row (overline) wins in freestyle")

    // full board without any five = draw. colour = ((col/2) + row) % 2 has runs of at most 2 in every direction.
    var stones: [Cell: PlayerIndex] = [:]
    for r in 0..<15 { for col in 0..<15 where !(r == 14 && col == 14) { stones[Cell(col, r)] = ((col / 2) + r) % 2 } }
    var full = Gomoku(stones: stones, current: ((14 / 2) + 14) % 2)
    check(full.legalMoves() == [c(14, 14)], "gomoku: one empty point left")
    full.apply(c(14, 14))
    check(full.isOver && full.winner == nil, "gomoku: full board without five is a draw")

    for seed in 1...5 { _rng = UInt64(seed) &* 7919; randomPlayout(Gomoku()) }

    // AI: open four on row 7 for seat 0 -> every level >= 1 completes five
    let winPos = Gomoku(stones: [Cell(4, 7): 0, Cell(5, 7): 0, Cell(6, 7): 0, Cell(7, 7): 0,
                                 Cell(4, 9): 1, Cell(5, 9): 1, Cell(6, 9): 1, Cell(9, 2): 1], current: 0)
    for level in 1...3 {
        let i = winPos.customAI(level: level)!
        var t = winPos; t.apply(t.legalMoves()[i])
        check(t.isOver && t.winner == 0, "gomoku AI L\(level) takes the five")
    }
    // AI: seat 0 has a closed four (blocked at (3,7)); seat 1 must block (8,7) even though it has an open three
    let blockPos = Gomoku(stones: [Cell(3, 7): 1, Cell(4, 7): 0, Cell(5, 7): 0, Cell(6, 7): 0, Cell(7, 7): 0,
                                   Cell(4, 10): 1, Cell(5, 10): 1, Cell(6, 10): 1, Cell(1, 1): 0], current: 1)
    for level in 1...3 {
        let i = blockPos.customAI(level: level)!
        check(blockPos.legalMoves()[i] == c(8, 7), "gomoku AI L\(level) blocks the four")
    }
    // AI: seat 0 has an open three; seat 1 (no threats) blocks an end
    let threePos = Gomoku(stones: [Cell(5, 7): 0, Cell(6, 7): 0, Cell(7, 7): 0, Cell(6, 8): 1, Cell(7, 8): 1], current: 1)
    for level in 2...3 {
        let m = threePos.legalMoves()[threePos.customAI(level: level)!]
        check([c(4, 7), c(8, 7), c(3, 7), c(9, 7)].contains(m), "gomoku AI L\(level) blocks the open three")
    }
    let l0 = Gomoku().customAI(level: 0)!
    check(Gomoku().legalMoves().indices.contains(l0), "gomoku AI L0 returns a legal index")

    // Nova vs Easy: Nova should win most games; and Nova must answer in < 1.5 s
    var novaWins = 0, worst = 0.0
    for game in 0..<4 {
        var m = Gomoku()
        let novaSeat = game % 2
        while !m.isOver {
            let lv = m.current == novaSeat ? 3 : 0
            let t0 = Date()
            let i = m.customAI(level: lv)!
            if lv == 3 { worst = max(worst, Date().timeIntervalSince(t0)) }
            m.apply(m.legalMoves()[i])
        }
        if m.winner == novaSeat { novaWins += 1 }
    }
    print("  Nova beat Easy \(novaWins)/4, slowest Nova move \(String(format: "%.3f", worst)) s")
    check(novaWins >= 3, "gomoku: Nova beats Easy")
    check(worst < 1.5, "gomoku: Nova answers in < 1.5 s")

    // Nova vs Hard
    var hardScore = 0.0
    for game in 0..<4 {
        var m = Gomoku()
        let novaSeat = game % 2
        while !m.isOver { m.apply(m.legalMoves()[m.customAI(level: m.current == novaSeat ? 3 : 2)!]) }
        hardScore += m.winner == novaSeat ? 1 : (m.winner == nil ? 0.5 : 0)
    }
    print("  Nova vs Hard: \(hardScore)/4")
    check(hardScore >= 2, "gomoku: Nova at least holds its own against Hard")

    let e = winPos.evaluate(for: 0)
    check(e > 50_000 && winPos.evaluate(for: 1) == -e, "gomoku: evaluate sees the four and is zero-sum")
}
