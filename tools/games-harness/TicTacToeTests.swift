// Tic-Tac-Toe engine checks. Called from main.swift as testTicTacToe().
import Foundation

func testTicTacToe() {
    print("TicTacToe:")
    var g = TicTacToe()
    check(g.legalMoves().count == 9 && g.current == 0 && !g.isOver, "ttt: 9 opening moves, X first")
    check(g.shape(of: 0).text == "a3" && g.shape(of: 8).text == "c1" && g.shape(of: 4).path == [Cell(1, 1)], "ttt: notation a3..c1")
    g.apply(4)
    check(g.occupant(Cell(1, 1)) == 0 && g.marker(Cell(1, 1)) == "X" && g.current == 1 && g.legalMoves().count == 8, "ttt: placing passes the turn")
    // rows, columns, diagonals
    for line in [[0, 1, 2], [0, 3, 6], [0, 4, 8], [2, 4, 6]] {
        var w = TicTacToe()
        let other = (0..<9).filter { !line.contains($0) }
        w.apply(line[0]); w.apply(other[0]); w.apply(line[1]); w.apply(other[2])
        check(!w.isOver, "ttt: not over before the third (\(line))")
        w.apply(line[2])
        check(w.isOver && w.winner == 0 && w.legalMoves().isEmpty, "ttt: three in a row wins (\(line))")
        check(w.evaluate(for: 0) == 10 && w.evaluate(for: 1) == -10, "ttt: evaluate ±10 on a win")
    }
    // draw: X O X / X O O / O X X
    var d = TicTacToe()
    for m in [0, 1, 2, 4, 3, 5, 7, 6, 8] { d.apply(m) }
    check(d.isOver && d.winner == nil, "ttt: full board without a line is a draw")
    check(TicTacToe().evaluate(for: 0) == 0, "ttt: empty board evaluates 0")
    var e = TicTacToe(); e.apply(4)
    check(e.evaluate(for: 0) > 0 && e.evaluate(for: 0) == -e.evaluate(for: 1), "ttt: centre is good for X, zero-sum")

    // AI: take the win / block the loss. X: a3 b3 _, O: a2 b2 _ ; X to move wins at c3 (2), O would win at c2 (5).
    let win = TicTacToe(board: [0, 0, -1, 1, 1, -1, -1, -1, -1], current: 0)
    for lv in 1...3 {
        var sys = SystemRandomNumberGenerator()
        for _ in 0..<5 { check(win.legalMoves()[win.decide(level: lv, using: &sys)!] == 2, "ttt: level \(lv) takes the win") }
    }
    let block = TicTacToe(board: [0, 0, -1, -1, 1, -1, -1, -1, -1], current: 1)   // X a3 b3, O b2: O must block c3
    for lv in 1...3 {
        var sys = SystemRandomNumberGenerator()
        for _ in 0..<5 { check(block.legalMoves()[block.decide(level: lv, using: &sys)!] == 2, "ttt: level \(lv) blocks the loss") }
    }
    for lv in 0...3 { let i = TicTacToe().customAI(level: lv)!; check((0..<9).contains(i), "ttt: level \(lv) returns a legal index") }

    // Nova vs Nova always draws; Nova never loses to random
    for _ in 0..<20 {
        var n = TicTacToe()
        while !n.isOver { n.apply(n.legalMoves()[n.customAI(level: 3)!]) }
        check(n.winner == nil, "ttt: Nova vs Nova draws")
    }
    var losses = 0, wins = 0
    for k in 0..<100 {
        var n = TicTacToe(); let nova = k % 2
        while !n.isOver { n.apply(n.legalMoves()[n.current == nova ? n.customAI(level: 2)! : rnd(n.legalMoves().count)]) }
        if n.winner == 1 - nova { losses += 1 }; if n.winner == nova { wins += 1 }
    }
    check(losses == 0 && wins > 50, "ttt: perfect AI never loses to random (won \(wins)/100)")
    check(TicTacToe.allDraws(), "ttt: allDraws() — every opening draws under perfect play")

    for s in 0..<5 { _ = s; randomPlayout(TicTacToe()) }

    var worst = 0.0
    var t = TicTacToe()
    while !t.isOver {
        let s = Date(); let i = t.customAI(level: 3)!; worst = max(worst, Date().timeIntervalSince(s)); t.apply(t.legalMoves()[i])
    }
    let s0 = Date(); _ = TicTacToe.allDraws(); let ad = Date().timeIntervalSince(s0)
    print("    Nova move: worst \(String(format: "%.4f", worst)) s, allDraws \(String(format: "%.4f", ad)) s")
    check(worst < 1.0 && ad < 2.0, "ttt: Nova < 1 s, allDraws < 2 s")
}
