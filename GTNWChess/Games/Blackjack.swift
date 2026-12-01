//
//  Blackjack.swift
//  GTNW Chess — Blackjack on the BoardGame core. Seat 0 is the player, seat 1 the house (dealer).
//  6-deck shoe (reshuffled at the cut card), dealer stands on soft 17 and peeks for blackjack, blackjack pays 3:2,
//  double on any two cards (also after a split), split once (split aces take one card each), no insurance or
//  surrender. The player starts with 1000 chips and bets 10/25/50/100 per hand; the match is 10 hands, or ends
//  when the player can't cover the 10 minimum. Above 1000 at the end wins, below loses, exactly 1000 is a push.
//
//  Turns: seat 0 bets (which deals), then hits/stands/doubles/splits; seat 1 then plays its one forced move per
//  card (hit below 17, else stand) and the hand settles. Cards stay on the table until the next bet.
//
//  Cells: row 0 the dealer's cards (cols 0-11) and the shoe (13,0); rows 2 and 3 the player's hand(s) with each
//  hand's bet at (13,2)/(13,3); the bank at (13,4).
//

import Foundation

public enum BlackjackMove: Hashable, Sendable {
    case bet(Int), hit, stand, double, split
}

public struct Blackjack: HeuristicGame {
    public typealias Move = BlackjackMove
    /// Card 0...51: rank = c % 13 (0 = A, 1 = 2 … 9 = 10, 10 J, 11 Q, 12 K), suit = c / 13.
    public typealias Card = UInt8

    public static let decks = 6
    public static let hands = 10
    public static let startChips = 1000
    public static let bets = [10, 25, 50, 100]
    static let cutCard = 78          // reshuffle before a hand when fewer cards than this are left
    static let slots = 12

    enum Phase: Sendable { case betting, player, dealer }

    private var rng: SeededRNG
    private var shoe: [Card] = []
    private var pos = 0
    public private(set) var chips = Blackjack.startChips
    /// Player hands (2 after a split), their bets, which hand is being played.
    private(set) var hand: [[Card]] = []
    private(set) var bet: [Int] = []
    private var doubled: [Bool] = []
    private var active = 0
    private(set) var dealer: [Card] = []
    private var holeShown = false
    private var phase = Phase.betting
    public private(set) var handsPlayed = 0
    /// Hi-Lo running count of every card seen face up since the last shuffle (public information).
    public private(set) var runningCount = 0
    /// Last settled hand, for the status line ("WIN +25").
    private var lastResult: String?
    /// Cards forced to the top of the first shoe (tests).
    private var rigged: [Card] = []

    public private(set) var current: PlayerIndex = 0
    public private(set) var isOver = false
    public private(set) var winner: PlayerIndex?

    public var name: String { "Blackjack" }
    public var playerCount: Int { 2 }
    public var seatNames: [String] { ["Player", "House"] }
    public var pieceStyle: PieceStyle { .flat }

    public init(seed: UInt64) { self.init(seed: seed, rigged: []) }

    /// Test setup: `rigged` cards are dealt first (in deal order: player, dealer up, player, dealer hole, then hits).
    init(seed: UInt64, rigged: [Card], chips: Int = Blackjack.startChips, count: Int = 0) {
        rng = SeededRNG(seed: seed)
        self.rigged = rigged
        self.chips = chips
        shuffle()
        runningCount = count
    }

    private mutating func shuffle() {
        var s = (0..<(52 * Self.decks)).map { Card($0 % 52) }
        s.shuffle(using: &rng)
        if !rigged.isEmpty {
            for (i, c) in rigged.enumerated() {
                if let j = s[i...].firstIndex(of: c) { s.swapAt(i, j) }
            }
            rigged = []
        }
        shoe = s; pos = 0; runningCount = 0
    }

    // MARK: card maths

    static func value(_ c: Card) -> Int { min(10, Int(c % 13) + 1) }
    static func hilo(_ c: Card) -> Int { let v = value(c); return v <= 6 && v >= 2 ? 1 : (v == 10 || v == 1 ? -1 : 0) }
    /// Best total and whether an ace is still counted as 11.
    static func total(_ cards: [Card]) -> (total: Int, soft: Bool) {
        var t = 0, aces = 0
        for c in cards { let v = value(c); t += v; if v == 1 { aces += 1 } }
        if aces > 0 && t + 10 <= 21 { return (t + 10, true) }
        return (t, false)
    }
    static func isBlackjack(_ cards: [Card]) -> Bool { cards.count == 2 && total(cards).total == 21 }
    static func text(_ c: Card) -> String {
        ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"][Int(c % 13)] + ["♠", "♥", "♦", "♣"][Int(c / 13)]
    }

