//
//  ArcadeAnimation.swift
//  GTNW Chess — the Board Games window's move diff: compare what the table showed before a move with what it
//  shows after (plus the MoveShape that was played) and describe the animation as data: how the mover travels
//  (slide, hops, drop, placement, sowing, a shell, a march), which robots are attacked and whether they die, which
//  robots switch sides, and which cards were dealt, played, flipped or swept. Pure value types: the 3D view
//  executes a plan, tests inspect it.
//

import Foundation

/// What the 3D table shows in one cell.
struct ArcadeCellView: Equatable, Sendable {
    var owner: Int
    var rank: Int
    var stack: Int
    var king: Bool
}

/// Everything the renderer draws for one game state (as one viewer sees it).
struct ArcadeSnapshot: Equatable, Sendable {
    var pieces: [Cell: ArcadeCellView] = [:]
    var markers: [Cell: String] = [:]
    var cards: [Cell: String] = [:]
    /// Chip stacks (card tables): count per cell and the owner, if any (a pot has none).
    var chips: [Cell: Int] = [:]
    var chipOwners: [Cell: Int] = [:]
    var labels: [Cell: String] = [:]
    var scores: [Int] = []
    var current = 0
    var status: String?
    var name = ""

    static func of(_ g: AnyBoardGame, viewer: Int?) -> ArcadeSnapshot {
        var s = ArcadeSnapshot()
        for c in g.layout.cells {
            if let card = g.card(c, viewer: viewer) { s.cards[c] = card }
            if let m = g.marker(c) { s.markers[c] = m }
            if let l = g.label(c) { s.labels[c] = l }
            let n = g.stack(c)
            if n > 0 { s.chips[c] = n; if let o = g.occupant(c) { s.chipOwners[c] = o } }
            guard let o = g.occupant(c, viewer: viewer) else { continue }
            if case .slot = g.cellStyle(c) { continue }          // Dots & Boxes edges and boxes aren't robots
            if g.cellStyle(c) == .box { continue }
            s.pieces[c] = ArcadeCellView(owner: o, rank: g.rank(c), stack: max(1, g.stack(c)), king: g.marker(c) == "K")
        }
        s.scores = (0..<g.playerCount).map { g.score(of: $0) }
        s.current = g.current
        s.status = g.statusNote
        s.name = g.name
        return s
    }
}

struct ArcadeAnimPlan: Equatable, Sendable {
    enum Motion: Equatable, Sendable {
        case none
        /// Walk along the path (one robot from a squad for stacked cells).
        case slide([Cell])
        /// Jump along the path: every segment an arc (checkers jumps, Chinese-checkers hops).
        case hops([Cell])
        /// Fall down a column into `to` (Connect Four).
        case drop(column: Int, to: Cell)
        /// Beam/land onto an empty cell (Go, Gomoku, Hex, Reversi, Morris placement).
        case place(Cell)
        /// Mancala: seeds leave `from` one per slot, in order.
        case sow(from: Cell, slots: [Cell], capture: Bool)
        /// Battleship: a shell from `firer`'s fleet to the target.
        case shell(firer: Int, target: Cell, hit: Bool)
        /// Conquest: one more army joins a sector.
        case reinforce(Cell)
        /// Conquest: armies march from one sector to another (fortify, or moving into a conquered sector).
        case march(from: Cell, to: Cell)
        /// Dots & Boxes: an edge lights up (and maybe boxes fill).
        case claim(Cell, boxes: [Cell])
    }

    /// One fight: the robot at `attacker` (after any earlier motion) against the one at `victim`.
    struct Fight: Equatable, Sendable {
        var attacker: Cell
        var attackerOwner: Int
        var attackerRank: Int
        var victim: Cell
        var victimOwner: Int
        var victimRank: Int
        /// The victim is destroyed (else it survives, e.g. a Conquest army that only lost a unit).
        var kills: Bool
        /// The victim then switches to the attacker's side (Reversi).
        var converts: Bool = false
        /// For hop paths: the fight happens before this hop (index into the path's segments).
        var beforeHop: Int?
    }

