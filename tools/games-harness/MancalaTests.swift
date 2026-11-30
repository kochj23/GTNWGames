// Mancala (Kalah 6x4) checks. Run via main.swift: testMancala()
import Foundation

func testMancala() {
    print("Mancala:")
    typealias K = Mancala
    let C = K.cells   // slot -> cell
    let g0 = K()

    // Layout + rendering
    check(g0.layout.cells.count == 14 && Set(C).count == 14, "mancala: 14 cells")
    check(g0.legalMoves() == [0, 1, 2, 3, 4, 5] && g0.current == 0, "mancala: seat 0 opens with 6 pits")
    check(C.allSatisfy { g0.occupant($0) == nil && g0.cellStyle($0) == .pit }, "mancala: neutral seeds, pit cells")
    check((0..<6).allSatisfy { g0.marker(C[$0]) == "4" } && g0.marker(C[6]) == "0" && g0.marker(C[13]) == "0", "mancala: markers are seed counts")
    check((0..<6).allSatisfy { g0.point(C[$0]).y > g0.point(C[7]).y }, "mancala: seat 0 pits along the bottom")
    check(g0.point(C[6]).x > g0.point(C[5]).x && g0.point(C[13]).x < g0.point(C[12]).x, "mancala: seat 0 store right, seat 1 store left")
    check((0..<5).allSatisfy { g0.point(C[$0 + 1]).x > g0.point(C[$0]).x && g0.point(C[$0 + 8]).x < g0.point(C[$0 + 7]).x }, "mancala: sowing runs counter-clockwise on screen")
    check(g0.label(C[6]) == nil && g0.label(C[0]) == "1", "mancala: brief labels")
    check(g0.shape(of: 2).path == [C[2]] && g0.shape(of: 2).hot == [C[2]], "mancala: move = click the pit")

    // Extra turn: pit 3 (slot 2) with 4 seeds ends in the store
    var g = K()
    check(g.shape(of: 2).text == "pit 3 +turn", "mancala: notation shows the extra turn")
    g.apply(2)
    check(g.current == 0 && g.seeds(6) == 1 && g.statusNote == "EXTRA TURN", "mancala: last seed in own store = another turn")
    g.apply(0)
    check(g.current == 1 && g.statusNote == nil, "mancala: normal move passes the turn")
    check(g.score(of: 0) == 1 && g.score(of: 1) == 0, "mancala: score = store")

    // Capture: slot 0 has 1 seed, slot 1 empty, opposite (slot 11) has 5
    var cap = K(slots: [1, 0, 3, 0, 0, 0, 0,  2, 2, 2, 2, 5, 2, 0], current: 0)
    let cs = cap.shape(of: 0)
    check(cs.isCapture && cs.text == "pit 1 x6", "mancala: capture flagged (\(cs.text))")
    cap.apply(0)
    check(cap.seeds(6) == 6 && cap.seeds(1) == 0 && cap.seeds(11) == 0 && cap.current == 1, "mancala: own empty pit captures it + opposite")
    // No capture when the opposite pit is empty
    var nocap = K(slots: [1, 0, 3, 0, 0, 0, 0,  2, 2, 2, 2, 0, 2, 0], current: 0)
    check(!nocap.shape(of: 0).isCapture, "mancala: no capture opposite an empty pit")
    nocap.apply(0)
    check(nocap.seeds(1) == 1 && nocap.seeds(6) == 0, "mancala: seed stays when nothing opposite")
    // Landing in an empty pit on the OPPONENT's side doesn't capture
    var opp = K(slots: [1, 0, 0, 0, 0, 3, 0,  0, 0, 2, 2, 2, 2, 0], current: 0)
    opp.apply(5)
    check(opp.seeds(8) == 1 && opp.seeds(6) == 1 && opp.current == 1, "mancala: no capture on the enemy side")

    // Skips the opponent's store
    var lap = K(slots: [0, 0, 0, 0, 0, 10, 0,  1, 1, 1, 1, 1, 1, 0], current: 0)
    lap.apply(5)
    check(lap.seeds(13) == 0 && lap.seeds(6) >= 1 && lap.seeds(0) == 1 && lap.seeds(5) == 0, "mancala: sowing skips the enemy store")

    // Game end: side empties -> other side sweeps
    var end = K(slots: [0, 0, 0, 0, 0, 1, 20,  1, 2, 0, 0, 0, 0, 20], current: 0)
    end.apply(5)
    check(end.isOver && end.seeds(6) == 21 && end.seeds(13) == 23 && end.winner == 1, "mancala: empty side ends, other sweeps, most wins")
    var draw = K(slots: [0, 0, 0, 0, 0, 1, 23,  0, 0, 0, 0, 0, 1, 23], current: 0)
    draw.apply(5)
    check(draw.isOver && draw.winner == nil, "mancala: equal stores draw")
    check(draw.legalMoves().isEmpty, "mancala: no moves after the end")

    // Random playouts + determinism
    for _ in 0..<30 {
        let f = randomPlayout(K())
        check(f.score(of: 0) + f.score(of: 1) == 48, "mancala: seeds conserved (48)")
    }
    var a = K(), b = K()
    while !a.isOver {
        let ma = a.legalMoves()
        check(ma == b.legalMoves(), "mancala: legalMoves deterministic")
        let i = rnd(ma.count); a.apply(ma[i]); b.apply(ma[i])
    }

    // Root scores with blunder > 0 are exact (no root cutoff); 1e-12 never actually blunders. With blunder 0 the
    // core's root alpha can report a pruned move's bound as a tie with the best (see report), so use this here.
    func exactAI(_ d: Int) -> ParanoidAI<K> { ParanoidAI<K>(maxDepth: d, blunder: 1e-12) }
    // AI: takes the big capture
    let tk = K(slots: [1, 0, 0, 0, 1, 0, 10,  2, 0, 0, 0, 10, 2, 15], current: 0)
    check(tk.legalMoves()[exactAI(4).bestIndex(tk)!] == 0, "mancala AI takes the capture")
    // AI: defuses a capture threat on its 12-seed pit (P1 slot 11 -> empty 12 would capture slot 0)
    let df = K(slots: [12, 0, 0, 1, 0, 0, 10,  0, 0, 0, 3, 1, 0, 10], current: 0)
    check(df.legalMoves()[exactAI(4).bestIndex(df)!] == 0, "mancala AI defends its big pit")
    // AI: picks the only winning line (extra turn then empty-side ending)
    let wn = K(slots: [0, 0, 0, 0, 2, 1, 22,  0, 0, 0, 0, 0, 3, 20], current: 0)
    let wi = wn.legalMoves()[exactAI(6).bestIndex(wn)!]
    var wg = wn; wg.apply(wi)
    while !wg.isOver && wg.current == 0 { wg.apply(wg.legalMoves()[exactAI(6).bestIndex(wg)!]) }
    check(wi == 5 && wg.isOver && wg.winner == 0, "mancala AI finds the only winning line (\(wi))")

    // Nova timing
    let novaDepth = 12   // BoardGameKind depth table [2, 5, 9, 12]
    var mid = K()
    for _ in 0..<8 where !mid.isOver { let ms = mid.legalMoves(); mid.apply(ms[rnd(ms.count)]) }
    var worst = 0.0
    for pos in [K(), mid, df] {
        let t = Date()
        let i = ParanoidAI<K>(maxDepth: novaDepth).bestIndex(pos)
        worst = max(worst, Date().timeIntervalSince(t))
        check(i != nil && i! < pos.legalMoves().count, "mancala AI returns a legal index")
    }
    print("  mancala Nova depth \(novaDepth) worst: \(String(format: "%.3f", worst)) s")
    check(worst < 1.0, "mancala Nova < 1 s")
}
