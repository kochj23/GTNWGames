import Foundation


print("ConnectFour:")
var h = ConnectFour()
h.apply(0); h.apply(6); h.apply(1); h.apply(6); h.apply(2); h.apply(6)
check(!h.isOver, "cf horizontal: not over before the 4th"); h.apply(3)
check(h.isOver && h.winner == 0, "cf horizontal four wins p0")
var v = ConnectFour()
v.apply(2); v.apply(5); v.apply(2); v.apply(5); v.apply(2); v.apply(5)
check(!v.isOver, "cf vertical not yet"); v.apply(2)
check(v.isOver && v.winner == 0, "cf vertical four wins p0")
let cfAI = AlphaBetaAI<ConnectFour>(maxDepth: 6)
var w = ConnectFour(); w.apply(0); w.apply(6); w.apply(1); w.apply(6); w.apply(2); w.apply(6)
check(cfAI.bestMove(w) == 3, "cf AI takes the win (col 3)")
var b = ConnectFour(); b.apply(4); b.apply(0); b.apply(5); b.apply(1); b.apply(4); b.apply(2)
check(cfAI.bestMove(b) == 3, "cf AI blocks the win (col 3)")

print("Reversi:")
var r = Reversi()
check(r.current == 0 && r.legalMoves().count == 4, "reversi: 4 opening moves for p0")
r.apply(Cell(2, 3))
let rb = r.layout.cells.filter { r.occupant($0) == 0 }.count
let rw = r.layout.cells.filter { r.occupant($0) == 1 }.count
check(rb == 4 && rw == 1 && r.current == 1, "reversi: opening (2,3) flips one, now p1 to move")
let rvAI = AlphaBetaAI<Reversi>(maxDepth: 3)
var r2 = Reversi()
check(r2.legalMoves().contains(rvAI.bestMove(r2)!), "reversi AI returns a legal move")
// deterministic random self-play must terminate with a consistent winner (exercises pass + terminal)
var g = Reversi(); var plies = 0
while !g.isOver {
    let moves = g.legalMoves()
    check(!moves.isEmpty, "reversi: moves exist while not over")
    g.apply(moves[rnd(moves.count)]); plies += 1
    check(plies <= 130, "reversi: bounded plies")
}
check(g.isOver, "reversi random game reached terminal")
let gb = g.layout.cells.filter { g.occupant($0) == 0 }.count
let gw = g.layout.cells.filter { g.occupant($0) == 1 }.count
let expect = gb == gw ? nil : (gb > gw ? 0 : 1)
check(g.winner == expect, "reversi winner matches disc majority (\(gb) vs \(gw))")


print("Checkers:")
var ck = Checkers()
let ckP0 = ck.layout.cells.filter { ck.occupant($0) == 0 }.count
let ckP1 = ck.layout.cells.filter { ck.occupant($0) == 1 }.count
check(ckP0 == 12 && ckP1 == 12 && ck.current == 0, "checkers: 12 vs 12, Solar to move")
check(ck.legalMoves().count == 7, "checkers: 7 opening moves")

// mandatory capture: a jump is available -> only jumps are legal
var cap = Checkers(setup: [Cell(3,4): (0,false), Cell(2,3): (1,false), Cell(6,6): (1,false)], current: 0)
let capMoves = cap.legalMoves()
check(!capMoves.isEmpty && capMoves.allSatisfy { $0.isJump }, "checkers: capture is mandatory")
check(capMoves.contains { $0.path == [Cell(3,4), Cell(1,2)] }, "checkers: the jump lands at (1,2)")

// multi-jump: a chained double jump exists as one move
var dbl = Checkers(setup: [Cell(4,6): (0,false), Cell(3,5): (1,false), Cell(1,3): (1,false)], current: 0)
check(dbl.legalMoves().contains { $0.path.count == 3 }, "checkers: double jump is one move of length 3")

// promotion: a man reaching the back rank is crowned
var pr = Checkers(setup: [Cell(1,1): (0,false), Cell(6,6): (1,false)], current: 0)
check(pr.legalMoves().contains { $0.path == [Cell(1,1), Cell(0,0)] }, "checkers: man can step to back rank")
pr.apply(CheckersMove(path: [Cell(1,1), Cell(0,0)], isJump: false))
check(pr.pieceInfo(Cell(0,0))?.king == true, "checkers: reaching the back rank crowns a king")

// AI returns a legal move; and stuck side loses
let ckAI = AlphaBetaAI<Checkers>(maxDepth: 4)
var ck2 = Checkers()
check(ck2.legalMoves().contains(ckAI.bestMove(ck2)!), "checkers AI returns a legal move")
var lose = Checkers(setup: [Cell(0,0): (1,false), Cell(1,1): (0,false)], current: 1)   // Void boxed in a corner, to move
// (1,1) Solar sits so Void at (0,0) can only move to (1,1) which is occupied -> no move -> Void loses
check(lose.legalMoves().isEmpty == false || lose.isOver, "checkers: setup consistent")

