//
//  ArcadeBoardMotion.swift
//  GTNW Chess — executes an ArcadeAnimPlan on the 3D table: slides, hops (every hop of a multi-jump), drops,
//  placements, Mancala sowing, backgammon squads, Conquest reinforcements and marches, Battleship shells (a splash
//  on a miss; an explosion and a burning hull on a hit), Reversi robots switching sides, and the capture battles
//  through BattleStage: the first fight of a move is a full battle, the next few are quick strikes and anything
//  beyond that resolves in one quick volley, so a move never takes minutes. Input stays locked (ArcadeController.
//  animating) until it all lands; a click, Space or Esc skips to the end.
//

@preconcurrency import SceneKit
import AppKit

extension ArcadeBoardView.Coordinator {
    typealias Step = (@escaping () -> Void) -> Void

    /// Fights beyond this many (after the first full battle) resolve together in one volley.
    static let sequentialFights = 4

    // MARK: - Plumbing

    /// Runs `f` after `t` seconds on the main thread, unless the animation was skipped or replaced.
    func later(_ t: Double, _ f: @escaping () -> Void) {
        let gen = animGen
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, t)) { [weak self] in
            guard let self, self.animGen == gen else { return }
            f()
        }
    }

    func chain(_ steps: ArraySlice<Step>, done: @escaping () -> Void) {
        let gen = animGen
        guard let first = steps.first else { done(); return }
        first { [weak self] in
            guard let self, self.animGen == gen else { return }
            self.chain(steps.dropFirst(), done: done)
        }
    }

    /// Runs an action and continues on the main thread when it ends.
    func act(_ n: SCNNode, _ a: SCNAction, then: @escaping () -> Void) {
        let gen = animGen
        n.runAction(a, forKey: "anim") { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.animGen == gen else { return }
                then()
            }
        }
    }

    var speedK: Double { 1 / max(0.1, prefs.speed) }

    var robotsEnabled: Bool { !cardMode && ![BoardGameKind.battleship, .mancala, .dotsAndBoxes].contains(controller.kind) }

    // MARK: - Entry points

    func animate(from before: ArcadeSnapshot, to after: ArcadeSnapshot, game g: AnyBoardGame) {
        animGen += 1
        running = true
        updateRendering()
        markNode.childNodes.forEach { $0.removeFromParentNode() }
        if cardMode {
            let cp = ArcadeCardPlan.make(before: before, after: after, mover: before.current)
            animateCards(cp, after: after, speed: prefs.speed) { [weak self] in self?.finish() }
            return
        }
        let plan = ArcadeAnimPlan.make(kind: controller.kind, before: before, after: after, shape: controller.lastMove,
                                       seat: before.current, distance: { [unowned self] in self.distance($0, $1) })
        let steps = self.steps(plan, before: before, after: after, salt: g.history.count * 7)
        if plan.fights.isEmpty, plan.motion != .none { SoundPlayer.shared.play(.move) }
        chain(steps[...]) { [weak self] in self?.finish() }
    }

    /// Animation done: the table snaps to the real state and input unlocks.
    func finish() {
        animGen += 1
        running = false
        transientCards.forEach { $0.removeFromParentNode() }
        transientCards = []
        let g = controller.game
        show(ArcadeSnapshot.of(g, viewer: controller.viewer), g)
        buildMarks()
        updateRendering()
        controller.animationFinished()
    }

    /// Stops a running animation without unlocking (the caller resyncs).
    func abort() {
        guard running else { return }
        animGen += 1
        stage.skip()
        running = false
        transientCards.forEach { $0.removeFromParentNode() }
        transientCards = []
        updateRendering()
    }

    /// Skip to the end (click / Space / Esc / the controller's skip).
    func skip() {
        if running || stage.isActive {
            animGen += 1
            stage.skip()
            finish()
        } else if controller.animating {
            controller.animationFinished()
        }
    }

    // MARK: - Plan → steps

    func steps(_ plan: ArcadeAnimPlan, before: ArcadeSnapshot, after: ArcadeSnapshot, salt: Int) -> [Step] {
        var steps: [Step] = []
        let k = speedK
        switch plan.motion {
        case .slide(let path), .hops(let path):
            guard robotsEnabled, let view = before.pieces[path[0]] else { break }
            var hopping = false
            if case .hops = plan.motion { hopping = true }
            var trav: SCNNode?
            steps.append { [unowned self] next in trav = self.traveller(path[0], view: view, after: after); next() }
            var fightIndex = 0
            for i in 0..<(path.count - 1) {
                let b = path[i + 1]
                var landed = false
                for f in plan.fights where f.beforeHop == i {
                    let full = plan.battle != .quick && fightIndex < plan.fullFightCount
                    let toLanding = f.victim == b
                    landed = landed || toLanding
                    steps.append { [unowned self] next in
                        guard let t = trav else { next(); return }
                        self.runFight(f, full: full, attacker: t, returnHome: !toLanding, after: after, salt: salt + fightIndex, done: next)
                    }
                    fightIndex += 1
                }
                if !landed {
                    steps.append { [unowned self] next in
                        guard let t = trav else { next(); return }
                        let dest = self.slot(b, after: after, joining: true)
                        self.act(t, self.travel(t, to: dest, hop: hopping, k: k)) {
                            if hopping { self.dust(at: dest) }
                            next()
                        }
                    }
                }
            }
            steps.append { [unowned self] next in
                guard let t = trav else { next(); return }
                self.settle(t, at: path.last!, before: view, after: after, next: next)
            }
        case .place(let c), .drop(_, let c):
            guard robotsEnabled, let v = after.pieces[c] else { break }
            let dropping: Bool = { if case .drop = plan.motion { return true }; return false }()
            steps.append { [unowned self] next in
                dropping ? self.dropIn(c, v, k: k, next: next) : self.placeIn(c, v, k: k, next: next)
            }
            steps += fightSteps(plan, after: after, salt: salt, attacker: { [unowned self] _ in self.units[c] })
        case .none:
            if robotsEnabled {
                steps += fightSteps(plan, after: after, salt: salt, attacker: { [unowned self] f in self.units[f.attacker] }, returnHome: true)
            }
        case .reinforce(let c):
            steps.append { [unowned self] next in self.reinforce(c, owner: before.current, k: k, next: next) }
        case .march(let f, let t):
            steps += fightSteps(plan, after: after, salt: salt, attacker: { [unowned self] fi in self.units[fi.attacker] }, returnHome: true)
            steps.append { [unowned self] next in self.march(from: f, to: t, owner: before.pieces[f]?.owner ?? before.current, k: k, next: next) }
        case .sow(let from, let slots, let capture):
            steps.append { [unowned self] next in self.sow(from: from, slots: slots, capture: capture, k: k, next: next) }
        case .shell(let firer, let target, let hit):
            let sunk = after.pieces.keys.filter { before.pieces[$0] == nil && $0 != target }
            steps.append { [unowned self] next in self.shell(firer: firer, target: target, hit: hit, sunk: sunk, k: k, next: next) }
        case .claim(let c, _):
            steps.append { [unowned self] next in self.claim(c, owner: before.current, k: k, next: next) }
        }
        return steps
    }

    /// The fights of a placement / removal / dice roll: the first is the full battle, then quick strikes, then one
    /// volley for anything left.
    func fightSteps(_ plan: ArcadeAnimPlan, after: ArcadeSnapshot, salt: Int, attacker: @escaping (ArcadeAnimPlan.Fight) -> SCNNode?,
                    returnHome: Bool = true) -> [Step] {
        var steps: [Step] = []
        for (i, f) in plan.fights.prefix(Self.sequentialFights).enumerated() {
            let full = plan.battle != .quick && i < plan.fullFightCount
            steps.append { [unowned self] next in
                guard let a = attacker(f) else { next(); return }
                self.runFight(f, full: full, attacker: a, returnHome: returnHome, after: after, salt: salt + i, done: next)
            }
        }
        let rest = Array(plan.fights.dropFirst(Self.sequentialFights))
        if !rest.isEmpty {
            steps.append { [unowned self] next in self.volley(rest, after: after, next: next) }
        }
        return steps
    }

    // MARK: - Fights

    func runFight(_ f: ArcadeAnimPlan.Fight, full: Bool, attacker a: SCNNode, returnHome: Bool, after: ArcadeSnapshot, salt: Int,
                  done: @escaping () -> Void) {
        guard let v = units[f.victim], v !== a else { done(); return }
        let gen = animGen
        let k = speedK
        let prefs = self.prefs
        let convertRank = after.pieces[f.victim]?.rank ?? f.attackerRank
        guard prefs.battlesEnabled else {
            if f.converts { convertSpin(f.victim, owner: f.attackerOwner, rank: convertRank, after: after, k: k, next: done); return }
            if f.kills {
                units[f.victim] = nil; unitSig[f.victim] = nil
                v.runAction(.sequence([.group([.scale(by: 0.05, duration: 0.2 * k), .fadeOut(duration: 0.2 * k)]), .removeFromParentNode()]))
                SoundPlayer.shared.play(.capture)
            }
            later(0.22 * k, done)
            return
        }
        let plan = BattlePlan.arcade(controller.kind, attackerRank: f.attackerRank, victimRank: f.victimRank, salt: salt)
        let vp = pos(f.victim, lift: Self.lift)
        let A = BattleStage.Fighter(node: a, kind: plan.attacker, palette: palette(f.attackerOwner),
                                    yaw: restYaw(owner: f.attackerOwner, at: a.position), restScale: CGFloat(a.scale.x))
        let V = BattleStage.Fighter(node: v, kind: plan.victim, palette: palette(f.victimOwner),
                                    yaw: restYaw(owner: f.victimOwner, at: vp), restScale: CGFloat(v.scale.x))
        let fate: BattleStage.Fate = f.converts && !full ? .survives : (f.kills ? .destroyed : .survives)
        let completion = { [weak self] in
            guard let self, self.animGen == gen else { return }
            if fate == .destroyed, self.units[f.victim] === v { self.units[f.victim] = nil; self.unitSig[f.victim] = nil }
            if f.converts {
                if full { self.spawnConvert(f.victim, owner: f.attackerOwner, rank: convertRank, after: after, k: k, next: done) }
                else { self.convertSpin(f.victim, owner: f.attackerOwner, rank: convertRank, after: after, k: k, next: done) }
            } else {
                done()
            }
        }
        if full {
            stage.run(plan, attacker: A, victim: V, victimAt: vp, fate: fate, returnHome: returnHome, prefs: prefs, completion: completion)
        } else {
            stage.quickStrike(plan, attacker: A, victim: V, victimAt: vp, fate: fate, prefs: prefs, completion: completion)
        }
    }

    /// Everything past the first few fights at once: beams from every attacker, victims pop or switch sides.
    func volley(_ fights: [ArcadeAnimPlan.Fight], after: ArcadeSnapshot, next: @escaping () -> Void) {
        let k = speedK
        for f in fights {
            guard let v = units[f.victim] else { continue }
            if let a = units[f.attacker] {
                let from = SCNVector3(a.position.x, a.position.y + 0.6 * robotScale, a.position.z)
                let to = SCNVector3(v.position.x, v.position.y + 0.5 * robotScale, v.position.z)
                let beam = Effects.beam(from: from, to: to, color: ArcadeTheme.seatColor(f.attackerOwner), radius: 0.025)
                beam.runAction(.sequence([.wait(duration: 0.15 * k), .fadeOut(duration: 0.15 * k), .removeFromParentNode()]))
                fxNode.addChildNode(beam)
            }
            if f.converts {
                convertSpin(f.victim, owner: f.attackerOwner, rank: after.pieces[f.victim]?.rank ?? f.attackerRank, after: after, k: k, next: {})
            } else if f.kills {
                units[f.victim] = nil; unitSig[f.victim] = nil
                burst(at: v.position, color: ArcadeTheme.seatColor(f.attackerOwner), count: 120)
                v.runAction(.sequence([.group([.scale(by: 0.05, duration: 0.2 * k), .fadeOut(duration: 0.2 * k)]), .removeFromParentNode()]))
            }
        }
        SoundPlayer.shared.play(.laser)
        later(0.45 * k, next)
    }

    // MARK: - Robots on the move

    /// The robot that travels: the cell's own robot, or one peeled off the top of a squad.
    func traveller(_ c: Cell, view v: ArcadeCellView, after: ArcadeSnapshot) -> SCNNode? {
        guard let unit = units[c] else { return nil }
        if !isSquad(v) {
            units[c] = nil; unitSig[c] = nil
            return unit
        }
        let r = robot(rank: v.rank, owner: v.owner, scale: squadScale(v))
        let top = min(v.stack, 5) - 1
        let off = memberOffset(c, top)
        r.position = SCNVector3(unit.position.x + off.x, unit.position.y, unit.position.z + off.z)
        r.eulerAngles.y = restYaw(owner: v.owner, at: r.position)
        pieceNode.addChildNode(r)
        unit.removeFromParentNode()
        units[c] = nil; unitSig[c] = nil
        if let rest = after.pieces[c] {
            let n = makeUnit(c, rest)
            pieceNode.addChildNode(n)
            units[c] = n; unitSig[c] = Self.sig(rest)
        }
        return r
    }

    /// Where a robot stands when it arrives at `c` (the next slot of a squad there).
    func slot(_ c: Cell, after: ArcadeSnapshot, joining: Bool) -> SCNVector3 {
        let p = pos(c, lift: Self.lift)
        guard let v = after.pieces[c], isSquad(v) || controller.kind == .backgammon else { return p }
        let off = memberOffset(c, min(v.stack, 5) - 1)
        return SCNVector3(p.x + off.x, p.y, p.z + off.z)
    }

    func travel(_ n: SCNNode, to b: SCNVector3, hop: Bool, k: Double) -> SCNAction {
        let a = n.position
        let yaw = atan2(b.x - a.x, b.z - a.z)
        let turn = SCNAction.rotateTo(x: 0, y: yaw, z: 0, duration: 0.08 * k, usesShortestUnitArc: true)
        if hop {
            let h = 0.6 + robotScale
            let model = n.childNode(withName: "model", recursively: false)
            let squash = SCNAction.run { _ in
                model?.runAction(.sequence([.scale(to: 0.8, duration: 0.06 * k), .scale(to: 1.1, duration: 0.08 * k), .scale(to: 1, duration: 0.1 * k)]))
            }
            return .sequence([turn, squash, .group([Effects.arc(from: a, to: b, height: h, duration: 0.36 * k), .rotateBy(x: 0, y: 0, z: 0, duration: 0.36 * k)]), squash])
        }
        let d = Double(sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)))
        let move = SCNAction.move(to: b, duration: (0.14 + 0.1 * min(4, d)) * k)
        move.timingMode = .easeInEaseOut
        return .sequence([turn, move])
    }

    /// Arrived: face the rest direction, adopt the cell, and crown a promoted robot (checkers king).
    func settle(_ t: SCNNode, at c: Cell, before v: ArcadeCellView, after: ArcadeSnapshot, next: @escaping () -> Void) {
        let k = speedK
        guard let nv = after.pieces[c] else { t.removeFromParentNode(); next(); return }
        t.runAction(.rotateTo(x: 0, y: restYaw(owner: nv.owner, at: t.position), z: 0, duration: 0.12 * k, usesShortestUnitArc: true))
        if nv.rank != v.rank {
            // Promotion: a flash and the new robot.
            burst(at: t.position, color: ArcadeTheme.selection, count: 220)
            SoundPlayer.shared.play(.orbital)
            t.removeFromParentNode()
            units[c]?.removeFromParentNode()
            let n = makeUnit(c, nv)
            n.scale = SCNVector3(0.01, 0.01, 0.01)
            n.runAction(.scale(to: squadScale(nv), duration: 0.3 * k))
            pieceNode.addChildNode(n)
            units[c] = n; unitSig[c] = Self.sig(nv)
            later(0.32 * k, next)
            return
        }
        if isSquad(nv) || units[c] != nil {
            // Joined a squad: the next state's rebuild will absorb it.
            transientCards.append(t)
        } else {
            units[c] = t; unitSig[c] = Self.sig(nv)
        }
        later(0.12 * k, next)
    }

    /// Beams a robot down onto an empty cell (Go, Gomoku, Hex, Reversi, Morris, Tic-Tac-Toe).
    func placeIn(_ c: Cell, _ v: ArcadeCellView, k: Double, next: @escaping () -> Void) {
        let p = pos(c, lift: Self.lift)
        let n = makeUnit(c, v)
        n.position = SCNVector3(p.x, p.y + 2.2, p.z)
        n.opacity = 0
        pieceNode.addChildNode(n)
        units[c]?.removeFromParentNode()
        units[c] = n; unitSig[c] = Self.sig(v)
        let col = SCNNode(geometry: SCNCylinder(radius: 0.32 * robotScale + 0.05, height: 2.4))
        col.geometry?.materials = [Effects.glowMaterial(ArcadeTheme.seatColor(v.owner).withAlphaComponent(0.35))]
        col.position = SCNVector3(p.x, p.y + 1.2, p.z)
        col.runAction(.sequence([.wait(duration: 0.15 * k), .fadeOut(duration: 0.3 * k), .removeFromParentNode()]))
        fxNode.addChildNode(col)
        let fall = SCNAction.move(to: p, duration: 0.3 * k)
        fall.timingMode = .easeIn
        act(n, .group([.fadeIn(duration: 0.12 * k), fall])) { [weak self] in
            self?.dust(at: p)
            SoundPlayer.shared.play(.move)
            next()
        }
    }

    /// Connect Four: the robot falls in at the top of its column and drops down it to its row.
    func dropIn(_ c: Cell, _ v: ArcadeCellView, k: Double, next: @escaping () -> Void) {
        let p = pos(c, lift: Self.lift)
        let top = pos(Cell(c.col, 0), lift: Self.lift)
        let n = makeUnit(c, v)
        n.position = SCNVector3(top.x, top.y + 1.4, top.z - 1.1)
        pieceNode.addChildNode(n)
        units[c]?.removeFromParentNode()
        units[c] = n; unitSig[c] = Self.sig(v)
        let enter = SCNAction.move(to: top, duration: 0.18 * k)
        let fall = SCNAction.move(to: p, duration: (0.12 + 0.06 * Double(c.row)) * k)
        fall.timingMode = .easeIn
        let bounce = SCNAction.sequence([.moveBy(x: 0, y: 0.18, z: 0, duration: 0.07 * k), .moveBy(x: 0, y: -0.18, z: 0, duration: 0.07 * k)])
        act(n, .sequence([enter, fall, bounce])) { [weak self] in
            self?.dust(at: p)
            SoundPlayer.shared.play(.move)
            next()
        }
    }

    /// A Reversi robot rises from the wreck of the one it beat, in its new colours.
    func spawnConvert(_ c: Cell, owner: Int, rank: Int, after: ArcadeSnapshot, k: Double, next: @escaping () -> Void) {
        let v = after.pieces[c] ?? ArcadeCellView(owner: owner, rank: rank, stack: 1, king: false)
        units[c]?.removeFromParentNode()
        let n = makeUnit(c, v)
        n.scale = SCNVector3(0.01, 0.01, 0.01)
        pieceNode.addChildNode(n)
        units[c] = n; unitSig[c] = Self.sig(v)
        burst(at: n.position, color: ArcadeTheme.seatColor(owner), count: 160)
        act(n, .group([.scale(to: squadScale(v), duration: 0.35 * k), .rotateBy(x: 0, y: 2 * .pi, z: 0, duration: 0.35 * k)]), then: next)
    }

    /// Switching sides: the robot spins, and halfway round it is wearing the other force's colours.
    func convertSpin(_ c: Cell, owner: Int, rank: Int, after: ArcadeSnapshot, k: Double, next: @escaping () -> Void) {
        guard let old = units[c] else { next(); return }
        let v = after.pieces[c] ?? ArcadeCellView(owner: owner, rank: rank, stack: 1, king: false)
        old.runAction(.sequence([.group([.rotateBy(x: 0, y: .pi, z: 0, duration: 0.15 * k), .moveBy(x: 0, y: 0.25, z: 0, duration: 0.15 * k)]),
                                 .removeFromParentNode()]))
        let n = makeUnit(c, v)
        n.position = SCNVector3(old.position.x, old.position.y + 0.25, old.position.z)
        n.eulerAngles.y = restYaw(owner: v.owner, at: n.position) - .pi
        n.opacity = 0
        pieceNode.addChildNode(n)
        units[c] = n; unitSig[c] = Self.sig(v)
        n.runAction(.sequence([.wait(duration: 0.15 * k), .fadeIn(duration: 0.01),
                               .group([.rotateBy(x: 0, y: .pi, z: 0, duration: 0.18 * k), .moveBy(x: 0, y: -0.25, z: 0, duration: 0.18 * k)])]))
        later(0.12 * k) { [weak self] in self?.burst(at: n.position, color: ArcadeTheme.seatColor(owner), count: 70) }
        later(0.36 * k, next)
    }

    // MARK: - Game-specific motions

    /// Conquest: a fresh army drops into the sector.
    func reinforce(_ c: Cell, owner: Int, k: Double, next: @escaping () -> Void) {
        let p = pos(c, lift: Self.lift)
        let r = robot(rank: 0, owner: owner, scale: robotScale * 0.55)
        r.position = SCNVector3(p.x + 0.35, p.y + 2.4, p.z + 0.2)
        fxNode.addChildNode(r)
        let fall = SCNAction.move(to: SCNVector3(p.x + 0.35, p.y, p.z + 0.2), duration: 0.28 * k)
        fall.timingMode = .easeIn
        act(r, .sequence([fall, .fadeOut(duration: 0.08 * k)])) { [weak self] in
            self?.burst(at: p, color: ArcadeTheme.seatColor(owner), count: 60)
            SoundPlayer.shared.play(.select)
            next()
        }
    }

    /// Conquest: a squad of three marches from one sector to another.
    func march(from f: Cell, to t: Cell, owner: Int, k: Double, next: @escaping () -> Void) {
        let a = pos(f, lift: Self.lift), b = pos(t, lift: Self.lift)
        let yaw = atan2(b.x - a.x, b.z - a.z)
        for i in 0..<3 {
            let r = robot(rank: 0, owner: owner, scale: robotScale * 0.5)
            let side = CGFloat(i - 1) * 0.25
            r.position = SCNVector3(a.x + cos(yaw) * side, a.y, a.z - sin(yaw) * side)
            r.eulerAngles.y = yaw
            fxNode.addChildNode(r)
            let m = SCNAction.move(to: SCNVector3(b.x + cos(yaw) * side, b.y, b.z - sin(yaw) * side), duration: 0.55 * k)
            m.timingMode = .easeInEaseOut
            r.runAction(.sequence([.wait(duration: 0.06 * Double(i) * k), m, .fadeOut(duration: 0.1 * k)]))
        }
        SoundPlayer.shared.play(.whoosh)
        later(0.8 * k, next)
    }

    /// Mancala: the pit empties and its seeds hop one by one into the following pits.
    func sow(from: Cell, slots: [Cell], capture: Bool, k: Double, next: @escaping () -> Void) {
        for n in staticNode.childNodes where n.name == "cell:\(from.col),\(from.row)" && n.geometry is SCNSphere { n.removeFromParentNode() }
        let src = pos(from, lift: 0.06)
        for (i, c) in slots.enumerated() {
            later(Double(i) * 0.11 * k) { [weak self] in
                guard let self else { return }
                let p = self.pearl(c, i % 14)
                p.position = src
                self.fxNode.addChildNode(p)
                let d = self.pos(c, lift: 0.06)
                let to = SCNVector3(d.x + CGFloat.random(in: -0.15...0.15), d.y, d.z + CGFloat.random(in: -0.15...0.15))
                p.runAction(Effects.arc(from: src, to: to, height: 0.7, duration: 0.24 * k))
                SoundPlayer.shared.play(.click)
            }
        }
        let total = Double(slots.count) * 0.11 * k + 0.28 * k
        later(total) { [weak self] in
            guard let self else { return }
            if capture, let last = slots.last {
                self.burst(at: self.pos(last, lift: 0.2), color: ArcadeTheme.terminalAmber, count: 200)
                SoundPlayer.shared.play(.capture)
                self.later(0.35 * k, next)
            } else {
                next()
            }
        }
    }

    /// Battleship: a shell arcs from the firing fleet; a miss throws up a column of water, a hit explodes and the
    /// hull keeps burning; a sinking adds secondary explosions along the wreck.
    func shell(firer: Int, target: Cell, hit: Bool, sunk: [Cell], k: Double, next: @escaping () -> Void) {
        let from = pos(Cell(firer == 0 ? 4 : 15, 4), lift: 0.4)
        let to = pos(target, lift: 0.15)
        let round = Effects.orb(NSColor(red: 1, green: 0.7, blue: 0.3, alpha: 1), radius: 0.09)
        round.position = from
        let trail = Effects.burst(color: NSColor(white: 0.75, alpha: 1), count: 160, speed: 0.1, size: 0.08, life: 0.6, gravity: false)
        trail.emissionDuration = 0.9 * k
        trail.blendMode = .alpha
        round.addParticleSystem(trail)
        fxNode.addChildNode(round)
        SoundPlayer.shared.play(.cannon)
        act(round, .sequence([Effects.arc(from: from, to: to, height: 4, duration: 0.85 * k), .fadeOut(duration: 0.03)])) { [weak self] in
            guard let self else { return }
            let fx = SCNNode()
            fx.position = to
            if hit {
                fx.addParticleSystem(Effects.burst(color: NSColor(red: 1, green: 0.5, blue: 0.1, alpha: 1), count: 500, speed: 2.2, size: 0.12, life: 0.7, gravity: false))
                fx.addParticleSystem(Effects.burst(color: .white, count: 200, speed: 3, size: 0.04, life: 0.5))
                let l = SCNLight(); l.type = .omni; l.color = NSColor(red: 1, green: 0.5, blue: 0.2, alpha: 1); l.intensity = 6000
                fx.light = l
                fx.runAction(.customAction(duration: 0.45) { n, t in n.light?.intensity = 6000 * (1 - t / 0.45) })
                self.post?.shockwave(at: to, on: fx, strength: 0.04)
                self.jolt(0.08)
                SoundPlayer.shared.play(.crumble)
                for (i, c) in sunk.enumerated() {
                    self.later(0.15 * Double(i + 1) * k) { [weak self] in
                        guard let self else { return }
                        self.burst(at: self.pos(c, lift: 0.3), color: NSColor(red: 1, green: 0.45, blue: 0.1, alpha: 1), count: 260)
                        SoundPlayer.shared.play(.cannon)
                    }
                }
            } else {
                fx.addParticleSystem(Effects.splash())
                let ripple = Effects.ring(NSColor(red: 0.6, green: 0.85, blue: 1, alpha: 1))
                ripple.position = SCNVector3(to.x, 0.05, to.z)
                ripple.scale = SCNVector3(0.3, 0.3, 0.3)
                ripple.runAction(.group([.scale(to: 2.2, duration: 0.6 * k), .fadeOut(duration: 0.6 * k)]))
                self.fxNode.addChildNode(ripple)
                SoundPlayer.shared.play(.whoosh)
            }
            self.fxNode.addChildNode(fx)
            self.later((hit ? 0.55 + 0.15 * Double(sunk.count) : 0.5) * k, next)
        }
    }

    /// Dots & Boxes: the edge flashes in.
    func claim(_ c: Cell, owner: Int, k: Double, next: @escaping () -> Void) {
        burst(at: pos(c, lift: 0.1), color: ArcadeTheme.seatColor(owner), count: 90)
        SoundPlayer.shared.play(.select)
        later(0.25 * k, next)
    }

    // MARK: - Small effects

    func burst(at p: SCNVector3, color: NSColor, count: CGFloat) {
        let n = SCNNode()
        n.position = SCNVector3(p.x, p.y + 0.4 * robotScale, p.z)
        n.addParticleSystem(Effects.burst(color: color, count: count, speed: 1.3, size: 0.05, life: 0.6, gravity: false))
        n.runAction(.sequence([.wait(duration: 1.2), .removeFromParentNode()]))
        fxNode.addChildNode(n)
    }

    func dust(at p: SCNVector3) {
        let r = Effects.ring(NSColor(white: 0.85, alpha: 0.7))
        r.position = SCNVector3(p.x, p.y + 0.02, p.z)
        r.scale = SCNVector3(0.4 * robotScale, 0.4 * robotScale, 0.4 * robotScale)
        r.runAction(.sequence([.group([.scale(to: 1.6 * robotScale, duration: 0.3), .fadeOut(duration: 0.3)]), .removeFromParentNode()]))
        fxNode.addChildNode(r)
    }

    func jolt(_ amp: CGFloat) {
        var j: [SCNAction] = []
        for i in 0..<6 {
            let f = amp * CGFloat(1 - Double(i) / 7)
            j.append(.move(to: SCNVector3(CGFloat.random(in: -f...f), 0, CGFloat.random(in: -f...f)), duration: 0.03))
        }
        j.append(.move(to: SCNVector3Zero, duration: 0.04))
        for n in [boardNode, pieceNode, staticNode, fireNode] { n.runAction(.sequence(j), forKey: "shake") }
    }
}