    private mutating func draw(faceUp: Bool = true) -> Card {
        let c = shoe[pos]; pos += 1
        if faceUp { runningCount += Self.hilo(c) }
        return c
    }

    var decksLeft: Double { max(0.5, Double(shoe.count - pos) / 52) }
    public var trueCount: Double { Double(runningCount) / decksLeft }

    // MARK: rules

    private var canDouble: Bool { hand[active].count == 2 && chips >= bet[active] && !(hand.count == 2 && Self.value(hand[active][0]) == 1) }
    private var canSplit: Bool {
        hand.count == 1 && hand[0].count == 2 && Self.value(hand[0][0]) == Self.value(hand[0][1]) && chips >= bet[0]
    }

    public func legalMoves() -> [Move] {
        guard !isOver else { return [] }
        switch phase {
        case .betting: return Self.bets.filter { $0 <= chips }.map { .bet($0) }
        case .player:
            var m: [Move] = [.hit, .stand]
            if canDouble { m.append(.double) }
            if canSplit { m.append(.split) }
            return m
        case .dealer: return [Self.total(dealer).total < 17 ? .hit : .stand]
        }
    }

    public mutating func apply(_ move: Move) {
        guard !isOver, legalMoves().contains(move) else { return }
        switch (phase, move) {
        case (.betting, .bet(let b)): deal(b)
        case (.player, .hit):
            hand[active].append(draw())
            if Self.total(hand[active]).total >= 21 { nextHand() }
        case (.player, .stand): nextHand()
        case (.player, .double):
            chips -= bet[active]; bet[active] *= 2; doubled[active] = true
            hand[active].append(draw())
            nextHand()
        case (.player, .split):
            chips -= bet[0]
            let second = hand[0].removeLast()
            hand = [hand[0], [second]]; bet = [bet[0], bet[0]]; doubled = [false, false]
            hand[0].append(draw()); hand[1].append(draw())
            if Self.value(hand[0][0]) == 1 { active = 1; nextHand() }    // split aces: one card each, done
            else if Self.total(hand[0]).total == 21 { nextHand() }
        case (.dealer, .hit): dealer.append(draw())
        case (.dealer, .stand): settle()
        default: break
        }
    }

    private mutating func deal(_ b: Int) {
        if shoe.count - pos < Self.cutCard { shuffle() }
        chips -= b
        hand = [[]]; bet = [b]; doubled = [false]; active = 0; dealer = []; holeShown = false; lastResult = nil
        hand[0].append(draw()); dealer.append(draw()); hand[0].append(draw()); dealer.append(draw(faceUp: false))
        // Dealer peeks under an ace or ten; a natural on either side ends the hand at once.
        if Self.isBlackjack(dealer) || Self.isBlackjack(hand[0]) { settle(); return }
        phase = .player; current = 0
    }

    /// The active hand is finished: play the split hand, then the dealer (skipped if every hand busted).
    private mutating func nextHand() {
        if active + 1 < hand.count {
            active += 1
            if Self.total(hand[active]).total == 21 { nextHand() }
            return
        }
        if hand.allSatisfy({ Self.total($0).total > 21 }) { settle(); return }
        phase = .dealer; current = 1
        revealHole()
    }

    private mutating func revealHole() {
        guard !holeShown, dealer.count > 1 else { return }
        holeShown = true; runningCount += Self.hilo(dealer[1])
    }

    private mutating func settle() {
        revealHole()
        let d = Self.total(dealer).total, dealerBJ = Self.isBlackjack(dealer)
        var net = 0
        for (k, h) in hand.enumerated() {
            let p = Self.total(h).total, b = bet[k]
            let natural = hand.count == 1 && Self.isBlackjack(h)
            var back = 0
            if natural && dealerBJ { back = b }
            else if natural { back = b + b * 3 / 2 }
            else if dealerBJ || p > 21 { back = 0 }
            else if d > 21 || p > d { back = 2 * b }
            else if p == d { back = b }
            chips += back; net += back - b
        }
        lastResult = net > 0 ? "WIN +\(net)" : (net < 0 ? "LOSE \(net)" : "PUSH")
        if hand.count == 1 && Self.isBlackjack(hand[0]) && !dealerBJ { lastResult = "BLACKJACK +\(net)" }
        handsPlayed += 1
        phase = .betting; current = 0; active = 0
        if handsPlayed >= Self.hands || chips < Self.bets[0] {
            isOver = true
            winner = chips > Self.startChips ? 0 : (chips < Self.startChips ? 1 : nil)
        }
    }

