// Conquest checks: map sanity, setup, phases, dice resolution, fortify chains, elimination, ply cap, AI, timing.
import Foundation

func testConquest() {
    print("Conquest:")
    let N = Conquest.count
    // sector ids used below
    let alaska = 0, dew = 1, greenland = 2, norad = 3, caribbean = 4, urals = 9, kamchatka = 17

    // --- map
    check(Conquest.cells.count == N && Set(Conquest.cells).count == N, "conquest: 20 distinct sectors")
    check(Conquest.cells.allSatisfy { (0..<14).contains($0.col) && (0..<8).contains($0.row) }, "conquest: map fits 14x8")
    check(Conquest.names.allSatisfy { $0.count <= 12 }, "conquest: labels <= 12 chars")
    check((0..<N).allSatisfy { i in Conquest.adjacent[i].allSatisfy { Conquest.adjacent[$0].contains(i) } }, "conquest: adjacency symmetric")
    check(Conquest.adjacent[alaska].contains(kamchatka), "conquest: Bering link ALASKA-KAMCHATKA")
    var seen: Set<Int> = [0], stack = [0]
    while let x = stack.popLast() { for y in Conquest.adjacent[x] where !seen.contains(y) { seen.insert(y); stack.append(y) } }
    check(seen.count == N, "conquest: map is connected")
    check((0..<5).allSatisfy { t in Conquest.theatre.contains(t) }, "conquest: 5 theatres populated")
    let g0 = Conquest(players: 2, seed: 7)
    check(g0.lines.count == 31 && g0.layout.cells.allSatisfy { g0.cellStyle($0) == .node && g0.label($0) != nil }, "conquest: node cells, labels, 31 borders")

    // --- setup
    for n in [2, 3, 4] {
        for seed: UInt64 in [1, 2, 99] {
            let g = Conquest(players: n, seed: seed)
            let terr = (0..<n).map(g.territories)
            check(terr.reduce(0, +) == N && terr.max()! - terr.min()! <= 1, "conquest \(n)p seed \(seed): dealt round-robin \(terr)")
            check((0..<n).allSatisfy { g.totalArmies(of: $0) == Conquest.startingArmies(n) }, "conquest \(n)p: equal army totals \(Conquest.startingArmies(n))")
            check((0..<N).allSatisfy { g.armies(at: $0) >= 1 }, "conquest \(n)p: >= 1 army per sector")
        }
        let g = Conquest(players: n, seed: 5)
        check(g.current == 0 && g.phase == .reinforce && g.reinforcementsLeft == g.income(0), "conquest \(n)p: seat 0 starts reinforcing")
        check(g.statusNote == "REINFORCE · \(g.income(0)) LEFT", "conquest \(n)p: status note \(g.statusNote!)")
        check(g.score(of: 0) == g.territories(of: 0) && g.stack(Conquest.cells[0]) == g.armies(at: 0) && g.marker(Conquest.cells[0]) == "\(g.armies(at: 0))", "conquest: score/stack/marker")
    }
    check(Conquest(players: 2, seed: 1).legalMoves() != Conquest(players: 2, seed: 2).legalMoves() ||
          (0..<N).contains { Conquest(players: 2, seed: 1).armies(at: $0) != Conquest(players: 2, seed: 2).armies(at: $0) }, "conquest: seed changes the deal")

    // --- income: p0 owns NORTHCOM + SOUTHCOM (7) + BALTIC, KOLA (9 sectors) -> 3 + 3 + 2
    var owners = (0..<N).map { $0 <= 8 ? 0 : 1 }
    let inc = Conquest(players: 2, owners: owners, armies: Array(repeating: 1, count: N))
    check(inc.income(0) == 8 && inc.income(1) == 3 + 3 + 3, "conquest: income = max(3, n/3) + theatre bonuses (\(inc.income(0)), \(inc.income(1)))")

    // --- reinforce phase
    var r = Conquest(players: 2, owners: owners, armies: Array(repeating: 1, count: N), reinforcements: 2)
    check(r.legalMoves() == (0...8).map { .place($0) }, "conquest: placements only on own sectors")
    r.apply(.place(8))
    check(r.armies(at: 8) == 2 && r.reinforcementsLeft == 1 && r.phase == .reinforce && r.current == 0, "conquest: one army per placement")
    r.apply(.place(8))
    check(r.phase == .attack && r.statusNote == "ATTACK" && r.current == 0, "conquest: last placement opens ATTACK")
    check(r.legalMoves() == [.attack(from: 8, to: urals), .endAttacks], "conquest: only >=2-army sectors attack adjacent enemies")
    r.apply(.endAttacks)
    check(r.phase == .fortify && r.statusNote == "FORTIFY" && r.current == 0, "conquest: end attacks opens FORTIFY")
    r.apply(.endTurn)
    check(r.current == 1 && r.phase == .reinforce && r.reinforcementsLeft == r.income(1), "conquest: end turn passes to the next seat")

    // --- dice resolution invariants over many rolls
    var rolls = 0, conquests = 0
    for seed: UInt64 in 0..<300 {
        let atk = 2 + Int(seed % 6), def = 1 + Int(seed / 6 % 4)
        var arm = Array(repeating: 1, count: N); arm[alaska] = atk; arm[kamchatka] = def
        owners = Array(repeating: 0, count: N); owners[kamchatka] = 1; owners[16] = 1
        var b = Conquest(players: 2, owners: owners, armies: arm, phase: .attack, seed: seed)
        let ad = min(3, atk - 1), dd = min(2, def)
        b.apply(.attack(from: alaska, to: kamchatka)); rolls += 1
        let bt = b.lastBattle!
        let ok = bt.attackDice.count == ad && bt.defendDice.count == dd && bt.attackerLost + bt.defenderLost == min(ad, dd)
            && bt.attackDice == bt.attackDice.sorted(by: >) && bt.attackDice.allSatisfy { (1...6).contains($0) }
        let expectDefLost = (0..<min(ad, dd)).filter { bt.attackDice[$0] > bt.defendDice[$0] }.count   // ties to the defender
        check(ok && bt.defenderLost == expectDefLost, "conquest: roll \(seed) — dice counts, pairwise compare, ties to defender")
        if bt.conquered {
            conquests += 1
            check(b.owner(of: kamchatka) == 0 && b.armies(at: kamchatka) == ad && b.armies(at: alaska) == atk - ad && b.armies(at: alaska) >= 1,
                  "conquest: conquest moves the attacking dice in, keeps >= 1 behind")
        } else {
            check(b.owner(of: kamchatka) == 1 && b.armies(at: kamchatka) == def - bt.defenderLost && b.armies(at: alaska) == atk - bt.attackerLost,
                  "conquest: failed roll only removes losses")
        }
        check(b.phase == .attack && b.current == 0, "conquest: still attacking after a roll")
    }
    check(conquests > 20 && conquests < rolls, "conquest: \(conquests)/\(rolls) rolls conquered")
    check(Conquest(players: 2).shape(of: .attack(from: 0, to: 17)).isCapture, "conquest: attacks are flagged isCapture")

    // exact odds
    let o32 = Conquest.outcomes[3][2]
    check(abs(o32.map { $0.2 }.reduce(0, +) - 1) < 1e-9 && abs(o32.first { $0.1 == 2 }!.2 - 2890.0 / 7776) < 1e-9, "conquest: 3v2 odds exact")
    check(abs(Conquest.conquestOdds(spare: 1, defenders: 1) - 15.0 / 36) < 1e-9, "conquest: 1v1 odds = 15/36")
    check(Conquest.conquestOdds(spare: 10, defenders: 3) > 0.9 && Conquest.conquestOdds(spare: 2, defenders: 8) < 0.05, "conquest: odds table sane")

    // --- winning by conquest, elimination, seat skipping
    owners = Array(repeating: 0, count: N); owners[kamchatka] = 1
    var arm = Array(repeating: 1, count: N); arm[alaska] = 40
    var w = Conquest(players: 2, owners: owners, armies: arm, phase: .attack, seed: 3)
    while !w.isOver && w.armies(at: alaska) > 1 { w.apply(.attack(from: alaska, to: kamchatka)) }
    check(w.isOver && w.winner == 0 && w.legalMoves().isEmpty, "conquest: owning every sector wins")

    owners = Array(repeating: 0, count: N); owners[kamchatka] = 2; for i in 4...6 { owners[i] = 1 }
    var e = Conquest(players: 3, owners: owners, armies: arm, phase: .attack, seed: 4)
    while e.owner(of: kamchatka) == 2 { e.apply(.attack(from: alaska, to: kamchatka)) }
    check(e.territories(of: 2) == 0 && !e.isOver, "conquest 3p: seat 2 eliminated, game goes on")
    e.apply(.endAttacks); e.apply(.endTurn)
    check(e.current == 1, "conquest 3p: turn passes to seat 1")
    for _ in 0..<e.income(1) { e.apply(e.legalMoves()[0]) }
    e.apply(.endAttacks); e.apply(.endTurn)
    check(e.current == 0 && e.phase == .reinforce, "conquest 3p: eliminated seat 2 is skipped")

    // --- fortify along chains of own sectors
    owners = Array(repeating: 1, count: N); for i in [alaska, dew, greenland, norad, urals] { owners[i] = 0 }
    arm = Array(repeating: 1, count: N); arm[alaska] = 6
    var f = Conquest(players: 2, owners: owners, armies: arm, phase: .fortify)
    let fm = f.legalMoves()
    check(fm.contains(.fortify(from: alaska, to: greenland)) && fm.contains(.fortify(from: alaska, to: norad)), "conquest: fortify along own chain")
    check(!fm.contains(.fortify(from: alaska, to: urals)) && !fm.contains(.fortify(from: alaska, to: caribbean)), "conquest: no fortify across enemy sectors")
    check(fm.last == .endTurn && !fm.contains { if case .fortify(let a, _) = $0 { return a != alaska }; return false }, "conquest: only >= 2-army sectors fortify")
    check(f.shape(of: .fortify(from: alaska, to: greenland)).text == "move 5 ALASKA → GREENLAND", "conquest: fortify notation")
    f.apply(.fortify(from: alaska, to: greenland))
    check(f.armies(at: alaska) == 1 && f.armies(at: greenland) == 6 && f.current == 1 && f.phase == .reinforce, "conquest: fortify moves all but one, ends the turn")
    check(Conquest(players: 2).shape(of: .endAttacks).path.isEmpty && Conquest(players: 2).shape(of: .endTurn).text == "end turn", "conquest: button moves")

    // --- ply cap
    owners = (0..<N).map { $0 < 11 ? 0 : 1 }
    var cap = Conquest(players: 2, owners: owners, armies: Array(repeating: 1, count: N), phase: .fortify, plies: Conquest.maxPlies - 1)
    cap.apply(.endTurn)
    check(cap.isOver && cap.winner == 0, "conquest: ply cap -> most sectors wins")
    owners = (0..<N).map { $0 < 10 ? 0 : 1 }
    var tie = Conquest(players: 2, owners: owners, armies: Array(repeating: 1, count: N), phase: .fortify, plies: Conquest.maxPlies - 1)
    tie.apply(.endTurn)
    check(tie.isOver && tie.winner == nil, "conquest: ply cap tie is a draw")

    // --- random playouts
    for n in [2, 3, 4] {
        for seed: UInt64 in [1, 2, 3] {
            let end = randomPlayout(Conquest(players: n, seed: seed), cap: 2000)
            check(end.plies <= Conquest.maxPlies, "conquest \(n)p seed \(seed): ended at ply \(end.plies), winner \(String(describing: end.winner))")
        }
    }

    // --- determinism
    func play(_ seed: UInt64) -> Conquest {
        var g = Conquest(players: 3, seed: seed)
        var k: UInt64 = seed
        for _ in 0..<400 where !g.isOver {
            let m = g.legalMoves()
            k = k &* 6364136223846793005 &+ 1442695040888963407
            g.apply(m[Int((k >> 33) % UInt64(m.count))])
        }
        return g
    }
    let d1 = play(42), d2 = play(42)
    check((0..<N).allSatisfy { d1.owner(of: $0) == d2.owner(of: $0) && d1.armies(at: $0) == d2.armies(at: $0) }
          && d1.lastBattle == d2.lastBattle && d1.current == d2.current && d1.plies == d2.plies, "conquest: same seed + same moves replay identically")

    // --- AI
    owners = Array(repeating: 0, count: N); owners[kamchatka] = 1
    arm = Array(repeating: 1, count: N); arm[alaska] = 12; arm[kamchatka] = 2
    let win = Conquest(players: 2, owners: owners, armies: arm, phase: .attack)
    for l in 0...3 {
        // level 0 is timid and may wait; every other level goes for the kill
        let i = win.customAI(level: l)!
        check(i >= 0 && i < win.legalMoves().count, "conquest L\(l): legal index")
        if l > 0 { check(win.legalMoves()[i] == .attack(from: alaska, to: kamchatka), "conquest L\(l): attacks for the win") }
    }
    owners = (0..<N).map { $0 < 7 ? 0 : 1 }
    arm = Array(repeating: 1, count: N); arm[greenland] = 2; arm[7] = 9
    let bad = Conquest(players: 2, owners: owners, armies: arm, phase: .attack)
    for l in 0...3 { check(bad.legalMoves()[bad.customAI(level: l)!] == .endAttacks, "conquest L\(l): ends attacks at bad odds") }
    // interior armies go to the front
    owners = Array(repeating: 1, count: N); for i in [alaska, dew, greenland, norad] { owners[i] = 0 }
    arm = Array(repeating: 1, count: N); arm[dew] = 8; arm[7] = 6
    let fr = Conquest(players: 2, owners: owners, armies: arm, phase: .fortify)
    for l in 1...3 {
        let m = fr.legalMoves()[fr.customAI(level: l)!]
        check(m == .fortify(from: dew, to: greenland), "conquest L\(l): fortifies interior DEW LINE to the GREENLAND front (\(m))")
    }
    // reinforcements go to a border; Nova pushes for the next theatre (ANDES completes SOUTHCOM)
    owners = Array(repeating: 1, count: N); for i in [alaska, dew, greenland, norad, caribbean, 5] { owners[i] = 0 }
    arm = Array(repeating: 1, count: N); arm[7] = 6; arm[kamchatka] = 4; arm[6] = 2
    let rf = Conquest(players: 2, owners: owners, armies: arm, reinforcements: 5)
    for l in 0...3 {
        guard case .place(let t) = rf.legalMoves()[rf.customAI(level: l)!] else { check(false, "conquest: placement"); return }
        if l > 0 { check(t != dew && t != norad, "conquest L\(l): never reinforces the interior") }
        if l == 3 { check(t == caribbean || t == 5, "conquest Nova: reinforces toward ANDES to complete SOUTHCOM (\(Conquest.names[t]))") }
    }

    // AI vs AI: legal indices throughout, Nova beats Easy, decisions are fast
    var worst = 0.0, novaWins = 0, games = 0
    for seed: UInt64 in 1...12 {
        var g = Conquest(players: 2, seed: seed)
        let nova = Int(seed % 2)
        while !g.isOver {
            let lvl = g.current == nova ? 3 : 0
            let t = Date()
            let i = g.customAI(level: lvl)!
            worst = max(worst, Date().timeIntervalSince(t))
            let ms = g.legalMoves()
            if i < 0 || i >= ms.count { check(false, "conquest AI index legal"); return }
            g.apply(ms[i])
        }
        games += 1
        if g.winner == nova { novaWins += 1 }
    }
    check(novaWins >= 10, "conquest: Nova beats Easy \(novaWins)/\(games)")
    var medWins = 0
    for seed: UInt64 in 20...29 {
        var g = Conquest(players: 2, seed: seed)
        let nova = Int(seed % 2)
        while !g.isOver { g.apply(g.legalMoves()[g.customAI(level: g.current == nova ? 3 : 1)!]) }
        if g.winner == nova { medWins += 1 }
    }
    print("  Nova vs Medium: \(medWins)/10")
    for n in [3, 4] {
        var g = Conquest(players: n, seed: 77)
        while !g.isOver {
            let t = Date()
            let i = g.customAI(level: g.current == 0 ? 3 : 2)!
            worst = max(worst, Date().timeIntervalSince(t))
            g.apply(g.legalMoves()[i])
        }
        check(g.isOver, "conquest \(n)p AI game ends at ply \(g.plies), winner \(String(describing: g.winner))")
    }
    print(String(format: "  worst AI decision: %.2f ms", worst * 1000))
    check(worst < 0.05, "conquest: every AI decision < 50 ms")
}