    enum Battle: Equatable, Sendable {
        case none
        /// One full BattleStage battle.
        case full
        /// One full battle, then quick strikes for the rest.
        case condensed
        /// Quick strikes only (routine dice exchanges).
        case quick
    }

    var motion: Motion = .none
    var fights: [Fight] = []
    var battle: Battle = .none
    /// Cells whose robot switches sides without a fight (Reversi with battles off, all flips after the first).
    var flips: [Cell] = []

    /// Seconds the plan needs at 1× (an estimate for the input-lock watchdog and tests; battles add their own).
    var travelTime: Double {
        switch motion {
        case .none: return 0
        case .slide(let p): return 0.25 + 0.12 * Double(max(0, p.count - 1))
        case .hops(let p): return 0.35 * Double(max(1, p.count - 1))
        case .drop: return 0.45
        case .place: return 0.35
        case .sow(_, let slots, _): return 0.2 + 0.11 * Double(slots.count)
        case .shell: return 0.9
        case .reinforce: return 0.3
        case .march: return 0.5
        case .claim: return 0.3
        }
    }

    /// The fights that run as a full battle (index 0 for full/condensed), the rest are quick strikes.
    var fullFightCount: Int { battle == .full || battle == .condensed ? min(1, fights.count) : 0 }

    // MARK: - Diff

    /// Builds the plan for one move from `before` to `after`. `distance` measures table distance between cells.
    static func make(kind: BoardGameKind?, before: ArcadeSnapshot, after: ArcadeSnapshot, shape: MoveShape?, seat: Int,
                     distance: (Cell, Cell) -> Double) -> ArcadeAnimPlan {
        var plan = ArcadeAnimPlan()
        guard let shape else { return plan }
        let path = shape.path
        let k = kind?.rawValue ?? ""

        if k == "mancala", let from = path.first {
            plan.motion = .sow(from: from, slots: mancalaSlots(from: from, seeds: Int(before.markers[from] ?? "") ?? 0, seat: seat),
                               capture: shape.isCapture)
            return plan
        }
        if k == "battleship", let t = path.first {
            plan.motion = .shell(firer: seat, target: t, hit: after.markers[t] == "X")
            return plan
        }
        if k == "dotsAndBoxes", let c = path.first {
            let boxes = after.scores.indices.contains(seat) && before.scores.indices.contains(seat) && after.scores[seat] > before.scores[seat]
            plan.motion = .claim(c, boxes: boxes ? [] : [])
            return plan
        }
        if k == "conquest" { return conquest(before: before, after: after, path: path, seat: seat) }

        if path.count == 1 {
            let c = path[0]
            let was = before.pieces[c], now = after.pieces[c]
            if let was, now == nil {
                // A removal (Nine Men's Morris mill): the nearest robot of the remover attacks.
                if let a = nearest(to: c, owner: seat, in: after, distance: distance) {
                    plan.fights = [Fight(attacker: a, attackerOwner: seat, attackerRank: after.pieces[a]?.rank ?? 0,
                                         victim: c, victimOwner: was.owner, victimRank: was.rank, kills: true)]
                    plan.battle = .full
                }
                return plan
            }
            guard was == nil, let now else { return plan }
            plan.motion = k == "connectFour" ? .drop(column: c.col, to: c) : .place(c)
            // Captures: robots that vanished (Go groups). Flips: robots that switched sides (Reversi).
            let gone = before.pieces.filter { cell, v in v.owner != now.owner && after.pieces[cell] == nil }.map(\.key)
                .sorted { distance(c, $0) < distance(c, $1) }
            let turned = before.pieces.filter { cell, v in v.owner != now.owner && after.pieces[cell]?.owner == now.owner }.map(\.key)
                .sorted { distance(c, $0) < distance(c, $1) }
            for v in gone {
                plan.fights.append(Fight(attacker: c, attackerOwner: now.owner, attackerRank: now.rank, victim: v,
                                         victimOwner: before.pieces[v]!.owner, victimRank: before.pieces[v]!.rank, kills: true))
            }
            for v in turned {
                plan.fights.append(Fight(attacker: c, attackerOwner: now.owner, attackerRank: now.rank, victim: v,
                                         victimOwner: before.pieces[v]!.owner, victimRank: before.pieces[v]!.rank, kills: true, converts: true))
            }
            plan.flips = turned
            plan.battle = plan.fights.isEmpty ? .none : (plan.fights.count == 1 ? .full : .condensed)
            return plan
        }

        guard path.count >= 2, let moverView = before.pieces[path[0]] else { return plan }
        let hopping = zip(path, path.dropFirst()).contains { distance($0, $1) > 1.5 }
        plan.motion = hopping ? .hops(path) : .slide(path)
        // Victims: a robot jumped over (the cell between two hop ends), or one standing on a landing cell.
        for (i, (a, b)) in zip(path, path.dropFirst()).enumerated() {
            var victim: Cell?
            if hopping {
                let mid = Cell((a.col + b.col) / 2, (a.row + b.row) / 2)
                if (a.col + b.col) % 2 == 0, (a.row + b.row) % 2 == 0, let v = before.pieces[mid], v.owner != moverView.owner, after.pieces[mid] == nil {
                    victim = mid
                }
            }
            if victim == nil, let v = before.pieces[b], v.owner != moverView.owner { victim = b }
            if let vc = victim, let v = before.pieces[vc] {
                plan.fights.append(Fight(attacker: a, attackerOwner: moverView.owner, attackerRank: moverView.rank, victim: vc,
                                         victimOwner: v.owner, victimRank: v.rank, kills: true, beforeHop: i))
            }
        }
        plan.battle = plan.fights.isEmpty ? .none : (plan.fights.count == 1 ? .full : .condensed)
        return plan
    }