    public func shape(of move: Move) -> MoveShape {
        switch move {
        case .bet(let b): return MoveShape(path: [], text: "bet \(b)")
        case .hit: return MoveShape(path: [], text: "hit")
        case .stand: return MoveShape(path: [], text: "stand")
        case .double: return MoveShape(path: [], text: "double")
        case .split: return MoveShape(path: [], text: "split")
        }
    }

    // MARK: table

    public var layout: BoardLayout {
        var cells = (0..<Self.slots).map { Cell($0, 0) } + [Cell(13, 0)]
        for r in 2...3 { cells += (0..<Self.slots).map { Cell($0, r) } + [Cell(13, r)] }
        cells.append(Cell(13, 4))
        return BoardLayout(cols: 14, rows: 5, cells: cells)
    }

    public func cellStyle(_ c: Cell) -> CellStyle { .blank }

    /// Card slots shift right a little per card so a hand reads as a fan; rows sit 1.4 apart (card height).
    public func point(_ c: Cell) -> (x: Double, y: Double) {
        (Double(c.col) * (c.col < Self.slots ? 0.8 : 1), Double(c.row) * 1.4)
    }

    public func card(_ c: Cell, viewer: PlayerIndex?) -> String? {
        if c == Cell(13, 0) { return pos < shoe.count ? "??" : nil }
        guard c.col < Self.slots else { return nil }
        if c.row == 0 {
            guard c.col < dealer.count else { return nil }
            if c.col == 1 && !holeShown && viewer != nil { return "??" }
            return Self.text(dealer[c.col])
        }
        let k = c.row - 2
        guard k >= 0, k < hand.count, c.col < hand[k].count else { return nil }
        return Self.text(hand[k][c.col])
    }

    /// Chips: the bets and the bank belong to the player.
    public func occupant(_ c: Cell) -> PlayerIndex? { stack(c) > 0 ? 0 : nil }

    public func stack(_ c: Cell) -> Int {
        switch c {
        case Cell(13, 2): return phase != .betting && bet.count > 0 ? bet[0] : 0
        case Cell(13, 3): return phase != .betting && bet.count > 1 ? bet[1] : 0
        case Cell(13, 4): return chips
        default: return 0
        }
    }

    public func marker(_ c: Cell) -> String? {
        switch c {
        case Cell(13, 0): return "\(shoe.count - pos)"
        case Cell(13, 2), Cell(13, 3):
            let k = c.row - 2
            guard k < hand.count, !hand[k].isEmpty else { return nil }
            return (k == active && phase == .player && hand.count > 1 ? "▶ " : "") + "\(Self.total(hand[k]).total)"
        default: return nil
        }
    }

    public func label(_ c: Cell) -> String? {
        switch c {
        case Cell(13, 0): return "SHOE"
        case Cell(13, 2): return "BET"
        case Cell(13, 3): return hand.count > 1 ? "SPLIT" : nil
        case Cell(13, 4): return "BANK"
        default: return nil
        }
    }

    /// Player: bankroll (bank + chips on the table). House: its winnings against the player.
    public func score(of player: PlayerIndex) -> Int {
        let roll = chips + (phase == .betting ? 0 : bet.reduce(0, +))
        return player == 0 ? roll : Self.startChips - roll
    }

    public var statusNote: String? {
        var s = "HAND \(min(handsPlayed + (phase == .betting ? 1 : 0), Self.hands))/\(Self.hands)"
        if isOver { s = "MATCH OVER" }
        if !dealer.isEmpty {
            let you = hand.map { "\(Self.total($0).total)" }.joined(separator: "·")
            let d = holeShown ? "\(Self.total(dealer).total)" : "\(Self.total([dealer[0]]).total)+?"
            s += " · YOU \(you) · DEALER \(d)"
        }
        if phase == .betting, let r = lastResult { s += " · \(r)" }
        return s
    }

    /// Player's chips over the 1000 start (bets on the table included); ±200 is clearly winning.
    public func evaluate(for player: PlayerIndex) -> Double {
        let lead = Double(score(of: 0) - Self.startChips)
        return player == 0 ? lead : -lead
    }

