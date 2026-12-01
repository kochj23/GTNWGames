//
//  Poker.swift
//  GTNW Chess — No-limit Texas Hold'em on the BoardGame core, 2-6 seats.
//  Everyone starts with 1000 chips; blinds 10/20 rise every 10 hands. Bust out and you're gone; the last seat
//  with chips wins, or after 60 hands the biggest stack wins (equal stacks: a draw).
//  Actions are buttons: fold, check, call, raise to min / ½ pot / pot, all-in. Side pots are built from each
//  seat's total contribution. After every hand the table waits on a "deal" button so the showdown can be read.
//
//  Cells (row = seat): (0,s) (1,s) hole cards, (2,s) stack, (3,s) chips bet this street. Row 6: board (0...4),
//  pot (5,6), deck (6,6). `point` lays the seats out round an oval table, seat 0 at the bottom.
//

import Foundation

public enum PokerMove: Hashable, Sendable {
    case fold, check, call
    /// Raise (or bet) so this street's total in front of the seat is `to`. All-in when it uses the whole stack.
    case raise(to: Int)
    /// Next hand (the button after a hand ends).
    case deal
}

public struct Poker: HeuristicGame {
    public typealias Move = PokerMove
    /// Card 0...51: rank = c % 13 (0 = deuce … 12 = ace), suit = c / 13.
    public typealias Card = UInt8

    public static let startChips = 1000
    public static let handsPerLevel = 10
    public static let maxHands = 60
    public static let blindLevels: [(small: Int, big: Int)] = [(10, 20), (15, 30), (25, 50), (50, 100), (75, 150), (100, 200)]

    enum Street: Int, Sendable { case preflop, flop, turn, river, done }

    public let playerCount: Int
    private var rng: SeededRNG
    private var deck: [Card] = []
    private var deckPos = 0
    /// Cards forced to the top of the first deck (tests): hole cards seat 0, 1, … then the board.
    private var preset: [Card]

    public private(set) var stacks: [Int]
    private(set) var hole: [[Card]]
    public private(set) var board: [Card] = []
    /// Chips put in this street / this hand.
    private(set) var streetBet: [Int]
    private(set) var contributed: [Int]
    private(set) var folded: [Bool]
    private var inHand: [Bool]
    private var acted: [Bool]
    /// Acted since the last FULL raise: such a seat may not re-raise an incomplete all-in raise.
    private var actedFull: [Bool]
    /// Raises this hand per seat (public: the level-3 AI reads them to narrow ranges).
    private(set) var raisesThisHand: [Int]
    private(set) var raisesThisStreet: [Int]
    private var revealed: [Bool]
    private var street = Street.preflop
    private var currentBet = 0
    private var minRaise = 0
    public private(set) var button = 0
    public private(set) var handNumber = 0
    private var lastResult: String?

    public private(set) var current: PlayerIndex = 0
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?

    public var name: String { "Texas Hold'em" }
    public var pieceStyle: PieceStyle { .flat }

    public init(players: Int, seed: UInt64) { self.init(players: players, seed: seed, preset: []) }

    /// Test setup: `preset` cards go to the top of the first hand's deck; `stacks` overrides the 1000s.
    init(players: Int, seed: UInt64, preset: [Card], stacks: [Int]? = nil, button: Int = 0) {
        let n = min(6, max(2, players))
        playerCount = n
        rng = SeededRNG(seed: seed)
        self.preset = preset
        self.stacks = stacks ?? Array(repeating: Self.startChips, count: n)
        hole = Array(repeating: [], count: n)
        streetBet = Array(repeating: 0, count: n); contributed = streetBet
        folded = Array(repeating: false, count: n); inHand = folded; acted = folded; actedFull = folded; revealed = folded
        raisesThisHand = streetBet; raisesThisStreet = streetBet
        self.button = (button + n - 1) % n     // startHand moves the button on by one
        startHand()
    }

    // MARK: helpers