    /// Conquest: reinforce, fortify, or a dice battle. Full battle only when the sector falls; otherwise each lost
    /// army is a quick strike (attacker losses strike back), so a long attack phase stays brisk.
    static func conquest(before: ArcadeSnapshot, after: ArcadeSnapshot, path: [Cell], seat: Int) -> ArcadeAnimPlan {
        var plan = ArcadeAnimPlan()
        if path.count == 1 { plan.motion = .reinforce(path[0]); return plan }
        guard path.count == 2, let f0 = before.pieces[path[0]], let t0 = before.pieces[path[1]] else { return plan }
        let f = path[0], t = path[1]
        guard t0.owner != f0.owner else { plan.motion = .march(from: f, to: t); return plan }
        let t1 = after.pieces[t], f1 = after.pieces[f]
        let conquered = t1?.owner == f0.owner
        let moveIn = conquered ? (t1?.stack ?? 0) : 0
        let defLost = conquered ? t0.stack : t0.stack - (t1?.stack ?? 0)
        let attLost = max(0, f0.stack - (f1?.stack ?? 0) - moveIn)
        for i in 0..<max(defLost, attLost) {
            if i < defLost {
                let last = conquered && i == defLost - 1
                plan.fights.append(Fight(attacker: f, attackerOwner: f0.owner, attackerRank: f0.rank, victim: t, victimOwner: t0.owner,
                                         victimRank: t0.rank, kills: last))
            }
            if i < attLost {
                plan.fights.append(Fight(attacker: t, attackerOwner: t0.owner, attackerRank: t0.rank, victim: f, victimOwner: f0.owner,
                                         victimRank: f0.rank, kills: false))
            }
        }
        if conquered {
            // The killing blow is the full battle: put it first, then the march in.
            if let i = plan.fights.firstIndex(where: \.kills) { plan.fights.insert(plan.fights.remove(at: i), at: 0) }
            plan.battle = .condensed
            plan.motion = .march(from: f, to: t)
        } else {
            plan.battle = plan.fights.isEmpty ? .none : .quick
        }
        return plan
    }

    /// Mancala sowing order: one seed per slot counter-clockwise, skipping the opponent's store.
    static func mancalaSlots(from: Cell, seeds: Int, seat: Int) -> [Cell] {
        guard let start = Mancala.slotOf[from], seeds > 0 else { return [] }
        let skip = Mancala.store(1 - seat)
        var out: [Cell] = [], pos = start, n = seeds
        while n > 0 {
            pos = (pos + 1) % 14
            if pos == skip { continue }
            out.append(Mancala.cells[pos]); n -= 1
        }
        return out
    }

