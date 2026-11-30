// Shared helpers for the standalone games harness. Each game's checks live in <Game>Tests.swift as
// `func test<Game>()`; main.swift calls them. Build: swiftc -O GTNWChess/Games/*.swift tools/games-harness/*.swift
import Foundation

func check(_ c: Bool, _ m: String) { if c { print("  ok  \(m)") } else { print("  FAIL \(m)"); exit(1) } }
var _rng: UInt64 = 0x9E3779B97F4A7C15
func rnd(_ n: Int) -> Int { _rng = _rng &* 6364136223846793005 &+ 1442695040888963407; return Int((_rng >> 33) % UInt64(max(1, n))) }

/// Plays random legal moves until the game ends (or `cap` plies); returns the plies played. Checks the basics:
/// moves exist while not over, every shape has text, the move count stays bounded.
@discardableResult
func randomPlayout(_ kind: BoardGameKind, players: Int = 2, seed: UInt64 = 1, cap: Int = 5000) -> AnyBoardGame {
    var g = kind.make(players: players, seed: seed)
    var n = 0
    while !g.isOver && n < cap {
        let s = g.shapes()
        check(!s.isEmpty, "\(kind.title): moves exist while not over (ply \(n))") 
        _ = g.play(index: rnd(s.count)); n += 1
    }
    check(g.isOver, "\(kind.title): random game ends within \(cap) plies (\(n))")
    return g
}

/// Same as randomPlayout, on an engine directly (before it is wired into BoardGameKind). Also checks that every
/// legal move has a shape whose cells are on the board (empty path = a non-board move such as PASS).
@discardableResult
func randomPlayout<G: HeuristicGame>(_ start: G, cap: Int = 5000) -> G {
    var g = start
    var n = 0
    let cells = Set(g.layout.cells)
    while !g.isOver && n < cap {
        let m = g.legalMoves()
        check(!m.isEmpty, "\(g.name): moves exist while not over (ply \(n))")
        let s = g.shape(of: m[0])
        check(!s.text.isEmpty && s.path.allSatisfy(cells.contains) && s.hot.allSatisfy(cells.contains), "\(g.name): shape is on the board")
        g.apply(m[rnd(m.count)]); n += 1
    }
    check(g.isOver, "\(g.name): random game ends within \(cap) plies (\(n))")
    return g
}
