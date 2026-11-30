// Go (9x9) checks: rules (captures, suicide, ko, passes, area scoring, komi, ply cap), shapes, AI, timing.
import Foundation

private func gp(_ c: Int, _ r: Int) -> Int { r * 9 + c }

private func goApply(_ g: inout Go, _ moves: [Int]) {
    for m in moves {
        check(g.legalMoves().contains(m), "go: move \(m) is legal")
        g.apply(m)
    }
}

/// Black wall on column 4, White wall on column 5: Black 45 vs White 36 + 7.5 = 43.5 -> Black by 1.5.
private let goWalls = (0..<9).map { _ in "....XO..." }

func testGo() {
    print("Go:")
    // basics
    let g = Go()
    check(g.current == 0 && !g.isOver, "go: Black (seat 0) to move")
    check(g.legalMoves().count == 82 && g.legalMoves().last == Go.pass, "go: 81 points + pass, pass last")
    check(g.cellStyle(Cell(0, 0)) == .point && g.pieceStyle == .stone && g.lines.count == 18, "go: point cells, stones, 18 grid lines")
    check(g.shape(of: Go.pass).path.isEmpty && g.shape(of: Go.pass).text == "pass", "go: pass is a button")
    check(g.shape(of: gp(0, 0)).text == "A9" && g.shape(of: gp(8, 8)).text == "J1", "go: coordinates skip I, row 9 at top")

    // capture
    var c = Go(rows: [".........", ".........", ".........", "....X....", "...XO....", ".........", ".........", ".........", "........."])
    c.apply(gp(4, 8)); c.apply(gp(8, 0))          // filler: Black, White
    check(!c.shape(of: gp(4, 5)).isCapture, "go: not a capture yet (still 1 liberty after)")
    check(c.current == 0, "go: Black to move")
    goApply(&c, [gp(5, 4), gp(8, 1)])
    check(c.shape(of: gp(4, 5)).isCapture, "go: the last liberty is flagged isCapture")
    goApply(&c, [gp(4, 5)])
    check(c.occupant(Cell(4, 4)) == nil && c.prisoners[0] == 1, "go: surrounded stone is removed and counted")

    // suicide is illegal; a capturing 'suicide' is legal
    let s = Go(rows: [".O.......", "O........", ".........", ".........", ".........", ".........", ".........", ".........", "........."])
    check(!s.legalMoves().contains(gp(0, 0)), "go: suicide in the corner is illegal")
    let s2 = Go(rows: [".OX......", "OX.......", "X........", ".........", ".........", ".........", ".........", ".........", "........."])
    check(s2.legalMoves().contains(gp(0, 0)) && s2.shape(of: gp(0, 0)).isCapture, "go: filling own last liberty is legal when it captures")
    var s3 = s2; s3.apply(gp(0, 0))
    check(s3.occupant(Cell(1, 0)) == nil && s3.occupant(Cell(0, 1)) == nil && s3.occupant(Cell(0, 0)) == 0, "go: both white stones captured")

    // simple ko
    var k = Go(rows: [".........", ".........", ".........", "..XO.....", ".XO.O....", "..XO.....", ".........", ".........", "........."])
    goApply(&k, [gp(3, 4)])                                   // Black takes the ko
    check(k.occupant(Cell(2, 4)) == nil && k.ko == gp(2, 4), "go: single-stone capture sets the ko point")
    check(!k.legalMoves().contains(gp(2, 4)) && k.statusNote == "KO", "go: immediate recapture is illegal")
    goApply(&k, [gp(8, 8), gp(0, 8)])                         // ko threat + answer
    check(k.legalMoves().contains(gp(2, 4)), "go: recapture is legal after an exchange elsewhere")
    goApply(&k, [gp(2, 4)])
    check(k.occupant(Cell(3, 4)) == nil, "go: White retakes the ko")
    var kp = Go(rows: [".........", ".........", ".........", "..XO.....", ".XO.O....", "..XO.....", ".........", ".........", "........."])
    goApply(&kp, [gp(3, 4), Go.pass])
    check(kp.statusNote == "WHITE PASSED", "go: status note after White's pass")
    check(kp.ko == -1, "go: a pass lifts the ko")

    // passes end the game; komi decides an empty board
    var e = Go()
    e.apply(Go.pass)
    check(!e.isOver && e.statusNote == "BLACK PASSED", "go: one pass does not end the game")
    e.apply(Go.pass)
    check(e.isOver && e.winner == 1 && e.statusNote == "WHITE WINS BY 7.5", "go: two passes end it; komi wins an empty board for White")
    check(e.legalMoves().isEmpty, "go: no moves after the end")
    var e2 = Go(); goApply(&e2, [Go.pass, gp(4, 4), Go.pass])
    check(!e2.isOver, "go: passes must be consecutive")

    // area scoring
    var w = Go(rows: goWalls)
    check(w.score(of: 0) == 45 && w.score(of: 1) == 44, "go: area score 45 vs 36+7.5 (rounded 44)")
    check(w.evaluate(for: 0) == 1.5 && w.evaluate(for: 1) == -1.5, "go: evaluate is the area margin incl. komi")
    w.apply(Go.pass); w.apply(Go.pass)
    check(w.isOver && w.winner == 0 && w.statusNote == "BLACK WINS BY 1.5", "go: Black wins by 1.5 on area")
    var w2 = Go(rows: (0..<9).map { _ in "...XO...." })
    w2.apply(Go.pass); w2.apply(Go.pass)
    check(w2.winner == 1, "go: White wins with the bigger area")
    let open = Go(rows: [".........", ".........", ".........", ".........", "....X....", ".........", ".........", ".........", "........."])
    check(open.evaluate(for: 0) < 10, "go: a lone stone is not worth the whole board (\(open.evaluate(for: 0)))")

    // ply cap
    var cap = Go(); var plies = 0
    while !cap.isOver {
        let ms = cap.legalMoves()
        cap.apply(ms.count > 1 ? ms[rnd(ms.count - 1)] : ms[0]); plies += 1
    }
    check(cap.isOver && plies <= Go.plyCap && cap.winner != nil, "go: no-pass random game ends by the ply cap (\(plies))")

    // random playouts
    for _ in 0..<6 {
        let r = randomPlayout(Go())
        check(r.winner != nil, "go: random game has a winner (no draws)")
    }

    // AI
    let start = Go()
    let i0 = start.customAI(level: 0)
    check(i0 != nil && i0! < start.legalMoves().count - 1, "go: L0 opens with a placement")
    // White's two stones in atari: capturing at F8 also breaks White's wall (connecting there saves them)
    let atari = Go(rows: ["...XXO...", "..XOO....", "...XXO...", "....XO...", "....XO...", "....XO...", "....XO...", "....XO...", "....XO..."])
    var took = 0
    for _ in 0..<3 { if atari.legalMoves()[atari.customAI(level: 3)!] == gp(5, 1) { took += 1 } }
    check(took >= 2, "go: Nova captures the stones in atari (\(took)/3)")
    // centre: White's two stones in atari -> Black captures; Black's two stones in atari -> Black escapes
    let cw = Go(rows: [".........", ".........", ".........", ".........", "...XOX...", "...XOX...", "....X....", ".........", "........."])
    let cb = Go(rows: [".........", ".........", ".........", ".........", "...OXO...", "...OXO...", "....O....", ".........", "........."])
    var cap2 = 0, esc = 0
    for _ in 0..<3 {
        if cw.legalMoves()[cw.customAI(level: 3)!] == gp(4, 3) { cap2 += 1 }
        if cb.legalMoves()[cb.customAI(level: 3)!] == gp(4, 3) { esc += 1 }
    }
    check(cap2 >= 2, "go: Nova takes two stones in atari (\(cap2)/3)")
    check(esc >= 2, "go: Nova saves its own stones from atari (\(esc)/3)")

    // passing behaviour
    var wb = Go(rows: goWalls, toMove: 1); wb.apply(Go.pass)                 // White passed, Black ahead -> Black passes
    let wbi = wb.customAI(level: 3)!
    check(wb.legalMoves()[wbi] == Go.pass, "go: AI passes when ahead and the opponent passed")
    wb.apply(wb.legalMoves()[wbi])
    check(wb.isOver && wb.winner == 0, "go: ... which ends the game")
    let settled = Go(rows: goWalls)
    check(settled.legalMoves()[settled.customAI(level: 3)!] == Go.pass, "go: AI passes when settled and ahead")
    var behind = Go(rows: goWalls); behind.apply(Go.pass)         // White to move, behind by 1.5, Black passed
    for l in 0...3 {
        let bi = behind.customAI(level: l)!
        check(behind.legalMoves()[bi] != Go.pass, "go: L\(l) never passes while behind")
    }

    // timing
    var mid = Go()
    for _ in 0..<30 { let ms = mid.legalMoves(); mid.apply(ms[rnd(ms.count - 1)]) }
    for (label, pos) in [("opening", Go()), ("midgame", mid)] {
        for l in 0...3 {
            let t = Date(); let i = pos.customAI(level: l); let dt = Date().timeIntervalSince(t)
            check(i != nil && i! < pos.legalMoves().count, "go: L\(l) legal index")
            print(String(format: "  go %@ L%d: %.2fs", label, l, dt))
            if l == 3 { check(dt < 1.5, "go: Nova answers in < 1.5 s") }
        }
    }
    let t = Date()
    let st = Go.search(board: Array(repeating: 0, count: 81), ko: -1, toMove: 0, passes: 0, maxSims: 20000, seconds: 10)
    let sims = st.reduce(0) { $0 + Int($1.n) }
    print(String(format: "  go playouts/s from the empty board: %.0f", Double(sims) / Date().timeIntervalSince(t)))

    // strength: L1 beats L0 with either colour
    for strong in [0, 1] {
        var m = Go()
        while !m.isOver { m.apply(m.legalMoves()[m.customAI(level: m.current == strong ? 1 : 0)!]) }
        check(m.winner == strong, "go: L1 beats L0 as \(strong == 0 ? "Black" : "White") (\(m.statusNote ?? ""), \(m.ply) plies)")
    }
}
