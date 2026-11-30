// Nine Men's Morris checks. Run via main.swift: testNineMensMorris()
import Foundation

func testNineMensMorris() {
    print("NineMensMorris:")
    typealias M = NineMensMorris
    let P = M.cells   // point index -> cell
    func cellsOf(_ idx: [Int], _ p: Int) -> [Cell: PlayerIndex] { Dictionary(uniqueKeysWithValues: idx.map { (P[$0], p) }) }

    // Geometry
    check(Set(P).count == 24 && P.allSatisfy { (0..<7).contains($0.col) && (0..<7).contains($0.row) }, "morris: 24 distinct points on 7x7")
    check(M.edges.count == 32 && M.mills.count == 16, "morris: 32 lines, 16 mills")
    check(M.adjacent[0] == [1, 7] && M.adjacent[1] == [0, 2, 9] && M.adjacent[9] == [1, 8, 10, 17], "morris: adjacency")
    let g0 = M()
    check(g0.layout.cells.count == 24 && g0.lines.count == 32, "morris: layout + lines")
    check(g0.cellStyle(P[0]) == .point && g0.pieceStyle == .disc, "morris: point cells, disc pieces")
    check(g0.legalMoves().count == 24 && g0.statusNote == "PLACE 9 LEFT", "morris: 24 placements, PLACE 9 LEFT")
    check(g0.shape(of: g0.legalMoves()[0]).text == "a7" && g0.shape(of: g0.legalMoves()[0]).path == [Cell(0, 0)], "morris: notation a7 = top-left")

    // Placing alternates, men counted
    var g = M()
    g.apply(MorrisMove(from: -1, to: 0, isRemoval: false))
    check(g.current == 1 && g.inHand == [8, 9] && g.occupant(P[0]) == 0, "morris: placement passes the turn")

    // Mill in placement -> same player removes; mill-protected men skipped
    // P0 at 0,1 (needs 2); P1 has a mill 8,9,10 plus a loose man at 20.
    var mill = M(men: cellsOf([0, 1], 0).merging(cellsOf([8, 9, 10, 20], 1)) { a, _ in a }, inHand: [5, 5], current: 0)
    mill.apply(MorrisMove(from: -1, to: 2, isRemoval: false))
    check(mill.current == 0 && mill.pendingRemoval && mill.statusNote == "REMOVE AN ENEMY MAN", "morris: mill -> same player must remove")
    let rem = mill.legalMoves()
    check(rem.map { $0.to } == [20] && rem.allSatisfy { $0.isRemoval }, "morris: men in a mill are protected")
    check(mill.shape(of: rem[0]).isCapture && mill.shape(of: rem[0]).path.count == 1, "morris: removal is a capture placement-path")
    mill.apply(rem[0])
    check(mill.current == 1 && !mill.pendingRemoval && mill.occupant(P[20]) == nil && mill.onBoard[1] == 3, "morris: removal clears the man, passes the turn")
    check(mill.pliesSinceRemoval == 0, "morris: removal resets the draw counter")

    // All enemy men in mills -> any may be removed
    var allMill = M(men: cellsOf([0, 1], 0).merging(cellsOf([8, 9, 10], 1)) { a, _ in a }, inHand: [5, 5], current: 0)
    allMill.apply(MorrisMove(from: -1, to: 2, isRemoval: false))
    check(allMill.legalMoves().map { $0.to } == [8, 9, 10], "morris: all in mills -> all removable")

    // Movement phase: only along lines
    let mv = M(men: cellsOf([0, 12, 22, 5], 0).merging(cellsOf([1, 14, 3, 19], 1)) { a, _ in a }, inHand: [0, 0], current: 0)
    check(mv.statusNote == "MOVE", "morris: MOVE note")
    let mvs = mv.legalMoves()
    check(mvs.allSatisfy { M.adjacent[$0.from].contains($0.to) && $0.from >= 0 } && mvs.contains { $0.from == 0 && $0.to == 7 }, "morris: slide moves only to adjacent empty points")
    check(!mvs.contains { $0.from == 0 && $0.to == 1 }, "morris: can't move onto an occupied point")
    check(mv.shape(of: mvs[0]).path.count == 2, "morris: slide shape is from->to")

    // Flying with exactly 3 men
    let fly = M(men: cellsOf([0, 12, 22], 0).merging(cellsOf([1, 14, 3, 19], 1)) { a, _ in a }, inHand: [0, 0], current: 0)
    check(fly.statusNote == "FLY" && fly.legalMoves().count == 3 * 17, "morris: 3 men fly anywhere (3 x 17 empties)")

    // Lose at 2 men
    var two = M(men: cellsOf([0, 1, 2], 1).merging(cellsOf([12, 22, 5], 0)) { a, _ in a }, inHand: [0, 0], current: 1, pendingRemoval: true)
    two.apply(two.legalMoves()[0])
    check(two.isOver && two.winner == 1, "morris: reduced to 2 men loses")

    // Blocked side loses: P0 men at 0-3 boxed in by P1
    let boxed = M(men: cellsOf([0, 1, 2, 3], 0).merging(cellsOf([7, 9, 4, 11, 15, 6], 1)) { a, _ in a }, inHand: [0, 0], current: 0)
    check(boxed.isOver && boxed.winner == 1, "morris: no legal move loses")

    // Draw after 100 plies without a removal (play only non-mill moves)
    var dr = M(men: cellsOf([0, 4, 16, 20], 0).merging(cellsOf([2, 6, 18, 22], 1)) { a, _ in a }, inHand: [0, 0], current: 0)
    var plies = 0
    while !dr.isOver && plies < 200 {
        guard let m = dr.legalMoves().first(where: { var c = dr; c.apply($0); return !c.pendingRemoval }) else { break }
        dr.apply(m); plies += 1
    }
    check(dr.isOver && dr.winner == nil && plies == 100, "morris: 100 plies without removal draws (\(plies))")

    // Random playouts
    for _ in 0..<20 { randomPlayout(M()) }
    // Determinism of move order
    var a = M(), b = M()
    for _ in 0..<40 where !a.isOver {
        let ma = a.legalMoves(), mb = b.legalMoves()
        check(ma == mb, "morris: legalMoves deterministic")
        let i = rnd(ma.count); a.apply(ma[i]); b.apply(mb[i])
    }

    // Root scores with blunder > 0 are exact (no root cutoff); 1e-12 never actually blunders. With blunder 0 the
    // core's root alpha can report a pruned move's bound as a tie with the best (see report), so use this here.
    func exactAI(_ d: Int) -> ParanoidAI<M> { ParanoidAI<M>(maxDepth: d, blunder: 1e-12) }
    // AI: takes the win (mill then remove, enemy at 3 -> 2)
    let win = M(men: cellsOf([0, 1, 3, 20], 0).merging(cellsOf([12, 14, 22], 1)) { a, _ in a }, inHand: [0, 0], current: 0)
    let wi = exactAI(3).bestIndex(win)!
    var wg = win; wg.apply(win.legalMoves()[wi])
    check(wg.pendingRemoval, "morris AI closes the winning mill (\(win.shape(of: win.legalMoves()[wi]).text))")
    wg.apply(wg.legalMoves()[exactAI(3).bestIndex(wg)!])
    check(wg.isOver && wg.winner == 0, "morris AI wins by removal")

    // AI: blocks a loss. P0 flies (3 men), P1 threatens mill 0-1-2 (has 0,1). P0 must fly to 2.
    let blk = M(men: cellsOf([12, 22, 5], 0).merging(cellsOf([0, 1, 3, 15], 1)) { a, _ in a }, inHand: [0, 0], current: 0)
    let bi = exactAI(3).bestIndex(blk)!
    check(blk.legalMoves()[bi].to == 2, "morris AI blocks the mill (\(blk.shape(of: blk.legalMoves()[bi]).text))")

    // Nova timing: opening, mid-placement, and movement phase
    let novaDepth = 6   // BoardGameKind depth table [2, 3, 5, 6]
    var mid = M()
    for _ in 0..<10 where !mid.isOver { let ms = mid.legalMoves(); mid.apply(ms[rnd(ms.count)]) }
    var worst = 0.0
    for pos in [M(), mid, mv, fly] {
        let t = Date()
        let i = ParanoidAI<M>(maxDepth: novaDepth).bestIndex(pos)
        worst = max(worst, Date().timeIntervalSince(t))
        check(i != nil && i! < pos.legalMoves().count, "morris AI returns a legal index")
    }
    print("  morris Nova depth \(novaDepth) worst: \(String(format: "%.3f", worst)) s")
    check(worst < 1.0, "morris Nova < 1 s")
}