    public var blinds: (small: Int, big: Int) { Self.blindLevels[min(Self.blindLevels.count - 1, max(0, handNumber - 1) / Self.handsPerLevel)] }
    public var pot: Int { contributed.reduce(0, +) }
    private func alive(_ s: Int) -> Bool { stacks[s] > 0 }
    /// In the hand, not folded, chips left to bet with.
    private func canAct(_ s: Int) -> Bool { inHand[s] && !folded[s] && stacks[s] > 0 }
    private func next(after s: Int, where ok: (Int) -> Bool) -> Int? {
        for k in 1...playerCount { let j = (s + k) % playerCount; if ok(j) { return j } }
        return nil
    }
    var live: [Int] { (0..<playerCount).filter { inHand[$0] && !folded[$0] } }

    static func text(_ c: Card) -> String {
        ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"][Int(c % 13)] + ["♠", "♥", "♦", "♣"][Int(c / 13)]
    }

    // MARK: hand flow

    private mutating func startHand() {
        handNumber += 1
        var d = (0..<52).map { Card($0) }
        d.shuffle(using: &rng)
        for (i, c) in preset.enumerated() { if let j = d[i...].firstIndex(of: c) { d.swapAt(i, j) } }
        preset = []
        deck = d; deckPos = 0
        board = []; lastResult = nil
        for s in 0..<playerCount {
            inHand[s] = alive(s); folded[s] = false; revealed[s] = false
            streetBet[s] = 0; contributed[s] = 0; raisesThisHand[s] = 0; raisesThisStreet[s] = 0
            acted[s] = false; actedFull[s] = false
            hole[s] = []
        }
        for s in 0..<playerCount where inHand[s] { hole[s] = [deck[2 * s], deck[2 * s + 1]] }
        deckPos = 2 * playerCount
        button = next(after: button, where: alive) ?? button
        let seats = live
        let sb = seats.count == 2 ? button : next(after: button, where: alive)!
        let bb = next(after: sb, where: alive)!
        post(sb, blinds.small); post(bb, blinds.big)
        currentBet = blinds.big; minRaise = blinds.big
        street = .preflop
        current = bb          // advanceIfRoundDone passes the turn to the first seat after the big blind
        advanceIfRoundDone()
    }

    private mutating func post(_ s: Int, _ amount: Int) {
        let a = min(amount, stacks[s])
        stacks[s] -= a; streetBet[s] += a; contributed[s] += a
    }

    private var roundDone: Bool {
        let actors = (0..<playerCount).filter(canAct)
        if actors.count <= 1 { return actors.allSatisfy { streetBet[$0] >= currentBet || acted[$0] && streetBet[$0] >= currentBet } }
        return actors.allSatisfy { acted[$0] && streetBet[$0] == currentBet }
    }

    /// After an action (or the blinds): award an uncontested pot, move to the next street / showdown, or pass the turn.
    private mutating func advanceIfRoundDone() {
        if live.count == 1 { finishHand(); return }
        guard roundDone else {
            current = next(after: current, where: { canAct($0) && (!acted[$0] || streetBet[$0] < currentBet) }) ?? current
            return
        }
        let actors = (0..<playerCount).filter(canAct)
        if street == .river || actors.count <= 1 {
            while board.count < 5 { board.append(deck[deckPos]); deckPos += 1 }   // run it out
            finishHand(); return
        }
        street = Street(rawValue: street.rawValue + 1)!
        let n = street == .flop ? 3 : 1
        for _ in 0..<n { board.append(deck[deckPos]); deckPos += 1 }
        for s in 0..<playerCount { streetBet[s] = 0; acted[s] = false; actedFull[s] = false; raisesThisStreet[s] = 0 }
        currentBet = 0; minRaise = blinds.big
        current = next(after: button, where: canAct)!
    }

