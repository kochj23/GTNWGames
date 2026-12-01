//
//  BattleStage.swift
//  GTNW Chess — the capture-battle machinery, shared by the chess board (BoardScene) and the Board Games window.
//
//  It works on SCNNodes and world positions, not chess squares: give it the attacker and victim robot nodes (from
//  PieceFactory), each with its faction palette and robot kind, the victim's spot and where the attacker ends up,
//  and it executes a `BattlePlan` (approach → reaction → strike → defeat → settle) with the cinematic camera,
//  sound, carnage and the extra gore. `quickStrike` is the condensed version for multi-captures (a second-or-less
//  zap). Everything scales with `scale` (the robots' size on the host board; chess is 1) and sits on the ground
//  height of the victim's spot. Skippable at any time: `skip()` jumps to the final state and calls the completion
//  exactly once.
//

@preconcurrency import SceneKit
import AppKit

@MainActor
final class BattleStage {
    struct Fighter {
        var node: SCNNode
        var kind: PieceKind
        var palette: FactionPalette
        /// Yaw the robot rests at after the battle.
        var yaw: CGFloat
        /// Root scale at rest (1 in chess; the arcade scales robots to its cells).
        var restScale: CGFloat = 1
    }

    /// What happens to the victim.
    enum Fate { case destroyed, kneels, survives }

    let scene: SCNScene
    /// Jolted on big impacts (board, pieces, scars). They must rest at the origin.
    var shakeNodes: [SCNNode]
    /// Persistent oil/scorch marks.
    let scars: SCNNode
    /// Robot size on the host board (chess 1).
    var scale: CGFloat = 1
    var playSound: (SFX) -> Void
    var moveCamera: (SCNVector3, SCNVector3, Double) -> Void = { _, _, _ in }
    var restoreCamera: () -> Void = {}
    /// The camera whose post-processing (motion blur, depth of field) battles switch on.
    weak var camera: SCNCamera?
    /// The full-screen pass (shockwaves, heat shimmer), when the host view has one.
    var post: PostFX?
    // Standard (no post effects) until attach(_:quality:) hands over a real view; post passes need a drawable.
    var quality: RenderQuality = .standard
    /// Dark boards (the arcade's navy tiles): fluid marks are brighter and glossier so they still read.
    var darkBoard = false

    private(set) var battle: Active? { didSet { if (oldValue == nil) != (battle == nil) { onActivity(battle != nil) } } }
    var isActive: Bool { battle != nil }
    /// Called when a battle starts (true) and ends (false): hosts render continuously only while it runs.
    var onActivity: (Bool) -> Void = { _ in }

    // ponytail: only touched on the main thread (SceneKit callbacks hop to main before use).
    final class Active: @unchecked Sendable {
        let plan: BattlePlan
        let attacker: Fighter
        let victim: Fighter
        let fate: Fate
        let target: SCNVector3
        /// The victim's spot (moves if the victim is dragged, e.g. a harpoon).
        var victimAt: SCNVector3
        var fx: [SCNNode] = []
        var completion: (() -> Void)?
        var carnage = 0
        let driver = SCNNode()
        init(plan: BattlePlan, attacker: Fighter, victim: Fighter, fate: Fate, target: SCNVector3, victimAt: SCNVector3) {
            self.plan = plan; self.attacker = attacker; self.victim = victim; self.fate = fate
            self.target = target; self.victimAt = victimAt
        }
        var victimKeeps: Bool { fate != .destroyed }
    }

    init(scene: SCNScene, shakeNodes: [SCNNode], scars: SCNNode, playSound: @escaping (SFX) -> Void) {
        self.scene = scene
        self.shakeNodes = shakeNodes
        self.scars = scars
        self.playSound = playSound
    }

    // MARK: - Full battle

    /// Runs `plan`. The attacker ends at `victimAt` (it takes the square) or, with `returnHome`, where it started.
    func run(_ plan: BattlePlan, attacker: Fighter, victim: Fighter, victimAt V: SCNVector3, fate: Fate = .destroyed,
             returnHome: Bool = false, prefs: AnimationPrefs, completion: @escaping () -> Void) {
        if battle != nil { skip() }
        MetalFX.isolate(attacker.node)
        MetalFX.isolate(victim.node)
        let s = scale
        let k = 1 / max(0.1, prefs.speed)
        let A0 = attacker.node.position
        let dx = V.x - A0.x, dz = V.z - A0.z
        let dist = max(0.001, sqrt(dx * dx + dz * dz))
        let dir = SCNVector3(dx / dist, 0, dz / dist)
        let yaw = atan2(dir.x, dir.z)
        let home = returnHome ? A0 : SCNVector3(V.x, A0.y, V.z)
        let b = Active(plan: plan, attacker: attacker, victim: victim, fate: fate, target: home, victimAt: V)
        b.completion = completion
        b.carnage = prefs.carnage
        battle = b
        scene.rootNode.addChildNode(b.driver)
        let pal = attacker.palette, vpal = victim.palette
        let fxColor = Effects.color(pal.glow, hueShift: plan.hueShift)
        let g = V.y

        // Camera.
        if prefs.cinematicCamera {
            let mid = SCNVector3((A0.x + V.x) / 2, g + 0.4 * s, (A0.z + V.z) / 2)
            let side = SCNVector3(-dir.z * CGFloat(plan.cameraSide), 0, dir.x * CGFloat(plan.cameraSide))
            let span = max(3.2, dist * 0.9 + 2.2) * s
            let camPos = SCNVector3(mid.x + side.x * span - dir.x * 1.2 * s, g + (2.3 + dist * 0.15) * s, mid.z + side.z * span - dir.z * 1.2 * s)
            moveCamera(camPos, mid, 0.5 * k)
            if let cam = camera, quality.depthOfField {
                let ddx = camPos.x - mid.x, ddy = camPos.y - mid.y, ddz = camPos.z - mid.z
                cam.focusDistance = sqrt(ddx * ddx + ddy * ddy + ddz * ddz)
                cam.fStop = 6
                cam.apertureBladeCount = 6
                cam.focalBlurSampleCount = 8
                cam.wantsDepthOfField = true
            }
        }
        camera?.motionBlurIntensity = quality.motionBlur

        // Face off.
        attacker.node.runAction(.rotateTo(x: 0, y: yaw, z: 0, duration: 0.25 * k, usesShortestUnitArc: true), forKey: "battle-turn")
        victim.node.runAction(.rotateTo(x: 0, y: yaw + .pi, z: 0, duration: 0.25 * k, usesShortestUnitArc: true), forKey: "battle-turn")

        let melee = !plan.attack.isRanged
        let standOff = melee ? SCNVector3(V.x - dir.x * 0.62 * s, A0.y, V.z - dir.z * 0.62 * s)
                             : (dist > 3 * s ? SCNVector3(A0.x + dir.x * (dist - 3 * s), A0.y, A0.z + dir.z * (dist - 3 * s)) : A0)
        let tApproach = plan.approach * k, tReact = plan.react * k, tStrike = plan.strike * k
        let tFall = plan.fall * k, tSettle = plan.settle * k

        // 1. Approach.
        let approach = SCNAction.move(to: standOff, duration: tApproach)
        approach.timingMode = .easeInEaseOut
        attacker.node.runAction(approach, forKey: "battle")
        playSound(.whoosh)

        // 2. Reaction (pair-specific).
        victim.node.runAction(.sequence([.wait(duration: tApproach), reactionAction(plan.reaction, victim: victim.node, dir: dir, duration: tReact,
                                                                                   color: vpal.glow, battle: b, attacker: attacker.node)]), forKey: "battle")

        // 3. Strike, 4. defeat, 5. settle — driven by the timeline node.
        let t1 = tApproach + tReact
        b.driver.runAction(.sequence([
            .wait(duration: t1),
            .run { [weak self] _ in DispatchQueue.main.async { self?.strike(b, from: standOff, to: V, dir: dir, color: fxColor, duration: tStrike) } },
            .wait(duration: tStrike),
            .run { [weak self] _ in DispatchQueue.main.async { self?.defeat(b, dir: dir, color: Effects.color(vpal.glow, hueShift: plan.hueShift), duration: tFall) } },
            .wait(duration: tFall),
            .run { [weak self] _ in DispatchQueue.main.async { self?.settle(b, duration: tSettle) } },
            .wait(duration: tSettle + 0.05),
            .run { [weak self] _ in DispatchQueue.main.async { self?.endBattle() } },
        ]), forKey: "battle")
    }

