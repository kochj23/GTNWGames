import Foundation

private func bc(_ s: String) -> Int {
    let suit = ["♣": 0, "♦": 1, "♥": 2, "♠": 3][String(s.last!)]!
    let rank = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"].firstIndex(of: String(s.dropLast()))!
    return suit * 13 + rank
}
private func bcs(_ s: String) -> [Int] { s.split(separator: " ").map { bc(String($0)) } }
/// Call text -> move code.
private func bcall(_ s: String) -> Int {
    switch s {
    case "P": return 35
    case "X": return 36
    case "XX": return 37
    default:
        let l = Int(String(s.first!))!
        let st = ["♣": 0, "♦": 1, "♥": 2, "♠": 3, "NT": 4][String(s.dropFirst())]!
        return (l - 1) * 5 + st
    }
}
private struct BTestRNG: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; return z ^ (z >> 31) }
}

// S: 16 HCP balanced with 5 spades; W, N, E as below. (S=0, W=1, N=2, E=3)
private let bHands = [bcs("A♠ K♠ 10♠ 7♠ 3♠ A♥ 9♥ 4♥ K♦ 8♦ 2♦ Q♣ 5♣"),
                      bcs("Q♠ 9♠ 2♠ K♥ Q♥ 8♥ 3♥ 7♦ 6♦ 4♦ A♣ 9♣ 3♣"),
                      bcs("J♠ 8♠ 4♠ J♥ 10♥ 7♥ A♦ Q♦ J♦ 3♦ K♣ 10♣ 4♣"),
                      bcs("6♠ 5♠ 6♥ 5♥ 2♥ 10♦ 9♦ 5♦ J♣ 8♣ 7♣ 6♣ 2♣")]