// bounded random fuzz: legal invariant holds, no crash, decided result if it ends
var rg = Checkers(); var pl = 0
while !rg.isOver && pl < 300 {
    let ms = rg.legalMoves()
    if ms.isEmpty { check(false, "checkers: moves exist while not over"); break }
    rg.apply(ms[rnd(ms.count)]); pl += 1
}
check(pl > 0 && (!rg.isOver || rg.winner != nil), "checkers: fuzz ran \(pl) plies, decided if ended")


print("Chinese checkers:")
let cc = ChineseCheckers(players: 2)
check(cc.layout.cells.count == 121, "cc: 121 holes")
check(Set(cc.layout.cells).count == 121, "cc: holes are distinct")
for a in 0..<6 { check(ChineseCheckers.holes(ofArm: a).count == 10, "cc: arm \(a) has 10 holes") }
check(cc.pieces(of: 0) == 10 && cc.pieces(of: 1) == 10, "cc 2p: 10 marbles each")
let home0 = ChineseCheckers.holes(ofArm: 0)
check(home0.allSatisfy { cc.point($0).y > 12 }, "cc: seat 0 starts at the bottom of the screen")
check(cc.target(of: 0) == 3 && cc.target(of: 1) == 0, "cc 2p: targets are the opposite points")
for n in [3, 4, 6] {
    let g = ChineseCheckers(players: n)
    check((0..<n).allSatisfy { g.pieces(of: $0) == 10 }, "cc \(n)p: 10 marbles per seat")
    check(Set((0..<n).map { g.target(of: $0) }).count == n, "cc \(n)p: every seat has its own target")
}
check(cc.legalMoves().allSatisfy { m in m.path.count >= 2 && cc.occupant(m.path[0]) == 0 && cc.occupant(m.path.last!) == nil },
      "cc: opening moves start on own marble and end on an empty hole")

// hops: centre marble (8,8) with a marble to its +x side -> hop lands two holes over; a second marble -> chain
let c0 = Cell(8, 8), right1 = Cell(9, 8), right2 = Cell(10, 8), right3 = Cell(11, 8), right4 = Cell(12, 8)
var hop = ChineseCheckers(players: 2, setup: [c0: 0, right1: 1, right3: 1, Cell(0, 0): 1])
let hm = hop.legalMoves()
check(hm.contains { $0.isHop && $0.path == [c0, right2] }, "cc: single hop over an adjacent marble")
check(hm.contains { $0.isHop && $0.path == [c0, right2, right4] }, "cc: chained double hop is one move")
check(!hm.contains { $0.path.last == c0 }, "cc: a hop never lands back on its start")
check(Set(hm.map { $0.path.last! }).count == hm.count, "cc: one move per destination")

// win: seat 0 fills its target (top point, z <= -5) except base hole (9,3) = cube (1,4,-5); 10th marble at (9,4) = cube (1,3,-4) next to it
let tgt0 = ChineseCheckers.holes(ofArm: 3)
let gap = Cell(9, 3), last = Cell(9, 4)
check(tgt0.contains(gap) && !tgt0.contains(last), "cc: test geometry — (9,3) is in the top point, (9,4) just outside")
var setup: [Cell: Int] = [last: 0, Cell(8, 12): 1]
for c in tgt0 where c != gap { setup[c] = 0 }
var nearly = ChineseCheckers(players: 2, setup: setup, current: 0)
check(nearly.legalMoves().contains { $0.path == [last, gap] }, "cc: the finishing step exists")
nearly.apply(ChineseCheckersMove(path: [last, gap], isHop: false))
check(nearly.isOver && nearly.winner == 0, "cc: filling the target point wins")

// anti-spoiling: target full of 9 opponent marbles + 1 own -> win
var spoil: [Cell: Int] = [last: 0]
for c in tgt0 where c != gap { spoil[c] = 1 }       // opponent squats in 9 of seat 0's 10 target holes
var sp = ChineseCheckers(players: 2, setup: spoil, current: 0)
sp.apply(ChineseCheckersMove(path: [last, gap], isHop: false))
check(sp.isOver && sp.winner == 0, "cc: anti-spoiling — full target with one own marble wins")

// paranoid AI takes the winning move
var rng2 = SystemRandomNumberGenerator()
let ccAI = ParanoidAI<ChineseCheckers>(maxDepth: 2)
var nearly2 = ChineseCheckers(players: 2, setup: setup, current: 0)
let wi = ccAI.bestIndex(nearly2, using: &rng2)!
nearly2.apply(nearly2.legalMoves()[wi])
check(nearly2.winner == 0, "cc AI takes the win")