    // MARK: AI

    /// Basic strategy (6 decks, S17, DAS, no surrender) for the active hand against the dealer's upcard.
    func basic(up: Int) -> Move {
        let h = hand[active], (t, soft) = Self.total(h)
        let legal = legalMoves()
        let dbl = legal.contains(.double)
        // up: 2...10, 11 = ace
        if legal.contains(.split) {
            let v = Self.value(h[0])
            let split: Bool
            switch v {
            case 1, 8: split = true
            case 2, 3, 7: split = up <= 7
            case 4: split = up == 5 || up == 6
            case 6: split = up <= 6
            case 9: split = up <= 9 && up != 7
            default: split = false
            }
            if split { return .split }
        }
        if soft {
            switch t {
            case 13, 14: return dbl && (5...6).contains(up) ? .double : .hit
            case 15, 16: return dbl && (4...6).contains(up) ? .double : .hit
            case 17: return dbl && (3...6).contains(up) ? .double : .hit
            case 18:
                if (3...6).contains(up) { return dbl ? .double : .stand }
                return up >= 9 ? .hit : .stand
            default: return t >= 19 ? .stand : .hit
            }
        }
        switch t {
        case ...8: return .hit
        case 9: return dbl && (3...6).contains(up) ? .double : .hit
        case 10: return dbl && up <= 9 ? .double : .hit
        case 11: return dbl && up <= 10 ? .double : .hit
        case 12: return (4...6).contains(up) ? .stand : .hit
        case 13...16: return up <= 6 ? .stand : .hit
        default: return .stand
        }
    }

    /// The decision, from what seat 0 can see (its hands, the upcard, the count). `rng` only for level 0's whims.
    func decide<R: RandomNumberGenerator>(level: Int, using rng: inout R) -> Int? {
        let moves = legalMoves()
        guard !moves.isEmpty else { return nil }
        if current == 1 || moves.count == 1 { return 0 }     // the house plays its fixed rule
        func pick(_ m: Move) -> Int { moves.firstIndex(of: m) ?? moves.firstIndex(of: .hit) ?? 0 }
        if phase == .betting {
            switch level {
            case ...0: return Int.random(in: 0..<moves.count, using: &rng)
            case 1, 2: return pick(.bet(min(25, chips) >= 25 ? 25 : 10))
            default:
                // Bet the count: 10 at a neutral or negative shoe, ramping to 100 at true +4.
                let tc = trueCount.rounded(.down)
                let want = tc >= 4 ? 100 : tc >= 3 ? 50 : tc >= 2 ? 25 : 10
                let ok = Self.bets.filter { $0 <= min(want, chips) }
                return pick(.bet(ok.last ?? 10))
            }
        }
        let (t, _) = Self.total(hand[active])
        let upV = Self.value(dealer[0]), up = upV == 1 ? 11 : upV
        switch level {
        case ...0:
            // Random but sensible: always hit a total that can't bust, never hit a hard 17+, otherwise a coin flip.
            if t <= 11 { return moves.contains(.double) && t >= 10 && Bool.random(using: &rng) ? pick(.double) : pick(.hit) }
            if t >= 17 { return pick(.stand) }
            return Bool.random(using: &rng) ? pick(.hit) : pick(.stand)
        case 1: return pick(t < 17 ? .hit : .stand)
        default:
            var m = basic(up: up)
            if level >= 3 {
                // A few Hi-Lo index plays (the "Illustrious" big ones that apply without insurance).
                let tc = trueCount
                let (tt, soft) = Self.total(hand[active])
                if !soft && tt == 16 && up == 10 && tc >= 0 { m = .stand }
                if !soft && tt == 15 && up == 10 && tc >= 4 { m = .stand }
                if !soft && tt == 12 && up == 3 && tc >= 2 { m = .stand }
                if !soft && tt == 12 && up == 2 && tc >= 3 { m = .stand }
                if !soft && tt == 10 && up == 10 && tc >= 4 && moves.contains(.double) { m = .double }
                if !soft && tt == 11 && up == 11 && tc >= 1 && moves.contains(.double) { m = .double }
            }
            return pick(m)
        }
    }

    public func customAI(level: Int) -> Int? {
        var sys = SystemRandomNumberGenerator()
        return decide(level: level, using: &sys)
    }
}