    // MARK: - Condensed battle (multi-captures)

    /// A fast exchange (~0.6 s at 1×): the attacker turns and fires (or lunges), the victim is hit; with `fate`
    /// destroyed it pops apart (with carnage and a mark, at Brutal/Maximum), otherwise it reels and survives.
    func quickStrike(_ plan: BattlePlan, attacker: Fighter, victim: Fighter, victimAt V: SCNVector3, fate: Fate,
                     prefs: AnimationPrefs, completion: @escaping () -> Void) {
        if battle != nil { skip() }
        MetalFX.isolate(attacker.node)
        MetalFX.isolate(victim.node)
        let s = scale
        let k = 1 / max(0.1, prefs.speed)
        let A0 = attacker.node.position
        let dx = V.x - A0.x, dz = V.z - A0.z
        let dist = max(0.001, sqrt(dx * dx + dz * dz))
        let dir = SCNVector3(dx / dist, 0, dz / dist)
        let b = Active(plan: plan, attacker: attacker, victim: victim, fate: fate, target: A0, victimAt: V)
        b.completion = completion
        b.carnage = prefs.carnage
        battle = b
        scene.rootNode.addChildNode(b.driver)
        let color = Effects.color(attacker.palette.glow, hueShift: plan.hueShift)
        let hit = SCNVector3(V.x, V.y + 0.5 * s, V.z)
        attacker.node.runAction(.rotateTo(x: 0, y: atan2(dir.x, dir.z), z: 0, duration: 0.1 * k, usesShortestUnitArc: true), forKey: "battle-turn")
        let tFire = 0.18 * k, tHit = 0.3 * k
        b.driver.runAction(.sequence([
            .wait(duration: tFire),
            .run { [weak self] _ in DispatchQueue.main.async {
                guard let self, self.battle === b else { return }
                let from = attacker.node.childNode(withName: "weapon", recursively: true)?.worldPosition ?? SCNVector3(A0.x, A0.y + 0.6 * s, A0.z)
                if plan.attack.isRanged {
                    let beam = Effects.beam(from: from, to: hit, color: color, radius: 0.03 * s)
                    beam.runAction(.sequence([.wait(duration: tHit * 0.5), .fadeOut(duration: tHit * 0.5)]))
                    self.addFX(beam, to: b)
                    self.playSound(.laser)
                } else {
                    attacker.node.runAction(.sequence([.move(to: SCNVector3(V.x - dir.x * 0.45 * s, A0.y, V.z - dir.z * 0.45 * s), duration: tHit * 0.5),
                                                       .move(to: A0, duration: tHit * 0.5)]), forKey: "battle")
                    self.playSound(.whoosh)
                }
            } },
            .wait(duration: tHit * 0.5),
            .run { [weak self] _ in DispatchQueue.main.async {
                guard let self, self.battle === b else { return }
                self.spark(b, at: hit, color: color, count: 110, speed: 1.9)
                if fate == .destroyed {
                    victim.node.runAction(.sequence([.group([.scale(by: 1.2, duration: 0.06 * k)]),
                                                     .group([.scale(by: 0.05, duration: 0.14 * k), .fadeOut(duration: 0.14 * k)]),
                                                     .run { n in n.isHidden = true }]), forKey: "battle")
                    if b.carnage > 0 { self.quickGore(b, at: V, dir: dir, duration: 0.6 * k) }
                    self.playSound(.pop)
                } else {
                    let model = victim.node.childNode(withName: "model", recursively: false) ?? victim.node
                    model.runAction(.sequence([.rotateBy(x: -0.35, y: 0, z: 0, duration: 0.08 * k), .rotateBy(x: 0.35, y: 0, z: 0, duration: 0.2 * k)]), forKey: "battle")
                    if b.carnage > 0 { self.splatter(b, at: V, dir: dir, big: false) }
                    self.playSound(.click)
                }
            } },
            .wait(duration: 0.38 * k),
            .run { [weak self] _ in DispatchQueue.main.async { self?.endBattle() } },
        ]), forKey: "battle")
    }

    // MARK: - Reactions

    private func reactionAction(_ r: Reaction, victim: SCNNode, dir: SCNVector3, duration d: Double, color: NSColor,
                                battle b: Active, attacker: SCNNode) -> SCNAction {
        let s = scale
        let model = victim.childNode(withName: "model", recursively: false) ?? victim
        switch r {
        case .brace:
            return .run { _ in model.runAction(.sequence([.scale(to: 0.9, duration: d * 0.4), .scale(to: 1.0, duration: d * 0.6)]), forKey: "battle") }
        case .sidestep:
            let side = SCNVector3(-dir.z * 0.25 * s, 0, dir.x * 0.25 * s)
            return .sequence([.moveBy(x: side.x, y: 0, z: side.z, duration: d * 0.5), .moveBy(x: -side.x, y: 0, z: -side.z, duration: d * 0.5)])
        case .shieldUp:
            return .run { [weak self] _ in
                DispatchQueue.main.async {
                    let disc = SCNNode(geometry: SCNCylinder(radius: 0.42, height: 0.01))
                    disc.geometry?.materials = [Effects.glowMaterial(color.withAlphaComponent(0.4))]
                    disc.eulerAngles.x = .pi / 2
                    disc.name = "fx:shield"
                    let holder = SCNNode()
                    holder.position = SCNVector3(victim.position.x - dir.x * 0.38 * s, victim.position.y + 0.55 * s, victim.position.z - dir.z * 0.38 * s)
                    holder.eulerAngles.y = atan2(dir.x, dir.z)
                    holder.scale = SCNVector3(s, s, s)
                    holder.addChildNode(disc)
                    holder.name = "fx:shieldHolder"
                    disc.opacity = 0
                    disc.runAction(.sequence([.fadeIn(duration: d * 0.5), .wait(duration: d * 0.6), .fadeOut(duration: 0.2), .removeFromParentNode()]))
                    self?.addFX(holder, to: b)
                }
            }
        case .taunt:
            let hop = SCNAction.sequence([.moveBy(x: 0, y: 0.18 * s, z: 0, duration: d * 0.25), .moveBy(x: 0, y: -0.18 * s, z: 0, duration: d * 0.25)])
            return .repeat(hop, count: 2)
        case .flinch:
            return .run { _ in model.runAction(.sequence([.rotateBy(x: -0.25, y: 0, z: 0, duration: d * 0.4), .rotateBy(x: 0.25, y: 0, z: 0, duration: d * 0.6)]), forKey: "battle") }
        case .counterSpark:
            return .run { [weak self] _ in
                DispatchQueue.main.async {
                    let sp = SCNNode()
                    sp.position = SCNVector3(attacker.position.x, attacker.position.y + 0.6 * s, attacker.position.z)
                    sp.addParticleSystem(Effects.burst(color: color, count: 60, speed: 1.2 * s, size: 0.04 * s, life: 0.4))
                    self?.addFX(sp, to: b)
                    self?.playSound(.click)
                }
            }
        }
    }

    private func addFX(_ n: SCNNode, to b: Active) {
        guard battle === b else { return }
        scene.rootNode.addChildNode(n)
        b.fx.append(n)
    }

    private func spark(_ b: Active, at p: SCNVector3, color: NSColor, count: CGFloat = 160, speed: CGFloat = 2.2) {
        let n = SCNNode()
        n.position = p
        n.addParticleSystem(Effects.burst(color: color, count: count * [1, 1.5, 2.2][b.carnage], speed: speed * [1, 1.15, 1.3][b.carnage] * scale,
                                          size: 0.06 * scale))
        addFX(n, to: b)
    }

    /// After `delay`, on the main thread, if the battle is still running.
    private func later(_ b: Active, _ delay: Double, key: String, _ body: @escaping @MainActor (BattleStage) -> Void) {
        b.driver.runAction(.sequence([.wait(duration: delay), .run { [weak self] _ in
            DispatchQueue.main.async { guard let self, self.battle === b else { return }; body(self) } }]), forKey: key)
    }

    // MARK: - Strikes

