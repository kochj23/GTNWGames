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
    if moves.isEmpty { check(false, "reversi: moves exist while not over"); break }
    g.apply(moves[rnd(moves.count)]); plies += 1
    if plies > 130 { check(false, "reversi: bounded plies"); break }
}
check(g.isOver && plies > 0 && plies <= 130, "reversi random game terminated in \(plies) bounded plies")
let gb = g.layout.cells.filter { g.occupant($0) == 0 }.count
let gw = g.layout.cells.filter { g.occupant($0) == 1 }.count
let expect = gb == gw ? nil : (gb > gw ? 0 : 1)
check(g.winner == expect, "reversi winner matches disc majority (\(gb) vs \(gw))")

print("all BoardGame + ConnectFour + Reversi assertions passed")