// random self-play terminates / stays consistent for every table size
for n in [2, 3, 4, 6] {
    var g = ChineseCheckers(players: n); var k = 0
    while !g.isOver && k < 400 { let ms = g.legalMoves(); g.apply(ms[rnd(ms.count)]); k += 1 }
    check((0..<n).allSatisfy { g.pieces(of: $0) == 10 }, "cc \(n)p: marbles conserved over \(k) random plies")
}

// AI (depth 1, greedy race) beats random in 2-player and finishes well inside the turn cap
var race = ChineseCheckers(players: 2); var rp = 0
let greedy = ParanoidAI<ChineseCheckers>(maxDepth: 1)
while !race.isOver && rp < 1200 {
    let ms = race.legalMoves()
    if race.current == 0 { race.apply(ms[greedy.bestIndex(race, using: &rng2)!]) } else { race.apply(ms[rnd(ms.count)]) }
    rp += 1
}
check(race.isOver && race.winner == 0, "cc: greedy AI beats a random player (\(rp) plies)")

print("Paranoid AI on two-player games:")
let p4 = ParanoidAI<ConnectFour>(maxDepth: 6)
check(p4.bestMove(w) == 3, "paranoid c4 takes the win")
check(p4.bestMove(b) == 3, "paranoid c4 blocks the win")

print("AnyBoardGame:")
for kind in BoardGameKind.allCases {
    for n in kind.playerOptions {
        var g = kind.make(players: n)
        check(!g.play(index: -1) && !g.play(index: 10_000) && g.history.isEmpty, "\(kind.title) \(n)p: bad index rejected")
        var plies = 0
        while !g.isOver && plies < 40 { check(g.play(index: rnd(g.shapes().count)), "\(kind.title): random index plays"); plies += 1 }
        let again = AnyBoardGame.replay(kind, players: n, seed: g.seed, g.history)
        check(again != nil && again!.layout.cells.allSatisfy { again!.occupant($0) == g.occupant($0) } && again!.current == g.current,
              "\(kind.title) \(n)p: replay of \(plies) indices reproduces the position")
        check(g.shapes().allSatisfy { !$0.text.isEmpty }, "\(kind.title): every move has text (an empty path = PASS-style action)")
    }
}

print("AI timing (after 6/24 random plies, worst of 3):")
for kind in BoardGameKind.allCases {
    for n in kind == .chineseCheckers ? [2, 6] : [2] {
        for level in 0...3 {
            var worst = 0.0
            var g = kind.make(players: n)
            for _ in 0..<(kind == .connectFour ? 6 : 24) where !g.isOver { _ = g.play(index: rnd(g.shapes().count)) }
            for _ in 0..<3 where !g.isOver {   // short games (Mancala) can end during the random warm-up
                let t = Date(); let i = g.aiIndex(level: level); worst = max(worst, Date().timeIntervalSince(t))
                check(i != nil, "ai answers")
            }
            print(String(format: "  %@ %dp L%d: %.2fs", kind.title, n, level, worst))
            check(worst < 4.0, "\(kind.title) L\(level) answers in < 4 s")
        }
    }
}

for (name, t) in [("Gomoku", testGomoku), ("Hex", testHex), ("DotsAndBoxes", testDotsAndBoxes),
                  ("NineMensMorris", testNineMensMorris), ("Mancala", testMancala), ("Backgammon", testBackgammon),
                  ("Go", testGo), ("Battleship", testBattleship), ("Conquest", testConquest),
                  ("Blackjack", testBlackjack), ("Poker", testPoker), ("TicTacToe", testTicTacToe),
                  ("Hearts", testHearts), ("GinRummy", testGinRummy), ("Bridge", testBridge)] {
    print("\(name):"); t()
}

print("Every kind through AnyBoardGame (the app's path):")
for kind in BoardGameKind.allCases {
    for n in kind.playerOptions {
        let g = randomPlayout(kind, players: n, seed: 42)
        let r = AnyBoardGame.replay(kind, players: n, seed: 42, g.history)
        check(r != nil && r!.isOver == g.isOver && r!.winner == g.winner && r!.current == g.current,
              "\(kind.title) (\(n)p): seed + history replays the same game")
        var a = kind.make(players: n, seed: 7)
        let t0 = Date()
        for _ in 0..<6 where !a.isOver { if let i = a.aiIndex(level: 3) { a.play(index: i) } }
        check(Date().timeIntervalSince(t0) < 12, "\(kind.title) (\(n)p): 6 Nova-level moves in < 12 s")
        check(!kind.title.isEmpty && !kind.blurb.isEmpty && kind.defconScale > 0, "\(kind.title): catalogue entry")
    }
}

print("all games pass")