    private mutating func finishHand() {
        street = .done
        let seats = live
        var won = Array(repeating: 0, count: playerCount)
        var bestText = ""
        if seats.count == 1 {
            won[seats[0]] = pot
        } else {
            for s in seats { revealed[s] = true }
            let score = Dictionary(uniqueKeysWithValues: seats.map { ($0, Self.eval7(hole[$0] + board)) })
            // Side pots: slice the contributions at each live seat's all-in level.
            let levels = Array(Set(seats.map { contributed[$0] })).sorted()
            var prev = 0, paid = 0
            var lastWinners: [Int] = []
            for lv in levels {
                let slice = contributed.reduce(0) { $0 + min($1, lv) - min($1, prev) }
                let eligible = seats.filter { contributed[$0] >= lv }
                let top = eligible.map { score[$0]! }.max()!
                let winners = eligible.filter { score[$0] == top }
                share(slice, among: winners, into: &won)
                paid += slice; prev = lv; lastWinners = winners
            }
            if pot > paid { share(pot - paid, among: lastWinners, into: &won) }   // chips from folded seats above every live level
            let overall = seats.map { score[$0]! }.max()!
            bestText = Self.categoryName(overall)
        }
        for s in 0..<playerCount { stacks[s] += won[s] }
        let names = (0..<playerCount).filter { won[$0] > 0 }.map { "SEAT \($0 + 1) WINS \(won[$0])" }
        lastResult = names.joined(separator: ", ") + (bestText.isEmpty ? "" : " · \(bestText.uppercased())")
        let standing = (0..<playerCount).filter(alive)
        if standing.count <= 1 || handNumber >= Self.maxHands {
            isOver = true
            let most = stacks.max()!
            let top = (0..<playerCount).filter { stacks[$0] == most }
            winner = top.count == 1 ? top[0] : nil
            return
        }
        current = next(after: button, where: alive)!      // the next button deals
    }

    /// Split `amount` evenly; odd chips go to the first winners clockwise from the button.
    private func share(_ amount: Int, among winners: [Int], into won: inout [Int]) {
        guard !winners.isEmpty else { return }
        let order = winners.sorted { ($0 - button - 1 + playerCount) % playerCount < ($1 - button - 1 + playerCount) % playerCount }
        let each = amount / winners.count
        var odd = amount - each * winners.count
        for w in order { won[w] += each + (odd > 0 ? 1 : 0); odd -= 1 }
    }

    // MARK: moves

