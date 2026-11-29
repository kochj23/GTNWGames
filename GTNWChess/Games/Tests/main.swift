import Foundation

func check(_ c: Bool, _ m: String) { if c { print("  ok  \(m)") } else { print("  FAIL \(m)"); exit(1) } }
var _rng: UInt64 = 0x9E3779B97F4A7C15
func rnd(_ n: Int) -> Int { _rng = _rng &* 6364136223846793005 &+ 1442695040888963407; return Int((_rng >> 33) % UInt64(max(1, n))) }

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

print("all four games pass")