    private func strike(_ b: Active, from S: SCNVector3, to V: SCNVector3, dir: SCNVector3, color: NSColor, duration d: Double) {
        guard battle === b else { return }
        let s = scale, g = V.y
        let a = b.attacker.node, victim = b.victim.node
        let hit = SCNVector3(V.x, g + 0.55 * s, V.z)
        let weaponWorld = a.childNode(withName: "weapon", recursively: true)?.worldPosition ?? SCNVector3(S.x, g + 0.8 * s, S.z)
        MetalFX.setEnergy(a, 1)
        switch b.plan.attack {
        case .sparkRam:
            let lunge = SCNAction.sequence([.moveBy(x: -dir.x * 0.15 * s, y: 0, z: -dir.z * 0.15 * s, duration: d * 0.3),
                                            .move(to: SCNVector3(V.x - dir.x * 0.3 * s, S.y, V.z - dir.z * 0.3 * s), duration: d * 0.2),
                                            .moveBy(x: -dir.x * 0.1 * s, y: 0, z: -dir.z * 0.1 * s, duration: d * 0.3)])
            a.runAction(lunge, forKey: "battle")
            later(b, d * 0.5, key: "battle-fx") { $0.spark(b, at: hit, color: color); $0.playSound(.pop) }
        case .vaultSlam:
            let land = SCNVector3(V.x - dir.x * 0.32 * s, S.y, V.z - dir.z * 0.32 * s)
            a.runAction(.group([Effects.arc(from: S, to: land, height: 1.6 * s, duration: d * 0.7),
                                .rotateBy(x: 0, y: 2 * .pi, z: 0, duration: d * 0.7)]), forKey: "battle")
            playSound(.boing)
            later(b, d * 0.7, key: "battle-fx") { st in
                let r = Effects.ring(color)
                r.position = SCNVector3(V.x, g + 0.05 * s, V.z)
                r.scale = SCNVector3(0.3 * s, 0.3 * s, 0.3 * s)
                r.runAction(.group([.scale(to: 3.2 * s, duration: d * 0.3), .fadeOut(duration: d * 0.3)]))
                st.addFX(r, to: b)
                st.spark(b, at: hit, color: color, count: 120)
                st.post?.shockwave(at: hit, on: b.driver)
                st.playSound(.capture)
            }
        case .prismBeam:
            a.childNode(withName: "weapon", recursively: true)?.runAction(.sequence([.scale(to: 1.6, duration: d * 0.25), .scale(to: 1, duration: d * 0.5)]))
            let beam = Effects.beam(from: weaponWorld, to: hit, color: color, radius: 0.045 * s)
            beam.opacity = 0
            beam.runAction(.sequence([.wait(duration: d * 0.2), .fadeIn(duration: d * 0.1), .wait(duration: d * 0.45), .fadeOut(duration: d * 0.25)]))
            addFX(beam, to: b)
            playSound(.beam)
            later(b, d * 0.35, key: "battle-fx") { $0.spark(b, at: hit, color: color, count: 200, speed: 1.6) }
        case .cannonSalvo:
            a.runAction(.sequence([.moveBy(x: -dir.x * 0.12 * s, y: 0, z: -dir.z * 0.12 * s, duration: d * 0.1),
                                   .moveBy(x: dir.x * 0.12 * s, y: 0, z: dir.z * 0.12 * s, duration: d * 0.3)]), forKey: "battle")
            for i in 0..<4 {
                let delay = d * 0.12 * Double(i)
                let target = SCNVector3(hit.x + CGFloat(i % 2 == 0 ? 0.12 : -0.12) * s, hit.y, hit.z + CGFloat(i < 2 ? 0.1 : -0.1) * s)
                later(b, delay, key: "battle-fx\(i)") { st in
                    let shell = Effects.orb(color, radius: 0.06 * s)
                    shell.position = weaponWorld
                    let fly = Effects.arc(from: weaponWorld, to: target, height: 0.9 * s, duration: d * 0.45)
                    shell.runAction(.sequence([fly, .run { [weak st] _ in
                        DispatchQueue.main.async { st?.spark(b, at: target, color: color, count: 90, speed: 1.8) } },
                                               .fadeOut(duration: 0.05)]))
                    st.addFX(shell, to: b)
                    st.playSound(.cannon)
                }
            }
        case .satelliteStrike:
            for i in 0..<3 {
                let ang = CGFloat(i) * 2 * .pi / 3
                let start = SCNVector3(S.x + cos(ang) * 0.32 * s, g + 0.75 * s, S.z + sin(ang) * 0.32 * s)
                let flank = SCNVector3(V.x + cos(ang) * 0.7 * s, g + 0.9 * s, V.z + sin(ang) * 0.7 * s)
                let orb = Effects.orb(color, radius: 0.06 * s)
                orb.position = start
                orb.runAction(.sequence([.move(to: flank, duration: d * 0.45), .move(to: hit, duration: d * 0.2), .fadeOut(duration: 0.05)]))
                addFX(orb, to: b)
            }
            a.childNode(withName: "sats", recursively: true)?.runAction(.sequence([.fadeOut(duration: d * 0.1), .wait(duration: d * 0.8), .fadeIn(duration: d * 0.1)]))
            playSound(.orbital)
            later(b, d * 0.65, key: "battle-fx") { $0.spark(b, at: hit, color: color, count: 240, speed: 2.4); $0.playSound(.capture) }
        case .gravityCrush:
            let well = Effects.ring(NSColor(red: 0.5, green: 0.2, blue: 1, alpha: 1))
            well.position = SCNVector3(V.x, g + 0.03 * s, V.z)
            well.scale = SCNVector3(2.5 * s, 2.5 * s, 2.5 * s)
            well.runAction(.sequence([.scale(to: 0.6 * s, duration: d * 0.8), .fadeOut(duration: d * 0.2)]))
            addFX(well, to: b)
            victim.runAction(.group([.moveBy(x: 0, y: 0.5 * s, z: 0, duration: d * 0.6), .rotateBy(x: 0, y: 3 * .pi, z: 0, duration: d * 0.9),
                                     .sequence([.wait(duration: d * 0.5), .scale(by: 0.7, duration: d * 0.4)])]), forKey: "battle")
            playSound(.gravity)

        // Board-game attacks.
        case .sawCharge:
            let blade = Effects.saw(color)
            blade.scale = SCNVector3(s, s, s)
            blade.position = weaponWorld
            blade.eulerAngles = SCNVector3(0, atan2(dir.x, dir.z), .pi / 2)
            blade.runAction(.repeatForever(.rotateBy(x: 0, y: 30, z: 0, duration: 0.4)))
            let contact = SCNVector3(V.x - dir.x * 0.22 * s, hit.y, V.z - dir.z * 0.22 * s)
            blade.runAction(.sequence([.wait(duration: d * 0.25), .move(to: contact, duration: d * 0.2), .wait(duration: d * 0.4), .fadeOut(duration: d * 0.15)]))
            addFX(blade, to: b)
            a.runAction(.sequence([.wait(duration: d * 0.25), .move(to: SCNVector3(V.x - dir.x * 0.42 * s, S.y, V.z - dir.z * 0.42 * s), duration: d * 0.2)]), forKey: "battle")
            playSound(.laser)
            later(b, d * 0.45, key: "battle-fx") { st in
                let sp = SCNNode()
                sp.position = contact
                let p = Effects.burst(color: NSColor(red: 1, green: 0.8, blue: 0.4, alpha: 1), count: 900, speed: 2.6 * s, size: 0.03 * s, life: 0.5)
                p.emissionDuration = d * 0.4
                p.emittingDirection = SCNVector3(-dir.x, 0.6, -dir.z)
                p.spreadingAngle = 50
                sp.addParticleSystem(p)
                st.addFX(sp, to: b)
                if b.carnage > 0 { st.splatter(b, at: V, dir: dir, big: false) }
                st.playSound(.crumble)
            }
        case .missileSwarm:
            playSound(.whoosh)
            for i in 0..<6 {
                let side = CGFloat(i % 2 == 0 ? 1 : -1) * CGFloat(i / 2 + 1) * 0.25 * s
                let mid = SCNVector3(S.x + (V.x - S.x) * 0.4 - dir.z * side, g + (1.6 + CGFloat(i) * 0.12) * s, S.z + (V.z - S.z) * 0.4 + dir.x * side)
                let target = SCNVector3(hit.x + CGFloat.random(in: -0.12...0.12) * s, hit.y, hit.z + CGFloat.random(in: -0.12...0.12) * s)
                later(b, d * 0.07 * Double(i), key: "battle-fx\(i)") { st in
                    let m = Effects.missile(color)
                    m.scale = SCNVector3(s, s, s)
                    m.position = weaponWorld
                    let up = SCNAction.move(to: mid, duration: d * 0.3); up.timingMode = .easeOut
                    let dive = SCNAction.move(to: target, duration: d * 0.18); dive.timingMode = .easeIn
                    m.runAction(.group([.sequence([up, dive, .run { [weak st] _ in DispatchQueue.main.async {
                        st?.spark(b, at: target, color: NSColor(red: 1, green: 0.55, blue: 0.15, alpha: 1), count: 80, speed: 1.6)
                        st?.playSound(.cannon) } }, .fadeOut(duration: 0.03)]),
                                        .rotateBy(x: 0, y: 8, z: 0, duration: d * 0.5)]))
                    let trail = Effects.burst(color: NSColor(white: 0.7, alpha: 1), count: 120, speed: 0.1, size: 0.05 * s, life: 0.5, gravity: false)
                    trail.emissionDuration = d * 0.5
                    trail.blendMode = .alpha
                    m.addParticleSystem(trail)
                    st.addFX(m, to: b)
                }
            }
        case .railgun:
            a.runAction(.sequence([.wait(duration: d * 0.45), .moveBy(x: -dir.x * 0.25 * s, y: 0, z: -dir.z * 0.25 * s, duration: 0.05),
                                   .moveBy(x: dir.x * 0.25 * s, y: 0, z: dir.z * 0.25 * s, duration: d * 0.3)]), forKey: "battle")
            let charge = Effects.orb(color, radius: 0.04 * s)
            charge.position = weaponWorld
            charge.runAction(.sequence([.scale(to: 3, duration: d * 0.45), .fadeOut(duration: 0.04)]))
            addFX(charge, to: b)
            playSound(.beam)
            later(b, d * 0.45, key: "battle-fx") { st in
                let beyond = SCNVector3(hit.x + dir.x * 2.5 * s, hit.y, hit.z + dir.z * 2.5 * s)
                let slug = Effects.beam(from: weaponWorld, to: beyond, color: .white, radius: 0.025 * s)
                slug.runAction(.sequence([.wait(duration: 0.08), .fadeOut(duration: d * 0.35)]))
                st.addFX(slug, to: b)
                let ring = Effects.ring(color)
                ring.position = hit
                ring.eulerAngles = SCNVector3(.pi / 2, atan2(dir.x, dir.z), 0)
                ring.scale = SCNVector3(0.2 * s, 0.2 * s, 0.2 * s)
                ring.runAction(.group([.scale(to: 2.4 * s, duration: d * 0.3), .fadeOut(duration: d * 0.3)]))
                st.addFX(ring, to: b)
                st.spark(b, at: hit, color: .white, count: 220, speed: 2.8)
                st.post?.shockwave(at: hit, on: b.driver, strength: 0.05)
                victim.runAction(.moveBy(x: dir.x * 0.2 * s, y: 0, z: dir.z * 0.2 * s, duration: 0.08), forKey: "battle-knock")
                st.playSound(.laser)
            }
        case .flamethrower:
            let flame = Effects.flameCone(NSColor(red: 1, green: 0.5, blue: 0.1, alpha: 0.85), length: 1)
            let holder = SCNNode()
            holder.position = weaponWorld
            holder.look(at: hit, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 1, 0))
            let len = max(0.3, sqrt(pow(hit.x - weaponWorld.x, 2) + pow(hit.y - weaponWorld.y, 2) + pow(hit.z - weaponWorld.z, 2)))
            flame.position = SCNVector3(0, len / 2, 0)
            flame.scale = SCNVector3(s, len, s)
            flame.eulerAngles.x = .pi
            holder.addChildNode(flame)
            holder.opacity = 0
            holder.runAction(.sequence([.wait(duration: d * 0.1), .fadeIn(duration: d * 0.1), .wait(duration: d * 0.6), .fadeOut(duration: d * 0.2)]))
            addFX(holder, to: b)
            let burn = SCNNode()
            burn.position = SCNVector3(V.x, g + 0.4 * s, V.z)
            burn.addParticleSystem(Effects.fire(size: 1.4 * s, duration: CGFloat(d * 0.9)))
            addFX(burn, to: b)
            post?.shimmer(at: hit, on: b.driver, duration: d * 1.6)
            victim.runAction(.customAction(duration: d * 0.8) { n, t in MetalFX.setEnergy(n, Double(t) / max(0.001, d * 0.8)) }, forKey: "battle-heat")
            playSound(.whoosh)
            later(b, d * 0.3, key: "battle-fx") { $0.playSound(.gravity) }
        case .harpoonYank:
            let pull = SCNVector3(S.x + dir.x * 0.5 * s, g, S.z + dir.z * 0.5 * s)
            let spear = Effects.orb(color, radius: 0.05 * s)
            spear.position = weaponWorld
            spear.runAction(.sequence([.move(to: hit, duration: d * 0.25), .move(to: SCNVector3(pull.x, hit.y, pull.z), duration: d * 0.3), .fadeOut(duration: 0.1)]))
            addFX(spear, to: b)
            let cable = SCNNode()
            cable.runAction(.customAction(duration: d * 0.6) { [weak spear] n, _ in
                guard let sp = spear?.presentation.position else { return }
                n.childNodes.forEach { $0.removeFromParentNode() }
                n.addChildNode(Effects.beam(from: weaponWorld, to: sp, color: NSColor(white: 0.8, alpha: 1), radius: 0.008 * s))
            })
            addFX(cable, to: b)
            playSound(.laser)
            victim.runAction(.sequence([.wait(duration: d * 0.25), .group([.move(to: pull, duration: d * 0.3), .rotateBy(x: 0.6, y: 0, z: 0, duration: d * 0.3)])]), forKey: "battle")
            b.victimAt = pull
            later(b, d * 0.6, key: "battle-fx") { st in
                st.spark(b, at: SCNVector3(pull.x, g + 0.4 * s, pull.z), color: color, count: 220, speed: 2.4)
                a.runAction(.sequence([.moveBy(x: 0, y: 0.3 * s, z: 0, duration: d * 0.1), .moveBy(x: 0, y: -0.3 * s, z: 0, duration: d * 0.08)]), forKey: "battle")
                st.playSound(.capture)
            }
        case .droneSwarm:
            playSound(.orbital)
            for i in 0..<10 {
                let ang = CGFloat(i) / 10 * 2 * .pi
                let orbit = SCNVector3(V.x + cos(ang) * 0.6 * s, g + (0.5 + CGFloat(i % 3) * 0.2) * s, V.z + sin(ang) * 0.6 * s)
                let mini = Effects.orb(color, radius: 0.035 * s)
                mini.position = weaponWorld
                mini.runAction(.sequence([.wait(duration: d * 0.03 * Double(i)), .move(to: orbit, duration: d * 0.35),
                                          .move(to: SCNVector3(hit.x, hit.y + CGFloat(i % 3 - 1) * 0.12 * s, hit.z), duration: d * 0.15),
                                          .fadeOut(duration: 0.03)]))
                addFX(mini, to: b)
                later(b, d * (0.53 + 0.03 * Double(i)), key: "battle-fx\(i)") { st in
                    st.spark(b, at: hit, color: color, count: 40, speed: 1.4)
                    if i % 3 == 0 { st.playSound(.pop) }
                }
            }
        }
    }

    // MARK: - Defeats

    private func defeat(_ b: Active, dir: SCNVector3, color: NSColor, duration d: Double) {
        guard battle === b else { return }
        let s = scale
        let V = b.victimAt, g = V.y
        let v = b.victim.node
        let center = SCNVector3(V.x, g + 0.55 * s, V.z)
        let vanish = SCNAction.sequence([.fadeOut(duration: d * 0.3), .run { n in n.isHidden = true }])
        carnageImpact(b, at: V, dir: dir, duration: d)
        switch b.plan.defeat {
        case .popSparks:
            v.runAction(.sequence([.scale(by: 1.25, duration: d * 0.15), .group([.scale(by: 0.008, duration: d * 0.15), .fadeOut(duration: d * 0.15)]),
                                   .run { n in n.isHidden = true }]), forKey: "battle")
            spark(b, at: center, color: color, count: 220, speed: 2.6)
            let eye = Effects.orb(color, radius: 0.07 * s)
            eye.position = center
            let away = SCNVector3(V.x + (dir.x * 1.3 + dir.z * 0.4) * s, g + 0.08 * s, V.z + (dir.z * 1.3 - dir.x * 0.4) * s)
            eye.runAction(.sequence([Effects.arc(from: center, to: away, height: 0.7 * s, duration: d * 0.5),
                                     Effects.arc(from: away, to: SCNVector3(away.x + dir.x * 0.4 * s, g + 0.07 * s, away.z + dir.z * 0.4 * s), height: 0.2 * s, duration: d * 0.25),
                                     .fadeOut(duration: d * 0.25)]))
            addFX(eye, to: b)
            playSound(.pop)
        case .springLaunch:
            let off = SCNVector3(V.x + dir.x * 4.5 * s, g + 3.2 * s, V.z + dir.z * 4.5 * s)
            v.runAction(.group([Effects.arc(from: v.position, to: off, height: 1.5 * s, duration: d * 0.85),
                                .rotateBy(x: 4 * .pi, y: 0, z: 2 * .pi, duration: d * 0.85),
                                .sequence([.wait(duration: d * 0.6), vanish])]), forKey: "battle")
            playSound(.boing)
        case .prismShatter:
            let mat = v.childNode(withName: "weapon", recursively: true)?.geometry?.firstMaterial
            for i in 0..<14 {
                let shard = Effects.block(mat, size: 0.05 * s)
                shard.position = SCNVector3(V.x, g + 1.1 * s, V.z)
                let a = CGFloat(i) / 14 * 2 * .pi
                let to = SCNVector3(V.x + cos(a) * 0.9 * s, g + 0.03 * s, V.z + sin(a) * 0.9 * s)
                shard.runAction(.sequence([.group([Effects.arc(from: shard.position, to: to, height: 0.4 * s, duration: d * 0.6),
                                                   .rotateBy(x: 6, y: 4, z: 2, duration: d * 0.6)]), .fadeOut(duration: d * 0.3)]))
                addFX(shard, to: b)
            }
            if let halo = v.childNode(withName: "halo", recursively: true) {
                let ring = Effects.ring(color)
                ring.scale = SCNVector3(0.65 * s, 0.65 * s, 0.65 * s)
                ring.position = halo.worldPosition
                let rest = SCNVector3(V.x - dir.z * 0.8 * s, g + 0.2 * s, V.z + dir.x * 0.8 * s)
                ring.runAction(.sequence([.group([.move(to: SCNVector3(halo.worldPosition.x, g + 0.2 * s, halo.worldPosition.z), duration: d * 0.3),
                                                  .rotateTo(x: .pi / 2, y: 0, z: 0, duration: d * 0.3)]),
                                          .move(to: rest, duration: d * 0.45), .fadeOut(duration: d * 0.2)]))
                addFX(ring, to: b)
                halo.isHidden = true
            }
            v.runAction(.sequence([.wait(duration: d * 0.2), vanish]), forKey: "battle")
            playSound(.shatter)
        case .blockCollapse:
            let mat = v.childNode(withName: "shell", recursively: true)?.geometry?.firstMaterial
            v.runAction(.sequence([.wait(duration: d * 0.08), .run { n in n.isHidden = true }]), forKey: "battle")
            for i in 0..<12 {
                let blk = Effects.block(mat, size: 0.16 * s)
                let gx = CGFloat(i % 3) - 1, gy = CGFloat(i / 3) * 0.17 + 0.25, gz = CGFloat((i / 3) % 2) * 0.2 - 0.1
                blk.position = SCNVector3(V.x + gx * 0.17 * s, g + gy * s, V.z + gz * s)
                let to = SCNVector3(V.x + (gx * 0.7 + CGFloat(i % 2) * 0.2 - 0.1) * s, g + 0.08 * s, V.z + (gz * 3 + dir.z * 0.3) * s)
                blk.runAction(.sequence([.wait(duration: Double(i) * 0.02 * d),
                                         .group([Effects.arc(from: blk.position, to: to, height: 0.25 * s, duration: d * 0.55),
                                                 .rotateBy(x: CGFloat(i % 3), y: 1, z: CGFloat(i % 2), duration: d * 0.55)]),
                                         .fadeOut(duration: d * 0.3)]))
                addFX(blk, to: b)
            }
            playSound(.crumble)
        case .stardustSpiral:
            let dust = SCNNode()
            dust.position = SCNVector3(V.x, g + 0.6 * s, V.z)
            dust.scale = SCNVector3(s, s, s)
            dust.addParticleSystem(Effects.stardust(color: color))
            addFX(dust, to: b)
            v.runAction(.group([.rotateBy(x: 0, y: 6 * .pi, z: 0, duration: d * 0.9), .moveBy(x: 0, y: 0.6 * s, z: 0, duration: d * 0.9),
                                .sequence([.wait(duration: d * 0.4), vanish])]), forKey: "battle")
            playSound(.dissolve)
        case .crownFall:
            if let crown = v.childNode(withName: "crown", recursively: true) {
                let c = crown.clone()
                c.position = crown.worldPosition
                c.scale = SCNVector3(s, s, s)
                let to = SCNVector3(V.x + (-dir.x * 0.6 + dir.z * 0.3) * s, g + 0.05 * s, V.z + (-dir.z * 0.6 - dir.x * 0.3) * s)
                c.runAction(.group([Effects.arc(from: c.position, to: to, height: 0.4 * s, duration: d * 0.5), .rotateBy(x: 1.4, y: 0, z: 0.6, duration: d * 0.5)]))
                c.name = "fx:crown"
                addFX(c, to: b)
                crown.isHidden = true
            }
            v.enumerateHierarchy { n, _ in
                if n.name == "eye" || n.name == "glow" { n.runAction(.sequence([.fadeOpacity(to: 0.15, duration: d * 0.3), .fadeOpacity(to: 0.7, duration: 0.08), .fadeOpacity(to: 0.05, duration: d * 0.3)])) }
            }
            let model = v.childNode(withName: "model", recursively: false) ?? v
            model.runAction(.sequence([.wait(duration: d * 0.35), .group([.rotateBy(x: 0.35, y: 0, z: 0, duration: d * 0.5),
                                                                         .moveBy(x: 0, y: -0.12, z: 0, duration: d * 0.5)])]), forKey: "battle")
            playSound(.powerDown)
        }
        gore(b, at: V, dir: dir, duration: d)
    }

    /// Kill-moment violence layered on the pair's own defeat: hit flash, screen shake, hydraulic-fluid spray, torn-off
    /// parts and a scorch mark that stays on the board. Scales with Settings › Carnage (0 = off).
    private func carnageImpact(_ b: Active, at V: SCNVector3, dir: SCNVector3, duration d: Double) {
        let level = b.carnage
        guard level > 0, battle === b else { return }
        let s = scale, g = V.y
        let center = SCNVector3(V.x, g + 0.55 * s, V.z)
        let max = level == 2

        // Hit flash.
        let flash = SCNNode()
        let light = SCNLight(); light.type = .omni; light.color = NSColor(red: 1, green: 0.5, blue: 0.25, alpha: 1)
        let peak: CGFloat = max ? 7000 : 3500
        light.intensity = peak
        flash.light = light
        flash.position = SCNVector3(V.x, g + 1.3 * s, V.z)
        flash.runAction(.customAction(duration: 0.35) { n, t in n.light?.intensity = peak * (1 - t / 0.35) })
        addFX(flash, to: b)

        // Screen shake: jolt the board and pieces (the camera is mid-move, so it stays put).
        shake(max ? 0.11 : 0.06, jolts: max ? 9 : 5)

        // Hydraulic fluid and oil, sprayed away from the attacker.
        for (color, count) in [(Effects.hydraulic, max ? 480.0 : 220.0), (Effects.oil, max ? 260.0 : 110.0)] {
            let spray = Effects.burst(color: color, count: CGFloat(count), speed: 3.2 * s, size: 0.055 * s, life: 1.1)
            spray.blendMode = .alpha
            spray.spreadingAngle = 55
            spray.emittingDirection = SCNVector3(dir.x, 0.9, dir.z)
            spray.acceleration = SCNVector3(0, -6 * s, 0)
            let n = SCNNode(); n.position = center; n.addParticleSystem(spray)
            addFX(n, to: b)
        }

        // Torn-off parts: small pieces of the victim's own geometry go flying (not the kneeling Regent).
        if !b.victimKeeps {
            var parts: [SCNNode] = []
            b.victim.node.enumerateHierarchy { n, stop in
                guard n.geometry != nil, !(n.name ?? "").hasPrefix("fx") else { return }
                let (lo, hi) = n.boundingBox
                if Swift.max(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z) * CGFloat(n.scale.x) < 0.45 { parts.append(n) }
                if parts.count >= 8 { stop.pointee = true }
            }
            let base = atan2(dir.z, dir.x)
            for (i, p) in parts.prefix(max ? 7 : 3).enumerated() {
                let c = p.clone()
                c.removeAllActions()
                c.transform = p.worldTransform
                c.name = "fx:part"
                let ang = base + CGFloat(i - 3) * 0.55
                let reach = CGFloat.random(in: 0.9...1.9) * s
                let to = SCNVector3(V.x + cos(ang) * reach, g + 0.05 * s, V.z + sin(ang) * reach)
                c.runAction(.sequence([.group([Effects.arc(from: c.position, to: to, height: CGFloat.random(in: 0.7...1.5) * s, duration: d * 0.7),
                                               .rotateBy(x: CGFloat.random(in: 4...9), y: 3, z: CGFloat(i), duration: d * 0.7)]),
                                       .wait(duration: d * 0.4), .fadeOut(duration: d * 0.3)]))
                addFX(c, to: b)
            }
        }

        // Scorch/oil mark that stays for the rest of the game, plus droplets.
        let blots = max ? 6 : 3
        for i in 0...blots {
            let r: CGFloat = i == 0 ? CGFloat.random(in: 0.26...0.38) : CGFloat.random(in: 0.04...0.1)
            let off: CGFloat = i == 0 ? 0.1 : CGFloat.random(in: 0.3...0.75)
            let a = atan2(dir.z, dir.x) + (i == 0 ? 0 : CGFloat.random(in: -0.8...0.8))
            mark(at: SCNVector3(V.x + cos(a) * off * s, g, V.z + sin(a) * off * s), radius: r * s, color: Self.stainRed, grow: d * 0.3, delay: d * 0.25)
        }

        playSound(.crumble)
        if max { playSound(.cannon) }
    }

    static let stainRed = NSColor(red: 0.16, green: 0.01, blue: 0.02, alpha: 0.82)
    static let stainOil = NSColor(red: 0.02, green: 0.018, blue: 0.015, alpha: 0.9)
    static let stainScorch = NSColor(red: 0.03, green: 0.025, blue: 0.02, alpha: 0.75)

    /// A persistent decal (oil, hydraulic fluid, scorch) on the scars layer.
    private func mark(at p: SCNVector3, radius r: CGFloat, color: NSColor, grow: Double, delay: Double = 0, rough: CGFloat = 0.12) {
        let disc = SCNNode(geometry: SCNCylinder(radius: r, height: 0.002))
        var c = color
        if darkBoard {
            c = color === Self.stainRed ? NSColor(red: 0.62, green: 0.03, blue: 0.05, alpha: 0.9)
              : (color === Self.stainScorch ? NSColor(red: 0.16, green: 0.13, blue: 0.11, alpha: 0.85) : NSColor(red: 0.2, green: 0.17, blue: 0.08, alpha: 0.92))
        }
        disc.geometry?.materials = [MetalFX.decal(c, rough: rough)]
        disc.name = "scar"
        disc.position = SCNVector3(p.x, p.y + 0.006 + CGFloat(scars.childNodes.count % 8) * 0.0004, p.z)
        disc.scale = SCNVector3(0.05, 1, 0.05)
        disc.runAction(.sequence([.wait(duration: delay), .scale(to: 1, duration: grow)]))
        scars.addChildNode(disc)
        // ponytail: cap at ~150 marks, oldest go first; a full game rarely gets there.
        while scars.childNodes.count > 150 { scars.childNodes.first?.removeFromParentNode() }
    }

    private func shake(_ amp: CGFloat, jolts n: Int) {
        var jolts: [SCNAction] = []
        for i in 0..<n {
            let f = amp * CGFloat(1 - Double(i) / 10)
            jolts.append(.move(to: SCNVector3(CGFloat.random(in: -f...f), CGFloat.random(in: -f...f) * 0.5, CGFloat.random(in: -f...f)), duration: 0.03))
        }
        jolts.append(.move(to: SCNVector3Zero, duration: 0.04))
        for node in shakeNodes { node.runAction(.sequence(jolts), forKey: "shake") }
    }

    private func victimMaterial(_ b: Active, _ name: String) -> SCNMaterial? {
        b.victim.node.childNode(withName: name, recursively: true)?.geometry?.firstMaterial
    }

    /// A small fluid splash + a blot (quick strikes, saw cuts).
    private func splatter(_ b: Active, at V: SCNVector3, dir: SCNVector3, big: Bool) {
        let s = scale
        let n = SCNNode()
        n.position = SCNVector3(V.x, V.y + 0.5 * s, V.z)
        n.addParticleSystem(Effects.fluid(Effects.hydraulic, count: big ? 380 : 160, dir: SCNVector3(dir.x, 0.8, dir.z), speed: 2.6 * s))
        addFX(n, to: b)
        mark(at: SCNVector3(V.x + dir.x * 0.3 * s, V.y, V.z + dir.z * 0.3 * s), radius: (big ? 0.22 : 0.12) * s, color: Self.stainRed, grow: 0.3, delay: 0.15)
    }

    /// The condensed kill: parts, fluid and a mark (quick strikes at Brutal/Maximum).
    private func quickGore(_ b: Active, at V: SCNVector3, dir: SCNVector3, duration d: Double) {
        splatter(b, at: V, dir: dir, big: b.carnage == 2)
        let s = scale
        let mat = victimMaterial(b, "shell")
        for i in 0..<(b.carnage == 2 ? 4 : 2) {
            let chunk = Effects.block(mat, size: 0.08 * s)
            chunk.position = SCNVector3(V.x, V.y + 0.45 * s, V.z)
            let a = atan2(dir.z, dir.x) + CGFloat(i - 2) * 0.7
            let to = SCNVector3(V.x + cos(a) * 0.9 * s, V.y + 0.04 * s, V.z + sin(a) * 0.9 * s)
            chunk.runAction(.sequence([.group([Effects.arc(from: chunk.position, to: to, height: 0.6 * s, duration: d * 0.6),
                                               .rotateBy(x: 7, y: 2, z: 3, duration: d * 0.6)]), .fadeOut(duration: d * 0.3)]))
            addFX(chunk, to: b)
        }
        if b.carnage == 2 { shake(0.05, jolts: 4) }
    }

    // MARK: - Gore (Brutal/Maximum)

    private func gore(_ b: Active, at V: SCNVector3, dir: SCNVector3, duration d: Double) {
        guard b.carnage > 0, battle === b else { return }
        var style = b.plan.gore
        if b.victimKeeps, ![.oilGeyser, .shortCircuit].contains(style) { style = .oilGeyser }
        let s = scale, g = V.y, max = b.carnage == 2
        let side = SCNVector3(-dir.z, 0, dir.x)
        switch style {
        case .tornApart:
            // The torso rips in two; halves and limbs cartwheel away trailing fluid, leaving pools where they land.
            let shell = b.victim.node.childNode(withName: "shell", recursively: true)
            for k in [-1.0, 1.0] {
                let half = SCNNode()
                if let shell {
                    let c = shell.clone()
                    c.removeAllActions()
                    c.transform = SCNMatrix4Identity
                    c.scale = SCNVector3(1, 0.55, 1)
                    half.addChildNode(c)
                }
                half.position = SCNVector3(V.x, g + 0.55 * s, V.z)
                half.scale = SCNVector3(s, s, s)
                half.name = "fx:half"
                let to = SCNVector3(V.x + (side.x * CGFloat(k) * 1.1 + dir.x * 0.5) * s, g + 0.1 * s, V.z + (side.z * CGFloat(k) * 1.1 + dir.z * 0.5) * s)
                half.runAction(.sequence([.group([Effects.arc(from: half.position, to: to, height: 0.9 * s, duration: d * 0.6),
                                                  .rotateBy(x: CGFloat(k) * 5, y: 2, z: CGFloat(k) * 4, duration: d * 0.6)]),
                                          .wait(duration: d * 0.6), .fadeOut(duration: d * 0.25)]))
                let drip = Effects.fluid(Effects.hydraulic, count: max ? 300 : 140, dir: SCNVector3(0, 1, 0), spread: 70, speed: 1.2 * s)
                drip.emissionDuration = d * 0.6
                half.addParticleSystem(drip)
                addFX(half, to: b)
                mark(at: SCNVector3(to.x, g, to.z), radius: 0.18 * s, color: Self.stainRed, grow: 0.4, delay: d * 0.6)
            }
            let trim = victimMaterial(b, "base")
            for i in 0..<(max ? 5 : 3) {
                let limb = SCNNode(geometry: SCNCapsule(capRadius: 0.03 * s, height: 0.32 * s))
                if let trim { limb.geometry?.materials = [trim] }
                limb.name = "fx:limb"
                limb.position = SCNVector3(V.x, g + 0.5 * s, V.z)
                let a = atan2(dir.z, dir.x) + CGFloat(i) * 1.3 - 2
                let to = SCNVector3(V.x + cos(a) * CGFloat.random(in: 1.0...1.8) * s, g + 0.04 * s, V.z + sin(a) * CGFloat.random(in: 1.0...1.8) * s)
                limb.runAction(.sequence([.group([Effects.arc(from: limb.position, to: to, height: CGFloat.random(in: 0.8...1.6) * s, duration: d * 0.75),
                                                  .rotateBy(x: 9, y: 4, z: 6, duration: d * 0.75)]),
                                          .wait(duration: d * 0.5), .fadeOut(duration: d * 0.25)]))
                addFX(limb, to: b)
            }
            playSound(.shatter)
        case .headRoll:
            // The head pops off, bounces, and rolls away with its eye flickering out; it leaves an oil smear.
            let holder = SCNNode()
            holder.name = "fx:head"
            holder.position = SCNVector3(V.x, g + 0.9 * s, V.z)
            holder.eulerAngles.y = atan2(dir.x + side.x * 0.6, dir.z + side.z * 0.6)
            holder.scale = SCNVector3(s, s, s)
            let head = SCNNode(geometry: SCNSphere(radius: 0.13))
            if let m = victimMaterial(b, "shell") { head.geometry?.materials = [m] }
            let eye = SCNNode(geometry: SCNSphere(radius: 0.05))
            eye.geometry?.materials = [Effects.glowMaterial(b.victim.palette.glow)]
            eye.position = SCNVector3(0, 0.02, 0.11)
            eye.runAction(.sequence([.wait(duration: d * 0.5), .repeat(.sequence([.fadeOpacity(to: 0.1, duration: 0.07), .fadeOpacity(to: 1, duration: 0.05)]), count: 5),
                                     .fadeOpacity(to: 0.05, duration: 0.3)]))
            head.addChildNode(eye)
            holder.addChildNode(head)
            let fwd = SCNVector3(dir.x + side.x * 0.6, 0, dir.z + side.z * 0.6)
            let land = SCNVector3(V.x + fwd.x * 0.8 * s, g + 0.13 * s, V.z + fwd.z * 0.8 * s)
            let stop = SCNVector3(V.x + fwd.x * 1.9 * s, g + 0.13 * s, V.z + fwd.z * 1.9 * s)
            holder.runAction(.sequence([Effects.arc(from: holder.position, to: land, height: 0.7 * s, duration: d * 0.4),
                                        Effects.arc(from: land, to: SCNVector3((land.x + stop.x) / 2, land.y, (land.z + stop.z) / 2), height: 0.2 * s, duration: d * 0.2),
                                        { let m = SCNAction.move(to: stop, duration: d * 0.6); m.timingMode = .easeOut; return m }()]))
            head.runAction(.sequence([.rotateBy(x: 3, y: 0, z: 0.5, duration: d * 0.6), .rotateBy(x: 6, y: 0, z: 0, duration: d * 0.6)]))
            let leak = Effects.fluid(Effects.oil, count: 140, dir: SCNVector3(0, 1, 0), spread: 60, speed: 0.6)
            leak.emissionDuration = d
            head.addParticleSystem(leak)
            addFX(holder, to: b)
            mark(at: SCNVector3(stop.x, g, stop.z), radius: 0.12 * s, color: Self.stainOil, grow: 0.3, delay: d * 1.1)
            mark(at: SCNVector3(land.x, g, land.z), radius: 0.08 * s, color: Self.stainOil, grow: 0.2, delay: d * 0.4)
            playSound(.boing)
        case .oilGeyser:
            // A severed line: a fountain of fluid and a wide, glossy oil pool that stays.
            for (color, count) in [(Effects.hydraulic, max ? 900.0 : 450.0), (Effects.oil, max ? 500.0 : 220.0)] {
                let n = SCNNode()
                n.position = SCNVector3(V.x, g + 0.6 * s, V.z)
                let f = Effects.fluid(color, count: CGFloat(count), dir: SCNVector3(0, 1, 0), spread: 14, speed: 3.8 * s)
                f.emissionDuration = d * 0.9
                f.acceleration = SCNVector3(0, -9 * s, 0)
                n.addParticleSystem(f)
                addFX(n, to: b)
            }
            mark(at: V, radius: (max ? 0.55 : 0.4) * s, color: Self.stainOil, grow: d, delay: d * 0.2, rough: 0.05)
            mark(at: SCNVector3(V.x + dir.x * 0.4 * s, g, V.z + dir.z * 0.4 * s), radius: 0.25 * s, color: Self.stainRed, grow: d * 0.8, delay: d * 0.3)
            playSound(.whoosh)
        case .burningWreck:
            // The fuel cell goes: a fireball, then a burning, smoking hulk; the scorch mark stays.
            let ball = SCNNode()
            ball.position = SCNVector3(V.x, g + 0.5 * s, V.z)
            ball.addParticleSystem(Effects.burst(color: NSColor(red: 1, green: 0.55, blue: 0.1, alpha: 1), count: max ? 700 : 350, speed: 1.6 * s, size: 0.14 * s, life: 0.6, gravity: false))
            addFX(ball, to: b)
            let hulk = SCNNode()
            hulk.position = SCNVector3(V.x, g + 0.15 * s, V.z)
            hulk.addParticleSystem(Effects.fire(size: 1.6 * s))
            hulk.addParticleSystem(Effects.smoke(size: 1.4 * s))
            let glow = SCNLight(); glow.type = .omni; glow.color = NSColor(red: 1, green: 0.45, blue: 0.1, alpha: 1); glow.intensity = 1600
            glow.attenuationEndDistance = 3 * s
            hulk.light = glow
            hulk.runAction(.repeatForever(.customAction(duration: 0.2) { n, _ in n.light?.intensity = CGFloat.random(in: 1100...2100) }))
            addFX(hulk, to: b)
            post?.shockwave(at: ball.position, on: b.driver, strength: 0.04)
            post?.shimmer(at: hulk.position, on: b.driver, duration: d * 2)
            mark(at: V, radius: 0.42 * s, color: Self.stainScorch, grow: d * 0.5, delay: d * 0.1, rough: 0.8)
            shake(0.08, jolts: 6)
            playSound(.cannon)
        case .meltdown:
            // Overheats: burns away from glowing edges into a slag puddle that cools to black.
            b.victim.node.runAction(.group([MetalFX.dissolve(b.victim.node, duration: d * 0.9),
                                            .customAction(duration: d * 0.5) { n, t in MetalFX.setEnergy(n, Double(t) * 2) }]), forKey: "battle-melt")
            let slag = SCNNode(geometry: SCNCylinder(radius: 0.32 * s, height: 0.01))
            let m = MetalFX.decal(NSColor(red: 0.2, green: 0.05, blue: 0.0, alpha: 1), rough: 0.3)
            m.emission.contents = NSColor(red: 1, green: 0.4, blue: 0.05, alpha: 1)
            slag.geometry?.materials = [m]
            slag.position = SCNVector3(V.x, g + 0.008, V.z)
            slag.scale = SCNVector3(0.05, 1, 0.05)
            slag.name = "scar"
            slag.runAction(.sequence([.wait(duration: d * 0.3), .scale(to: 1, duration: d * 0.6),
                                      .customAction(duration: 2.5) { n, t in
                                          n.geometry?.firstMaterial?.emission.intensity = Swift.max(0, 1 - t / 2.5) }]))
            scars.addChildNode(slag)
            let fumes = SCNNode()
            fumes.position = SCNVector3(V.x, g + 0.1 * s, V.z)
            fumes.addParticleSystem(Effects.smoke(size: s))
            addFX(fumes, to: b)
            post?.shimmer(at: SCNVector3(V.x, g + 0.4 * s, V.z), on: b.driver, duration: d * 1.4)
            playSound(.dissolve)
        case .shrapnelStorm:
            // Detonates: a white flash, a shockwave and hot shrapnel; some of it stays embedded in the board.
            let mat = victimMaterial(b, "base") ?? victimMaterial(b, "shell")
            let n = max ? 26 : 14
            for i in 0..<n {
                let shard = Effects.block(mat, size: 0.035 * s)
                shard.position = SCNVector3(V.x, g + 0.5 * s, V.z)
                let a = CGFloat(i) / CGFloat(n) * 2 * .pi + CGFloat.random(in: -0.2...0.2)
                let reach = CGFloat.random(in: 0.7...2.4) * s
                let to = SCNVector3(V.x + cos(a) * reach, g + 0.02 * s, V.z + sin(a) * reach)
                shard.runAction(.group([Effects.arc(from: shard.position, to: to, height: CGFloat.random(in: 0.1...0.6) * s, duration: d * 0.35),
                                        .rotateBy(x: 9, y: 5, z: 7, duration: d * 0.35)]))
                addFX(shard, to: b)
                if i % 3 == 0 {
                    let stuck = Effects.block(mat, size: 0.03 * s)
                    stuck.position = to
                    stuck.eulerAngles = SCNVector3(0.6, a, 0.4)
                    stuck.opacity = 0
                    stuck.name = "scar"
                    stuck.runAction(.sequence([.wait(duration: d * 0.35), .fadeIn(duration: 0.01)]))
                    scars.addChildNode(stuck)
                }
            }
            spark(b, at: SCNVector3(V.x, g + 0.5 * s, V.z), color: .white, count: 260, speed: 3.2)
            post?.shockwave(at: SCNVector3(V.x, g + 0.4 * s, V.z), on: b.driver, strength: 0.06)
            mark(at: V, radius: 0.3 * s, color: Self.stainScorch, grow: 0.2, rough: 0.8)
            shake(0.12, jolts: 8)
            playSound(.cannon)
        case .shortCircuit:
            // Arcs crawl over it, it convulses, then the capacitors blow.
            let blue = NSColor(red: 0.5, green: 0.8, blue: 1, alpha: 1)
            for i in 0..<8 {
                later(b, d * 0.07 * Double(i), key: "battle-arc\(i)") { st in
                    let a = SCNVector3(V.x + CGFloat.random(in: -0.25...0.25) * s, g + CGFloat.random(in: 0.2...1.0) * s, V.z + CGFloat.random(in: -0.25...0.25) * s)
                    let c = SCNVector3(V.x + CGFloat.random(in: -0.3...0.3) * s, g + CGFloat.random(in: 0.1...1.1) * s, V.z + CGFloat.random(in: -0.3...0.3) * s)
                    let bolt = Effects.bolt(from: a, to: c, color: blue, jitter: 0.1 * s)
                    bolt.runAction(.sequence([.wait(duration: 0.07), .fadeOut(duration: 0.05)]))
                    st.addFX(bolt, to: b)
                    if i % 2 == 0 { st.playSound(.click) }
                }
            }
            let model = b.victim.node.childNode(withName: "model", recursively: false) ?? b.victim.node
            model.runAction(.repeat(.sequence([.rotateBy(x: 0.12, y: 0, z: -0.15, duration: 0.04), .rotateBy(x: -0.12, y: 0, z: 0.15, duration: 0.04)]), count: 6),
                            forKey: "battle-twitch")
            later(b, d * 0.55, key: "battle-blow") { st in
                st.spark(b, at: SCNVector3(V.x, g + 0.6 * s, V.z), color: blue, count: 300, speed: 2.8)
                st.mark(at: V, radius: 0.22 * s, color: Self.stainScorch, grow: 0.2, rough: 0.8)
                st.playSound(.pop)
            }
        }
    }

    // MARK: - Settle / end

    private func settle(_ b: Active, duration d: Double) {
        guard battle === b else { return }
        let s = scale
        let a = b.attacker.node
        MetalFX.setEnergy(a, 0)
        let move = SCNAction.move(to: b.target, duration: d * 0.6)
        move.timingMode = .easeInEaseOut
        let flourish: SCNAction
        let model = a.childNode(withName: "model", recursively: false) ?? a
        switch b.plan.flourish {
        case .spin: flourish = .run { _ in model.runAction(.rotateBy(x: 0, y: 2 * .pi, z: 0, duration: d * 0.4)) }
        case .hop: flourish = .sequence([.moveBy(x: 0, y: 0.25 * s, z: 0, duration: d * 0.2), .moveBy(x: 0, y: -0.25 * s, z: 0, duration: d * 0.2)])
        case .salute: flourish = .run { _ in model.runAction(.sequence([.rotateBy(x: 0.3, y: 0, z: 0, duration: d * 0.2), .rotateBy(x: -0.3, y: 0, z: 0, duration: d * 0.2)])) }
        case .glowPulse: flourish = .run { _ in model.runAction(.sequence([.scale(to: 1.15, duration: d * 0.2), .scale(to: 1, duration: d * 0.2)])) }
        case .orbitLap: flourish = .run { _ in model.runAction(.rotateBy(x: 0, y: -2 * .pi, z: 0, duration: d * 0.4)) }
        case .stomp: flourish = .run { _ in model.runAction(.sequence([.scale(to: 0.88, duration: d * 0.1), .scale(to: 1, duration: d * 0.1),
                                                                       .scale(to: 0.88, duration: d * 0.1), .scale(to: 1, duration: d * 0.1)])) }
        }
        a.runAction(.sequence([move, flourish, .rotateTo(x: 0, y: b.attacker.yaw, z: 0, duration: 0.01)]), forKey: "battle")
        playSound(b.plan.victim == .king ? .victory : .select)
    }

    /// Skips the running battle: final state immediately, completion called once.
    func skip() {
        guard battle != nil else { return }
        endBattle()
    }

    private func endBattle() {
        guard let b = battle else { return }
        battle = nil
        for n in shakeNodes { n.removeAction(forKey: "shake"); n.position = SCNVector3Zero }
        b.driver.removeAllActions()
        b.driver.removeFromParentNode()
        for n in b.fx { n.removeAllActions(); n.removeFromParentNode() }
        post?.reset()
        camera?.motionBlurIntensity = 0
        camera?.wantsDepthOfField = false
        for n in [b.attacker.node, b.victim.node] {
            for key in ["battle", "battle-turn", "battle-heat", "battle-melt", "battle-knock"] { n.removeAction(forKey: key) }
            n.enumerateChildNodes { c, _ in c.removeAction(forKey: "battle"); c.removeAction(forKey: "battle-twitch") }
        }
        if let m = b.attacker.node.childNode(withName: "model", recursively: false) {
            m.removeAllActions(); m.scale = SCNVector3(1, 1, 1); m.eulerAngles = SCNVector3Zero; m.position = SCNVector3Zero
            PieceFactory.addIdle(b.plan.attacker, m)
        }
        MetalFX.resetRobot(b.attacker.node)
        b.attacker.node.childNode(withName: "sats", recursively: true)?.opacity = 1
        b.attacker.node.position = b.target
        b.attacker.node.eulerAngles = SCNVector3(0, b.attacker.yaw, 0)
        b.attacker.node.opacity = 1
        let rs = b.victim.restScale
        switch b.fate {
        case .kneels:
            b.victim.node.removeAllActions()
            b.victim.node.scale = SCNVector3(rs, rs, rs)
            b.victim.node.opacity = 1
            b.victim.node.isHidden = false
            b.victim.node.position = SCNVector3(b.victim.node.position.x, b.victimAt.y, b.victim.node.position.z)
            MetalFX.resetRobot(b.victim.node)
            if let model = b.victim.node.childNode(withName: "model", recursively: false) {
                model.removeAllActions()
                model.eulerAngles = SCNVector3(0.35, 0, 0)
                model.position = SCNVector3(0, -0.12, 0)
            }
            b.victim.node.childNode(withName: "crown", recursively: true)?.isHidden = true
        case .survives:
            b.victim.node.removeAllActions()
            b.victim.node.scale = SCNVector3(rs, rs, rs)
            b.victim.node.opacity = 1
            b.victim.node.isHidden = false
            b.victim.node.eulerAngles = SCNVector3(0, b.victim.yaw, 0)
            MetalFX.resetRobot(b.victim.node)
            if let model = b.victim.node.childNode(withName: "model", recursively: false) {
                model.removeAllActions(); model.eulerAngles = SCNVector3Zero; model.position = SCNVector3Zero; model.scale = SCNVector3(1, 1, 1)
                PieceFactory.addIdle(b.victim.kind, model)
            }
        case .destroyed:
            b.victim.node.removeAllActions()
            b.victim.node.removeFromParentNode()
        }
        restoreCamera()
        let c = b.completion
        b.completion = nil
        c?()
    }
}
