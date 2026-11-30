// Battleship engine checks. Called from main.swift as testBattleship().
import Foundation

func testBattleship() {
    print("Battleship:")
    let g = Battleship(seed: 42)
    for side in 0..<2 {
        let all = g.ships[side].flatMap { $0 }
        check(g.ships[side].map(\.count) == Battleship.fleet, "bs: side \(side) fleet is 5,4,3,3,2")
        check(Set(all).count == 17 && all.allSatisfy { (0..<100).contains($0) }, "bs: side \(side) ships don't overlap, on the board")
        check(g.ships[side].allSatisfy { s in
            let rows = Set(s.map { $0 / 10 }), cols = Set(s.map { $0 % 10 })
            return (rows.count == 1 && cols.count == s.count && cols.max()! - cols.min()! == s.count - 1)
                || (cols.count == 1 && rows.count == s.count && rows.max()! - rows.min()! == s.count - 1)
        }, "bs: side \(side) ships are straight and contiguous")
    }
    check(Battleship(seed: 42).ships == g.ships, "bs: same seed, same fleets")
    check(Battleship(seed: 43).ships != g.ships, "bs: different seed, different fleets")
    check(g.layout.cells.count == 200 && Set(g.layout.cells).count == 200, "bs: two 10x10 oceans, no overlapping cells")
    check(g.layout.cells.allSatisfy { $0.col != 10 }, "bs: one-column gap between the oceans")
    check(g.legalMoves().count == 100 && g.current == 0, "bs: seat 0 opens with 100 shots")
    check(g.shape(of: g.legalMoves()[0]).path[0].col >= 11, "bs: seat 0 fires into the RIGHT ocean")
    check(g.shape(of: 26).text == "fire C7", "bs: notation 'fire C7'")
    check(g.cellStyle(Cell(0, 0)) == .tile(dark: false) && g.cellStyle(Cell(11, 0)) == .tile(dark: true), "bs: tile cells")
    check(g.pieceStyle == .block, "bs: block pieces")

    // Explicit fleets: side 0 ships across rows 0..4, side 1 ships across rows 5..9.
    let f0 = [[0, 1, 2, 3, 4], [10, 11, 12, 13], [20, 21, 22], [30, 31, 32], [40, 41]]
    let f1 = [[50, 51, 52, 53, 54], [60, 61, 62, 63], [70, 71, 72], [80, 81, 82], [90, 91]]
    var t = Battleship(fleets: [f0, f1])
    let hit = t.shape(of: 90), miss = t.shape(of: 99)
    check(hit.isCapture && !miss.isCapture && hit.hot == hit.path, "bs: hit is a capture, miss isn't, hot = the cell")
    t.apply(90)
    check(t.current == 1 && t.marker(Cell(11, 9)) == "X", "bs: a hit marks X and passes the turn (no extra shot)")
    t.apply(99)
    check(t.marker(Cell(9, 9)) == "•" && t.current == 0, "bs: a miss marks •")
    check(!t.legalMoves().contains(90) && t.legalMoves().count == 99, "bs: can't fire the same cell twice")
    // hidden information
    check(t.occupant(Cell(11, 9), viewer: 1) == 1 && t.occupant(Cell(11, 9), viewer: 0) == nil, "bs: hit-but-afloat ship stays hidden from the shooter")
    check(t.occupant(Cell(0, 0), viewer: 1) == nil && t.occupant(Cell(0, 0), viewer: 0) == 0, "bs: each seat sees only its own fleet")
    check(t.occupant(Cell(0, 0), viewer: nil) == 0 && t.occupant(Cell(11, 9)) == 1, "bs: spectators see everything")
    t.apply(91)
    check(t.occupant(Cell(11, 9), viewer: 0) == 1 && t.occupant(Cell(12, 9), viewer: 0) == 1, "bs: a sunk ship is revealed")
    check(t.score(of: 0) == 1 && t.score(of: 1) == 0, "bs: score = enemy ships sunk")
    check(t.evaluate(for: 0) == 2 && t.evaluate(for: 1) == -2, "bs: evaluate is zero-sum ship-cell lead")
    // win: seat 0 sinks the rest; seat 1 keeps missing
    var misses = (0..<100).filter { $0 >= 50 && $0 != 99 }.makeIterator()
    for target in f1.flatMap({ $0 }) where target != 90 && target != 91 {
        t.apply(misses.next()!)          // seat 1 misses
        check(!t.isOver, "bs: not over before the last ship cell (\(target))")
        t.apply(target)                  // seat 0 hits
    }
    check(t.isOver && t.winner == 0 && t.score(of: 0) == 5 && t.legalMoves().isEmpty, "bs: sinking the whole fleet wins")

    // AI: legal index, all levels
    for lv in 0...3 { let i = g.customAI(level: lv)!; check((0..<g.legalMoves().count).contains(i), "bs: AI level \(lv) returns a legal index") }
    // AI targets around an unsunk hit (levels 1..3)
    var a = Battleship(fleets: [f0, f1])
    a.apply(55); a.apply(0); a.apply(62); a.apply(1)     // seat 0 hit side-1 cell 62 (the 4-ship, afloat)
    let nbr: Set<Int> = [52, 72, 61, 63]
    for lv in 1...3 {
        let m = a.legalMoves()[a.customAI(level: lv)!]
        check(nbr.contains(m), "bs: AI level \(lv) fires next to the open hit (\(Battleship.name(m)))")
    }
    // two hits in a row -> level 2+ continues the line
    var b = a; b.apply(63); b.apply(2)
    for lv in 2...3 {
        let m = b.legalMoves()[b.customAI(level: lv)!]
        check([61, 64].contains(m), "bs: AI level \(lv) extends the line of hits (\(Battleship.name(m)))")
    }
    // no cheating: the AI's shot scores depend only on the visible view, so two games that differ only in the
    // hidden enemy fleet give identical target-mode choices (cells 52/72/61/63 only, never peeking at 72 vs 52).
    let f1b = [[50, 51, 52, 53, 54], [72, 62, 82, 92], [70, 71, 60], [80, 81, 61], [90, 91]].map { $0 } // 62 still a ship cell
    var c2 = Battleship(fleets: [f0, f1b]); c2.apply(55); c2.apply(0); c2.apply(62); c2.apply(1)
    let picks = Set((0..<200).map { _ in c2.legalMoves()[c2.customAI(level: 3)!] })
    let picksA = Set((0..<200).map { _ in a.legalMoves()[a.customAI(level: 3)!] })
    check(picks == picksA, "bs: AI choices identical when only hidden ships differ (\(picks.sorted()))")

    // Strength: average shots to sink a random fleet, solitaire style (opponent shots don't matter).
    func shotsToWin(_ level: Int, seed: UInt64) -> Int {
        var s = Battleship(seed: seed), n = 0
        while !s.isOver {
            if s.current == 0 { s.apply(s.legalMoves()[s.customAI(level: level)!]); n += 1 }
            else { s.apply(s.legalMoves()[0]) }   // seat 1 fires in order; stop if it wins first
            if s.winner == 1 { break }
        }
        return s.winner == 0 ? n : 100
    }
    var avg: [Double] = []
    for lv in 0...3 { avg.append(Double((1...20).map { shotsToWin(lv, seed: UInt64($0) * 7) }.reduce(0, +)) / 20) }
    print("    avg shots to win by level: \(avg)")
    check(avg[0] > avg[1] && avg[1] > avg[2] - 3 && avg[2] < 62 && avg[3] < 62, "bs: AI levels get stronger")

    // Determinism + random playouts
    for seed: UInt64 in [1, 2, 3, 99, 12345] { randomPlayout(Battleship(seed: seed), cap: 300) }
    var r1 = Battleship(seed: 7), r2 = Battleship(seed: 7)
    for k in 0..<60 { let m = r1.legalMoves(); let i = (k * 37) % m.count; r1.apply(m[i]); r2.apply(r2.legalMoves()[i]) }
    check(r1.layout.cells.allSatisfy { r1.marker($0) == r2.marker($0) && r1.occupant($0) == r2.occupant($0) }, "bs: same seed + same indices replay identically")

    // Nova timing (worst case: empty board, full density pass)
    let t0 = Date()
    var worst = 0.0
    var tg = Battleship(seed: 5)
    for _ in 0..<40 where !tg.isOver {
        let s = Date(); let i = tg.customAI(level: 3)!; worst = max(worst, Date().timeIntervalSince(s)); tg.apply(tg.legalMoves()[i])
    }
    print("    Nova move: worst \(String(format: "%.4f", worst)) s, 40 moves \(String(format: "%.3f", Date().timeIntervalSince(t0))) s")
    check(worst < 1.5, "bs: Nova answers < 1.5 s")
}