    /// Raise targets offered: min raise, ½ pot, pot, all-in (deduplicated, ascending).
    private func raiseTargets(_ s: Int) -> [Int] {
        let allIn = stacks[s] + streetBet[s]
        guard allIn > currentBet, !actedFull[s] else { return [] }
        // Every other live seat all-in: nobody to raise against.
        guard (0..<playerCount).contains(where: { $0 != s && canAct($0) }) else { return [] }
        let call = currentBet - streetBet[s]
        let potAfterCall = pot + call
        let minTo = currentBet + minRaise
        var t = [minTo, currentBet + potAfterCall / 2, currentBet + potAfterCall].filter { $0 >= minTo && $0 < allIn }
        t = Array(Set(t)).sorted()
        t.append(allIn)
        return t
    }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        if street == .done { return [.deal] }
        let s = current
        var m: [Move] = []
        if streetBet[s] < currentBet { m += [.fold, .call] } else { m.append(.check) }
        m += raiseTargets(s).map { .raise(to: $0) }
        return m
    }

    public mutating func apply(_ move: Move) {
        guard !isOver, legalMoves().contains(move) else { return }
        let s = current
        switch move {
        case .deal: startHand(); return
        case .fold: folded[s] = true
        case .check: break
        case .call: post(s, currentBet - streetBet[s])
        case .raise(let to):
            let size = to - currentBet
            post(s, to - streetBet[s])
            raisesThisHand[s] += 1; raisesThisStreet[s] += 1
            if size >= minRaise {
                minRaise = size
                for j in 0..<playerCount { acted[j] = false; actedFull[j] = false }
            } else {
                for j in 0..<playerCount { acted[j] = false }     // incomplete all-in: others must answer but can't re-raise
            }
            currentBet = to
        }
        acted[s] = true; actedFull[s] = true
        advanceIfRoundDone()
    }

    public func shape(of move: Move) -> MoveShape {
        switch move {
        case .fold: return MoveShape(path: [], text: "fold")
        case .check: return MoveShape(path: [], text: "check")
        case .call: return MoveShape(path: [], text: "call \(min(currentBet - streetBet[current], stacks[current]))")
        case .deal: return MoveShape(path: [], text: "deal")
        case .raise(let to):
            if to == stacks[current] + streetBet[current] { return MoveShape(path: [], text: "all-in \(to)") }
            return MoveShape(path: [], text: currentBet == 0 ? "bet \(to)" : "raise to \(to)")
        }
    }

    // MARK: hand evaluation

    /// Strength of the best 5 of 5-7 cards: category (8 straight flush … 0 high card) << 20, then 5 kicker nibbles.
    static func eval7(_ cards: [Card]) -> Int {
        var counts = [Int](repeating: 0, count: 13)
        var suitMask = [Int](repeating: 0, count: 4)
        var mask = 0
        for c in cards { let r = Int(c % 13); counts[r] += 1; suitMask[Int(c / 13)] |= 1 << r; mask |= 1 << r }
        func straightHigh(_ m: Int) -> Int? {
            let w = (m << 1) | ((m >> 12) & 1)          // bit 0 = ace low
            for hi in stride(from: 12, through: 3, by: -1) where (w >> (hi - 3)) & 0x1F == 0x1F { return hi }
            return nil
        }
        func pack(_ cat: Int, _ ks: [Int]) -> Int {
            var v = cat << 20, shift = 16
            for k in ks.prefix(5) { v |= k << shift; shift -= 4 }
            return v
        }
        func top(_ m: Int, _ n: Int) -> [Int] {
            var out: [Int] = []
            for r in stride(from: 12, through: 0, by: -1) where (m >> r) & 1 == 1 { out.append(r); if out.count == n { break } }
            return out
        }
        for sm in suitMask where sm.nonzeroBitCount >= 5 {
            if let h = straightHigh(sm) { return pack(8, [h]) }
            return pack(5, top(sm, 5))
        }
        var quads = -1, trips: [Int] = [], pairs: [Int] = []
        for r in stride(from: 12, through: 0, by: -1) {
            switch counts[r] { case 4: quads = r; case 3: trips.append(r); case 2: pairs.append(r); default: break }
        }
        if quads >= 0 { return pack(7, [quads] + top(mask & ~(1 << quads), 1)) }
        if let t = trips.first, let p = (Array(trips.dropFirst()) + pairs).max() { return pack(6, [t, p]) }
        if let h = straightHigh(mask) { return pack(4, [h]) }
        if let t = trips.first { return pack(3, [t] + top(mask & ~(1 << t), 2)) }
        if pairs.count >= 2 { return pack(2, [pairs[0], pairs[1]] + top(mask & ~(1 << pairs[0]) & ~(1 << pairs[1]), 1)) }
        if let p = pairs.first { return pack(1, [p] + top(mask & ~(1 << p), 3)) }
        return pack(0, top(mask, 5))
    }

    static func categoryName(_ v: Int) -> String {
        ["high card", "pair", "two pair", "three of a kind", "straight", "flush", "full house", "four of a kind", "straight flush"][v >> 20]
    }

    // MARK: table

    public var layout: BoardLayout {
        var cells: [Cell] = []
        for s in 0..<playerCount { cells += (0..<4).map { Cell($0, s) } }
        cells += (0..<7).map { Cell($0, 6) }
        return BoardLayout(cols: 7, rows: 7, cells: cells)
    }

    public func cellStyle(_ c: Cell) -> CellStyle { .blank }

    static let centre = (x: 6.0, y: 4.2)
    private func seatSpot(_ s: Int) -> (x: Double, y: Double) {
        let a = Double.pi / 2 + 2 * Double.pi * Double(s) / Double(playerCount)
        return (Self.centre.x + 5.2 * cos(a), Self.centre.y + 3.4 * sin(a))
    }

    public func point(_ c: Cell) -> (x: Double, y: Double) {
        if c.row == 6 {
            switch c.col {
            case 0...4: return (Self.centre.x + Double(c.col - 2) * 1.05, Self.centre.y)
            case 5: return (Self.centre.x, Self.centre.y - 1.3)
            default: return (Self.centre.x + 3.2, Self.centre.y)
            }
        }
        let p = seatSpot(c.row)
        switch c.col {
        case 0: return (p.x - 0.55, p.y)
        case 1: return (p.x + 0.55, p.y)
        case 2: return (p.x + 1.6, p.y)
        default: return (p.x + 0.38 * (Self.centre.x - p.x), p.y + 0.38 * (Self.centre.y - p.y))
        }
    }

    public func card(_ c: Cell, viewer: PlayerIndex?) -> String? {
        if c.row == 6 {
            if c.col < board.count { return Self.text(board[c.col]) }
            return c.col == 6 && !isOver ? "??" : nil
        }
        let s = c.row
        guard s < playerCount, c.col < 2, c.col < hole[s].count, inHand[s], !folded[s] else { return nil }
        if viewer == nil || viewer == s || revealed[s] { return Self.text(hole[s][c.col]) }
        return "??"
    }

    public func occupant(_ c: Cell) -> PlayerIndex? {
        guard c.row < playerCount, c.col >= 2, c.col <= 3 else { return nil }
        return stack(c) > 0 ? c.row : nil
    }

    public func stack(_ c: Cell) -> Int {
        if c == Cell(5, 6) { return pot - streetBet.reduce(0, +) }
        guard c.row < playerCount else { return 0 }
        switch c.col { case 2: return stacks[c.row]; case 3: return streetBet[c.row]; default: return 0 }
    }

    public func marker(_ c: Cell) -> String? {
        if c == Cell(5, 6) { return pot > 0 ? "\(pot)" : nil }
        if c.row < playerCount && c.col == 0 && c.row == button && !isOver { return "D" }
        return nil
    }

    public func label(_ c: Cell) -> String? {
        if c == Cell(5, 6) { return "POT" }
        guard c.row < playerCount, c.col == 2 else { return nil }
        let s = c.row
        if !alive(s) && !inHand[s] { return "OUT" }
        if folded[s] { return "FOLD" }
        if inHand[s] && stacks[s] == 0 && street != .done { return "ALL-IN" }
        return nil
    }

    /// Chips owned (stack + chips already in this hand's pot).
    public func score(of player: PlayerIndex) -> Int { stacks[player] + (street == .done ? 0 : contributed[player]) }

    public var statusNote: String? {
        if street == .done, let r = lastResult { return "HAND \(handNumber) · \(r)" }
        let name = ["PRE-FLOP", "FLOP", "TURN", "RIVER", ""][street.rawValue]
        return "HAND \(handNumber)/\(Self.maxHands) · BLINDS \(blinds.small)/\(blinds.big) · \(name) · POT \(pot)"
    }

    /// Chips relative to an even share (zero-sum over the table); ±500 is clearly winning.
    public func evaluate(for player: PlayerIndex) -> Double {
        Double(score(of: player)) - Double((0..<playerCount).map { score(of: $0) }.reduce(0, +)) / Double(playerCount)
    }

    // MARK: AI (sees only its own hole cards, the board, stacks, bets and who raised)

    /// Pre-flop hand strength 0...1 (a quick Chen-style score).
    static func preflopStrength(_ a: Card, _ b: Card) -> Double {
        let hi = Int(max(a % 13, b % 13)), lo = Int(min(a % 13, b % 13))
        if hi == lo { return 0.5 + 0.5 * Double(hi) / 12 }
        var s = Double(hi) / 12 * 0.42 + Double(lo) / 12 * 0.2
        if a / 13 == b / 13 { s += 0.07 }
        let gap = hi - lo - 1
        s += [0.08, 0.05, 0.02, 0.0][min(3, gap)]
        if gap >= 4 { s -= 0.04 }
        return max(0, min(0.49, s))
    }

    /// Monte Carlo equity of `me` against the live opponents, sampling their hole cards and the rest of the board
    /// from the cards `me` can't see. `weighted`: opponents who raised are sampled toward stronger hands.
    func equity<R: RandomNumberGenerator>(iterations: Int, weighted: Bool, using rng: inout R) -> Double {
        let me = current
        let opps = live.filter { $0 != me }
        guard !opps.isEmpty else { return 1 }
        let known = Set(hole[me] + board)
        let unseen = (0..<52).map { Card($0) }.filter { !known.contains($0) }
        var wins = 0.0, total = 0.0
        var pool = unseen
        for _ in 0..<iterations {
            // Partial Fisher-Yates: the first cards of `pool` are this trial's opponent hands, then the board.
            let need = 2 * opps.count + 5 - board.count
            for i in 0..<need { pool.swapAt(i, Int.random(in: i..<pool.count, using: &rng)) }
            var w = 1.0
            if weighted {
                for (k, o) in opps.enumerated() where raisesThisHand[o] > 0 {
                    let st = Self.preflopStrength(pool[2 * k], pool[2 * k + 1])
                    w *= pow(max(0.05, st), 1.2 * Double(min(3, raisesThisHand[o])))
                }
            }
            let fullBoard = board + pool[(2 * opps.count)..<need]
            let mine = Self.eval7(hole[me] + fullBoard)
            var best = 0, ties = 0
            for k in opps.indices {
                let v = Self.eval7([pool[2 * k], pool[2 * k + 1]] + fullBoard)
                if v > best { best = v; ties = 0 }
                if v == best { ties += 1 }
            }
            if mine > best { wins += w } else if mine == best { wins += w / Double(ties + 1) }
            total += w
        }
        return total > 0 ? wins / total : 0
    }

    func decide<R: RandomNumberGenerator>(level: Int, using rng: inout R) -> Int? {
        let moves = legalMoves()
        guard !moves.isEmpty else { return nil }
        if moves.count == 1 { return 0 }
        let me = current
        let toCall = max(0, min(currentBet - streetBet[me], stacks[me]))
        let raises: [Int] = moves.compactMap { if case .raise(let t) = $0 { return t }; return nil }
        func idx(_ m: Move) -> Int { moves.firstIndex(of: m)! }
        let passive = toCall == 0 ? idx(.check) : idx(.call)
        func fold() -> Int { toCall == 0 ? idx(.check) : idx(.fold) }
        /// The offered raise closest to `to` (or a call/check if none).
        func raise(_ to: Int) -> Int {
            guard let t = raises.min(by: { abs($0 - to) < abs($1 - to) }) else { return passive }
            return idx(.raise(to: t))
        }
        let potNow = pot
        let opps = live.filter { $0 != me }.count

        if level <= 0 {
            // Loose and random: rarely folds, raises now and then, sometimes shoves.
            let r = Double.random(in: 0..<1, using: &rng)
            if toCall > 0 && r < 0.12 { return fold() }
            if !raises.isEmpty && r > 0.85 { return idx(.raise(to: raises.randomElement(using: &rng)!)) }
            return passive
        }

        if level == 1 {
            // Hand-strength thresholds: pre-flop chart score, post-flop the made hand (only if it uses a hole card).
            var strength: Double
            if board.isEmpty { strength = Self.preflopStrength(hole[me][0], hole[me][1]) }
            else {
                let mine = Self.eval7(hole[me] + board) >> 20, table = Self.eval7(board) >> 20
                strength = mine > table ? [0.3, 0.6, 0.8, 0.9, 0.92, 0.94, 0.97, 0.99, 1][mine] : 0.2
            }
            if strength >= 0.75 { return raise(currentBet + (potNow + toCall) / 2) }
            if strength >= 0.45 || toCall <= max(blinds.big, stacks[me] / 25) && strength >= 0.3 { return passive }
            return fold()
        }

        let e = equity(iterations: level >= 3 ? 5000 : 2500, weighted: level >= 3, using: &rng)
        let potOdds = toCall == 0 ? 0 : Double(toCall) / Double(potNow + toCall)
        let fair = 1 / Double(opps + 1)
        let reraiseCap = raisesThisStreet[me] >= 2
        // Value: raise strong hands, bigger the stronger; shove the nuts-ish on the river.
        if !reraiseCap && !raises.isEmpty {
            if e >= fair + (1 - fair) * 0.6 {
                if street == .river || e >= 0.92 { return raise(stacks[me] + streetBet[me]) }
                return raise(currentBet + potNow + toCall)
            }
            if e >= fair + (1 - fair) * 0.25 { return raise(currentBet + (potNow + toCall) / 2) }
        }
        if level >= 3 && !reraiseCap && !raises.isEmpty && opps <= 2 {
            let r = Double.random(in: 0..<1, using: &rng)
            // Bluff into a checked pot, semi-bluff a drawing flop.
            if toCall == 0 && street != .preflop && r < 0.14 { return raise(currentBet + potNow / 2) }
            if toCall > 0 && street == .flop && e >= potOdds - 0.06 && e < potOdds && r < 0.2 { return raise(currentBet + minRaise) }
        }
        if toCall == 0 { return passive }
        // Pot odds (with a small margin; big calls relative to the stack need more).
        let margin = (level >= 3 ? 0.02 : 0.04) + 0.08 * Double(toCall) / Double(max(1, stacks[me] + streetBet[me]))
        return e >= potOdds + margin ? passive : fold()
    }

    public func customAI(level: Int) -> Int? {
        var sys = SystemRandomNumberGenerator()
        return decide(level: level, using: &sys)
    }
}