func testBridge() {
    print("Bridge:")
    var g = Bridge(seed: 3)
    let all = (0..<4).reduce(UInt64(0)) { $0 | g.play.hands[$1] }
    check(all == (1 << 52) - 1 && (0..<4).allSatisfy { g.play.hands[$0].nonzeroBitCount == 13 }, "bridge: 13 cards each")
    check(g.current == 0 && g.phase == .auction, "bridge: deal 1, South (seat 0) deals and calls first")
    let open = g.legalMoves()
    check(open.count == 20 && open.contains(bcall("3NT")) && open.contains(bcall("4♠")) && open.contains(bcall("5♦"))
          && !open.contains(bcall("4♣")) && !open.contains(bcall("6♠")) && !open.contains(36), "bridge: opening offers 1♣-3NT, 4♥ 4♠ 5♣ 5♦, pass")
    check(g.shape(of: bcall("1NT")).text == "1NT" && g.shape(of: 35).text == "pass" && g.shape(of: 35).path.isEmpty, "bridge: calls are buttons")
    g.apply(bcall("1♥"))
    check(g.current == 1 && g.legalMoves().contains(36) && !g.legalMoves().contains(bcall("1♥")), "bridge: double offered against an opponent's bid")
    g.apply(36)
    check(g.legalMoves().contains(37) && !g.legalMoves().contains(36), "bridge: redouble offered after a double of our bid")
    g.apply(bcall("4♠"))
    check(g.legalMoves().contains(bcall("7NT")) && g.legalMoves().contains(bcall("4NT")), "bridge: from the four level every bid is offered")
    check(g.card(Cell(0, 1), viewer: 0) == "??" && g.card(Cell(0, 0), viewer: 0) != "??", "bridge: other hands hidden")

    // Passed out -> redeal, same dealer.
    var po = Bridge(seed: 4)
    let h0 = po.play.hands[0]
    for _ in 0..<4 { po.apply(35) }
    check(po.phase == .auction && po.auction.isEmpty && po.dealNo == 0 && po.play.hands[0] != h0, "bridge: passed out deal is redealt")

    // Contract, declarer, opening leader, dummy.
    var c = Bridge(hands: bHands)
    for x in ["1♣", "P", "1♠", "P", "4♠", "P", "P", "P"] { c.apply(bcall(x)) }
    check(c.phase == .play && c.play.declarer == 2 && c.contract!.level == 4 && c.contract!.strain == 3, "bridge: N bid spades first, so N declares 4♠")
    check(c.current == 3 && c.play.dummy == 0, "bridge: East (declarer's LHO) leads; South is dummy")
    check(c.card(Cell(0, 0), viewer: 1) == "??", "bridge: dummy hidden before the opening lead")
    c.apply(c.legalMoves()[0])
    check(c.card(Cell(0, 0), viewer: 1) != "??" && c.card(Cell(0, 0), viewer: 3) != "??", "bridge: dummy face up after the opening lead")
    check(c.play.turn == 0 && c.current == 2, "bridge: on dummy's turn `current` is the declarer")
    check(c.shapes().allSatisfy { $0.path.first?.row == 0 }, "bridge: …and the moves are dummy's cards")
    check(c.legalMoves().allSatisfy { ($0 - 100) / 13 == (c.play.inTrick[3]) / 13 } || c.play.hands[0] & (UInt64(0x1FFF) << UInt64(13 * (c.play.inTrick[3] / 13))) == 0,
          "bridge: dummy must follow suit")
    for x in [1, 2, 3] { _ = x; c.apply(c.legalMoves()[0]) }
    check(c.play.tricks == 1 && c.play.won0 + c.play.won1 == 1, "bridge: trick complete")

    // Trick winner with trumps.
    var tp = BridgePlay()
    tp.trump = 2; tp.declarer = 0; tp.leader = 0; tp.turn = 0
    tp.hands[0] = 1 << UInt64(bc("A♠")); tp.hands[1] = 1 << UInt64(bc("2♥")); tp.hands[2] = 1 << UInt64(bc("K♠")); tp.hands[3] = 1 << UInt64(bc("A♦"))
    for _ in 0..<4 { tp.play(tp.legalMask().trailingZeroBitCount) }
    check(tp.won1 == 1 && tp.leader == 1, "bridge: a small trump beats the A♠")

    // Scoring.
    func sc(_ l: Int, _ st: Int, _ d: Int, _ v: Bool, _ t: Int) -> Int { Bridge.dealScore(level: l, strain: st, doubled: d, vulnerable: v, tricks: t) }
    check(sc(4, 3, 0, false, 10) == 420 && sc(4, 3, 0, true, 10) == 620, "bridge: 4♠ = 420 / 620")
    check(sc(3, 4, 0, false, 10) == 430 && sc(1, 4, 0, false, 7) == 90, "bridge: 3NT+1 = 430, 1NT = 90")
    check(sc(2, 2, 1, false, 8) == 470 && sc(1, 0, 2, false, 8) == 430, "bridge: 2♥X = 470, 1♣XX+1 = 430")
    check(sc(6, 3, 0, true, 12) == 1430 && sc(7, 4, 0, false, 13) == 1520, "bridge: slams 1430 / 1520")
    check(sc(4, 3, 1, false, 7) == -500 && sc(4, 3, 1, false, 6) == -800 && sc(4, 3, 0, true, 8) == -200 && sc(1, 4, 2, true, 6) == -400,
          "bridge: undertricks (X nv -500 / -800, vul -200, XX vul -400)")
    check(sc(2, 1, 0, false, 8) == 90 && sc(5, 0, 0, false, 11) == 400, "bridge: part score 90, 5♣ 400")

    // Vulnerability and dealer rotation.
    var vv = Bridge(seed: 1)
    check(!vv.vulnerable(0) && !vv.vulnerable(1), "bridge: deal 1 nobody vulnerable")
    vv.dealNo = 1; check(vv.vulnerable(1) && !vv.vulnerable(0) && vv.dealer == 1, "bridge: deal 2 West deals, E-W vulnerable")
    vv.dealNo = 2; check(vv.vulnerable(0) && !vv.vulnerable(1), "bridge: deal 3 N-S vulnerable")
    vv.dealNo = 3; check(vv.vulnerable(0) && vv.vulnerable(1), "bridge: deal 4 both vulnerable")

    // Random playouts: 4 deals, partnership winner, partners' scores equal.
    for seed in [1, 2, 5, 8] as [UInt64] {
        let r = randomPlayout(Bridge(seed: seed), cap: 20000)
        check(r.dealNo == 4 && r.score(of: 0) == r.score(of: 2) && r.score(of: 1) == r.score(of: 3), "bridge: seed \(seed) plays 4 deals, partners share a score")
        check(r.winner == nil ? r.teamScore[0] == r.teamScore[1] : (r.winner! < 2 && r.teamScore[r.winner!] > r.teamScore[1 - r.winner!]), "bridge: winner is seat 0 (N-S) or 1 (E-W)")
    }
    // Determinism.
    var d1 = Bridge(seed: 12), d2 = Bridge(seed: 12)
    for _ in 0..<150 where !d1.isOver { let i = rnd(d1.legalMoves().count); d1.apply(d1.legalMoves()[i]); d2.apply(d2.legalMoves()[i]) }
    check((0..<4).allSatisfy { d1.play.hands[$0] == d2.play.hands[$0] } && d1.auction == d2.auction && d1.teamScore == d2.teamScore, "bridge: same seed + moves replays")

    // Bidding.
    let b = Bridge(hands: bHands)
    check(b.legalMoves()[b.customAI(level: 2)!] == bcall("1NT"), "bridge: 16 balanced (5-3-3-2) opens 1NT")
    let b5 = Bridge(hands: [bcs("A♠ K♠ 10♠ 7♠ 3♠ A♥ 9♥ 4♥ 2♥ K♦ 8♦ 5♣ 2♣")] + Array(bHands[1...]))
    check(b5.legalMoves()[b5.customAI(level: 2)!] == bcall("1♠"), "bridge: 14 HCP 5-4-2-2 opens 1♠ (5-card majors)")
    var nt = Bridge(hands: [bcs("A♠ K♠ 7♠ 3♠ A♥ 9♥ 4♥ K♦ 8♦ 2♦ Q♣ 5♣ 2♣")] + Array(bHands[1...]))
    nt.play.hands[0] = nt.deal0[0]
    check(nt.legalMoves()[nt.customAI(level: 2)!] == bcall("1NT"), "bridge: 16 balanced opens 1NT")
    nt.apply(bcall("1NT")); nt.apply(35)
    // North: J♠ 8♠ 4♠ J♥ 10♥ 7♥ A♦ Q♦ J♦ 3♦ K♣ 10♣ 4♣ — 12 HCP, no 4-card major -> 3NT.
    check(nt.legalMoves()[nt.customAI(level: 2)!] == bcall("3NT"), "bridge: 12 opposite 1NT raises to 3NT")
    // Stayman: give North 4 hearts and 9 HCP.
    var st = Bridge(hands: [bcs("A♠ K♠ 7♠ A♥ K♥ 9♥ 4♥ K♦ 8♦ 2♦ 5♣ 3♣ 2♣"), bHands[1].filter { $0 / 13 != 2 } + bcs("2♥ 3♥ 5♥ 6♥"),
                             bcs("J♠ 8♠ 4♠ Q♥ J♥ 10♥ 7♥ Q♦ J♦ 3♦ K♣ 10♣ 4♣"), bHands[3]])
    st.apply(bcall("1NT")); st.apply(35)
    check(st.legalMoves()[st.customAI(level: 2)!] == bcall("2♣"), "bridge: Stayman with a 4-card major")
    st.apply(bcall("2♣")); st.apply(35)
    check(st.legalMoves()[st.customAI(level: 2)!] == bcall("2♥"), "bridge: opener shows 4 hearts")
    st.apply(bcall("2♥")); st.apply(35)
    let fitBid = st.legalMoves()[st.customAI(level: 2)!]
    check(fitBid == bcall("3♥") || fitBid == bcall("4♥"), "bridge: responder raises the heart fit (\(st.shape(of: fitBid).text))")
    // Full AI auctions always end and give a sensible contract on a strong deal.
    var aa = Bridge(hands: bHands)
    while aa.phase == .auction { aa.apply(aa.legalMoves()[aa.customAI(level: 2)!]) }
    print("    L2 auction: " + aa.auction.map { $0 == 35 ? "P" : $0 == 36 ? "X" : $0 == 37 ? "XX" : "\($0 / 5 + 1)" + ["♣", "♦", "♥", "♠", "NT"][$0 % 5] }.joined(separator: " ") + " -> \(aa.contractText)")
    check(aa.contract != nil && aa.play.declarer % 2 == 0, "bridge: N-S (26 HCP) buy the contract")

    // Card play: fourth hand wins cheaply; ruffs when void.
    var fp = BridgePlay()
    fp.trump = 3; fp.declarer = 1; fp.leader = 0; fp.turn = 0
    fp.hands[0] = (1 << UInt64(bc("5♥"))) | (1 << UInt64(bc("2♣")))
    fp.hands[1] = (1 << UInt64(bc("7♥"))) | (1 << UInt64(bc("3♣")))
    fp.hands[2] = (1 << UInt64(bc("9♥"))) | (1 << UInt64(bc("4♣")))
    fp.hands[3] = (1 << UInt64(bc("K♥"))) | (1 << UInt64(bc("10♥"))) | (1 << UInt64(bc("5♣")))
    fp.hands[3] &= ~(1 << UInt64(bc("5♣")))
    fp.tricks = 11
    fp.play(bc("5♥")); fp.play(bc("7♥")); fp.play(bc("9♥"))
    for lv in 1...2 { check(fp.policy(level: lv) == bc("10♥"), "bridge: L\(lv) fourth hand wins as cheaply as possible") }
    var rp = BridgePlay()
    rp.trump = 3; rp.declarer = 1; rp.leader = 0; rp.turn = 0; rp.tricks = 11
    rp.hands[0] = (1 << UInt64(bc("A♥"))) | (1 << UInt64(bc("2♣")))
    rp.hands[1] = (1 << UInt64(bc("2♠"))) | (1 << UInt64(bc("3♣")))
    rp.hands[2] = (1 << UInt64(bc("7♥"))) | (1 << UInt64(bc("4♣")))
    rp.hands[3] = (1 << UInt64(bc("K♥"))) | (1 << UInt64(bc("5♣")))
    rp.play(bc("A♥"))
    for lv in 1...2 { check(rp.policy(level: lv) == bc("2♠"), "bridge: L\(lv) ruffs the opponents' winner") }
    // Double-dummy solver sanity: N-S hold every top card.
    var dd = BridgePlay()
    dd.trump = 4; dd.declarer = 0; dd.leader = 0; dd.turn = 0; dd.tricks = 10
    dd.hands[0] = (1 << UInt64(bc("A♠"))) | (1 << UInt64(bc("A♥"))) | (1 << UInt64(bc("A♦")))
    dd.hands[1] = (1 << UInt64(bc("2♠"))) | (1 << UInt64(bc("2♥"))) | (1 << UInt64(bc("2♦")))
    dd.hands[2] = (1 << UInt64(bc("K♠"))) | (1 << UInt64(bc("K♥"))) | (1 << UInt64(bc("K♦")))
    dd.hands[3] = (1 << UInt64(bc("3♠"))) | (1 << UInt64(bc("3♥"))) | (1 << UInt64(bc("3♦")))
    check(BridgePlay.solve(dd, -1, 14) == 3, "bridge: double-dummy solver counts 3 top tricks")

    // AI legality through whole games (all levels), with dummy turns.
    var a = Bridge(seed: 31)
    var dummyTurns = 0
    while !a.isOver {
        if a.phase == .play && a.play.turn == a.play.dummy { dummyTurns += 1 }
        for lv in 0...2 { let i = a.customAI(level: lv)!; check(i >= 0 && i < a.legalMoves().count, "bridge: AI L\(lv) legal") }
        a.apply(a.legalMoves()[a.customAI(level: 2)!])
    }
    check(dummyTurns > 0, "bridge: AI plays dummy's cards on dummy's turns")

    // Hidden information: swap cards between the two hands the seat to play can't see.
    var hgame = Bridge(hands: bHands)
    while hgame.phase == .auction { hgame.apply(hgame.legalMoves()[hgame.customAI(level: 2)!]) }
    for _ in 0..<6 { hgame.apply(hgame.legalMoves()[hgame.customAI(level: 2)!]) }
    let me = hgame.play.turn
    let view = hgame.sanitized()
    let hiddenSeats = (0..<4).filter { view.hands[$0] == 0 && hgame.play.hands[$0] != 0 }
    check(hiddenSeats.count == 2 && !hiddenSeats.contains(me), "bridge: two hands hidden from the seat to play")
    var h2 = hgame
    let x = hiddenSeats[0], y = hiddenSeats[1]
    let cx = h2.play.hands[x].trailingZeroBitCount, cy = h2.play.hands[y].trailingZeroBitCount
    let swap = (UInt64(1) << UInt64(cx)) | (UInt64(1) << UInt64(cy))
    h2.play.hands[x] ^= swap; h2.play.hands[y] ^= swap
    for lv in 1...2 { check(hgame.customAI(level: lv) == h2.customAI(level: lv), "bridge: L\(lv) ignores hidden cards") }
    var r1 = BTestRNG(s: 3), r2 = BTestRNG(s: 3)
    check(hgame.aiChoice(level: 3, rng: &r1, maxSamples: 20, budget: nil) == h2.aiChoice(level: 3, rng: &r2, maxSamples: 20, budget: nil),
          "bridge: L3 sampling ignores hidden cards")
    // The bidder ignores the other hands too.
    let bb = Bridge(hands: bHands); var bb2 = Bridge(hands: bHands)
    bb2.deal0[1] = bb.deal0[3]; bb2.deal0[3] = bb.deal0[1]; bb2.play.hands = bb2.deal0
    for lv in 0...3 { check(bb.customAI(level: lv) == bb2.customAI(level: lv), "bridge: L\(lv) bidding ignores hidden hands") }

    // Strength + Nova timing: N-S at level L vs E-W level 0 / 2 on the same deals.
    func match(ns: Int, ew: Int, seeds: [UInt64], timing: Bool = false) -> (Int, Int, Double) {
        var nsPts = 0, ewPts = 0, worst = 0.0
        for s in seeds {
            var m = Bridge(seed: s)
            while !m.isOver {
                let t0 = Date()
                let i = m.customAI(level: m.current % 2 == 0 ? ns : ew)!
                if timing { worst = max(worst, Date().timeIntervalSince(t0)) }
                m.apply(m.legalMoves()[i])
            }
            nsPts += m.teamScore[0]; ewPts += m.teamScore[1]
        }
        return (nsPts, ewPts, worst)
    }
    let (p20n, p20e, _) = match(ns: 2, ew: 0, seeds: [1, 2, 3, 4, 5])
    print("    L2 (N-S) \(p20n) vs L0 (E-W) \(p20e)")
    check(p20n > p20e, "bridge: L2 beats L0")
    let (p32n, p32e, worst) = match(ns: 3, ew: 2, seeds: [6, 7], timing: true)
    print(String(format: "    L3 (N-S) %d vs L2 (E-W) %d; Nova worst decision %.3f s", p32n, p32e, worst))
    check(worst < 1.5, "bridge: Nova < 1.5 s")
}