    static func nearest(to c: Cell, owner: Int, in s: ArcadeSnapshot, distance: (Cell, Cell) -> Double) -> Cell? {
        s.pieces.filter { $0.value.owner == owner && $0.key != c }.map(\.key).min { distance(c, $0) < distance(c, $1) }
    }
}

// MARK: - Cards

/// The card table's diff: generic for any game whose cells carry `card(_:viewer:)`.
struct ArcadeCardPlan: Equatable, Sendable {
    struct Move: Equatable, Sendable { var card: String; var from: Cell; var to: Cell }
    /// Cards that travelled between cells (played from a hand to the table, picked up).
    var moved: [Move] = []
    /// New cards (dealt from the deck). Face-up ones flip on arrival.
    var dealt: [Cell] = []
    /// Cards turned over where they lie ("??" → a face, or back).
    var flipped: [Cell] = []
    /// Cards that left the table (a trick swept, a hand cleared) and where they were.
    var swept: [(cell: Cell, card: String)] = []
    /// The seat the swept cards go to (its score went up), else nil (back to the deck).
    var sweepTo: Int?
    /// Seats that cheer (score went up) and slump (bust), and cells where something explodes (Q♠ in Hearts, a bust).
    var cheer: [Int] = []
    var slump: [Int] = []
    var explode: [Cell] = []

    static func == (a: ArcadeCardPlan, b: ArcadeCardPlan) -> Bool {
        a.moved == b.moved && a.dealt == b.dealt && a.flipped == b.flipped && a.sweepTo == b.sweepTo && a.cheer == b.cheer
            && a.slump == b.slump && a.explode == b.explode && a.swept.map(\.cell) == b.swept.map(\.cell) && a.swept.map(\.card) == b.swept.map(\.card)
    }

    var isEmpty: Bool { moved.isEmpty && dealt.isEmpty && flipped.isEmpty && swept.isEmpty && cheer.isEmpty && slump.isEmpty }

    static func make(before: ArcadeSnapshot, after: ArcadeSnapshot, mover: Int) -> ArcadeCardPlan {
        var p = ArcadeCardPlan()
        var gone = before.cards.filter { after.cards[$0.key] == nil }
        let appeared = after.cards.filter { before.cards[$0.key] == nil }.sorted { ($0.key.row, $0.key.col) < ($1.key.row, $1.key.col) }
        for (c, face) in before.cards where after.cards[c] != nil && after.cards[c] != face {
            if face == "??" || after.cards[c] == "??" { p.flipped.append(c) } else {
                // Replaced in place: the old card left, a new one came.
                gone[c] = face; p.dealt.append(c)
            }
        }
        for (c, face) in appeared {
            // Same face seen leaving somewhere else: it travelled. Face-down cards can't be matched, so they deal.
            if face != "??", let src = gone.first(where: { $0.value == face })?.key {
                p.moved.append(Move(card: face, from: src, to: c))
                gone[src] = nil
            } else if face == "??", let src = gone.first(where: { $0.value == "??" })?.key {
                p.moved.append(Move(card: face, from: src, to: c))
                gone[src] = nil
            } else {
                p.dealt.append(c)
            }
        }
        p.swept = gone.sorted { ($0.key.row, $0.key.col) < ($1.key.row, $1.key.col) }.map { ($0.key, $0.value) }
        let gained = after.scores.indices.filter { before.scores.indices.contains($0) && after.scores[$0] > before.scores[$0] }
        p.cheer = gained
        if !p.swept.isEmpty { p.sweepTo = gained.first }
        let status = (after.status ?? "").uppercased()
        if status.contains("BUST"), !(before.status ?? "").uppercased().contains("BUST") {
            p.slump = [mover]
            if let c = after.cards.keys.sorted(by: { ($0.row, $0.col) < ($1.row, $1.col) }).last { p.explode.append(c) }
        }
        if after.name.lowercased().contains("heart") {
            for m in p.moved where m.card == "Q♠" { p.explode.append(m.to) }
            for c in p.dealt where after.cards[c] == "Q♠" { p.explode.append(c) }
        }
        return p
    }
}
