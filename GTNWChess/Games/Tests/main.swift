//  GTNWChess/Games/Tests/main.swift — standalone self-test for the BoardGame core.
//  Run: swiftc GTNWChess/Games/*.swift GTNWChess/Games/Tests/main.swift -o /tmp/gt && /tmp/gt
//  (XCTest wiring into the GTNWChessTests target comes with UI integration.)

import Foundation

func check(_ c: Bool, _ m: String) { if c { print("  ok  \(m)") } else { print("  FAIL \(m)"); exit(1) } }

// horizontal: p0 fills cols 0,1,2,3 on the bottom while p1 wastes col 6
var h = ConnectFour()
h.apply(0); h.apply(6); h.apply(1); h.apply(6); h.apply(2); h.apply(6)
check(!h.isOver, "horizontal: not over before the 4th")
h.apply(3)
check(h.isOver && h.winner == 0, "horizontal four wins for player 0")

// vertical: p0 stacks col 2 four high
var v = ConnectFour()
v.apply(2); v.apply(5); v.apply(2); v.apply(5); v.apply(2); v.apply(5)
check(!v.isOver, "vertical: not over at three")
v.apply(2)
check(v.isOver && v.winner == 0, "vertical four wins for player 0")

// AI TAKES a win: p0 has 0,1,2 on the bottom and is to move -> must play 3
var w = ConnectFour()
w.apply(0); w.apply(6); w.apply(1); w.apply(6); w.apply(2); w.apply(6)
check(w.current == 0, "p0 to move in the take-the-win position")
let ai = AlphaBetaAI<ConnectFour>(maxDepth: 6)
check(ai.bestMove(w) == 3, "AI plays the winning column (3)")

// AI BLOCKS: p1 has 0,1,2 on the bottom, p0 to move -> must block 3
var b = ConnectFour()
b.apply(4); b.apply(0); b.apply(5); b.apply(1); b.apply(4); b.apply(2)
check(b.current == 0, "p0 to move in the must-block position")
check(ai.bestMove(b) == 3, "AI blocks the opponent's winning column (3)")

// draw-ish sanity: legalMoves shrinks as a column fills
var f = ConnectFour()
for _ in 0..<6 { f.apply(0) ; if f.isOver { break } }
check(!f.legalMoves().contains(0), "a full column is no longer a legal move")

print("all ConnectFour + AI assertions passed")
