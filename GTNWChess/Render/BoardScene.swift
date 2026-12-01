//
//  BoardScene.swift
//  GTNW Chess
//
//  The 3D board (SceneKit): a deep-space board with lunar-silver and indigo tiles, faction rim lights, the robot
//  pieces, square highlights, an orbiting camera, ordinary move animation and the capture battles (executing a
//  `BattlePlan`). Battles are skippable at any moment and scale with the speed setting.
//

@preconcurrency import SceneKit
import AppKit

@MainActor
final class BoardScene {
    let scene = SCNScene()
    let cameraNode = SCNNode()
    let boardNode = SCNNode()
    let piecesNode = SCNNode()
    /// Persistent oil/scorch marks from kills; wiped when the board is back to a full set.
    let scarsNode = SCNNode()
    private(set) var pieces: [Square: SCNNode] = [:]
    private var overlays: [SCNNode] = []
    private var dots: [SCNNode] = []
    private(set) var flipped = false
    var cameraYaw: CGFloat = 0
    var cameraPitch: CGFloat = 0.92
    var cameraDistance: CGFloat = 11.5
    var playSound: (SFX) -> Void = { SoundPlayer.shared.play($0) }

    /// The capture-battle machinery (shared with the Board Games window).
    private(set) var stage: BattleStage!
    var battleActive: Bool { stage.isActive }
    /// The full-screen Metal pass, when the view has one (Ultra).
    private(set) var post: PostFX?

    init() {
        build()
        stage = BattleStage(scene: scene, shakeNodes: [boardNode, piecesNode, scarsNode], scars: scarsNode,
                            playSound: { [weak self] in self?.playSound($0) })
        stage.moveCamera = { [weak self] p, t, d in self?.moveCamera(to: p, lookAt: t, duration: d) }
        stage.restoreCamera = { [weak self] in self?.placeCamera(animated: true, duration: 0.45) }
        stage.camera = cameraNode.camera
    }

    /// Hooks a view up to the scene at the current quality: frame rate, MSAA, camera post-processing, shadows, the
    /// post-process technique, and shader pre-compilation (so the first battle doesn't hitch).
    func attach(_ view: SCNView, quality q: RenderQuality = .current) {
        q.configure(view)
        if let cam = cameraNode.camera {
            q.configure(cam, arcade: false)
            cam.bloomIntensity = 0.6; cam.bloomThreshold = 0.8; cam.bloomBlurRadius = 6
        }
        if let key = scene.rootNode.childNode(withName: "key", recursively: false)?.light { q.configure(shadow: key) }
        stage.quality = q
        post = q.postProcess ? PostFX(scanlines: false) : nil
        post?.renderer = view
        view.technique = post?.technique
        stage.post = post
        // Idle boards render on demand (SceneKit still redraws while actions and particles run); battles force it.
        view.rendersContinuously = false
        stage.onActivity = { [weak view] on in view?.rendersContinuously = on }
        let samples = PieceKind.allCases.flatMap { k in [Side.white, .black].map { PieceFactory.make(k, $0) } }
        view.prepare(samples + [scene.rootNode], completionHandler: nil)
    }

    // MARK: - Geometry helpers

    static func point(_ s: Square, y: CGFloat = 0) -> SCNVector3 {
        SCNVector3(CGFloat(Sq.file(s)) - 3.5, y, 3.5 - CGFloat(Sq.rank(s)))
    }

    static func baseYaw(_ side: Side) -> CGFloat { side == .white ? .pi : 0 }

    // MARK: - Build

    private func build() {
        scene.background.contents = Self.starfield()
        scene.lightingEnvironment.contents = MetalFX.environmentMap() ?? NSColor(red: 0.18, green: 0.16, blue: 0.26, alpha: 1)
        scene.lightingEnvironment.intensity = 1.1
        scene.rootNode.addChildNode(boardNode)
        scene.rootNode.addChildNode(piecesNode)
        scene.rootNode.addChildNode(scarsNode)

        let camera = SCNCamera()
        camera.fieldOfView = 38
        camera.zNear = 0.1
        camera.zFar = 200
        camera.wantsHDR = true
        camera.bloomIntensity = 0.6
        camera.bloomThreshold = 0.8
        camera.bloomBlurRadius = 6
        camera.wantsExposureAdaptation = false
        camera.vignettingIntensity = 0.4
        cameraNode.camera = camera
        cameraNode.name = "camera"
        scene.rootNode.addChildNode(cameraNode)
        placeCamera(animated: false)

        let key = SCNLight()
        key.type = .directional
        key.intensity = 1400
        key.castsShadow = true
        key.shadowMode = .deferred
        key.shadowSampleCount = 8
        key.shadowRadius = 3
        key.shadowColor = NSColor.black.withAlphaComponent(0.55)
        key.orthographicScale = 7
        let keyNode = SCNNode(); keyNode.light = key; keyNode.name = "key"
        keyNode.eulerAngles = SCNVector3(-1.0, 0.5, 0)
        scene.rootNode.addChildNode(keyNode)
        let amb = SCNLight(); amb.type = .ambient; amb.intensity = 260; amb.color = NSColor(red: 0.55, green: 0.55, blue: 0.75, alpha: 1)
        let ambNode = SCNNode(); ambNode.light = amb
        scene.rootNode.addChildNode(ambNode)
        for (side, pos) in [(Side.white, SCNVector3(0, 3, 7)), (.black, SCNVector3(0, 3, -7))] {
            let l = SCNLight(); l.type = .omni; l.intensity = 900
            l.color = FactionPalette.of(side).glow
            l.attenuationStartDistance = 2; l.attenuationEndDistance = 14
            let n = SCNNode(); n.light = l; n.position = pos
            scene.rootNode.addChildNode(n)
        }

        let light = PieceFactory.material(NSColor(red: 0.70, green: 0.74, blue: 0.84, alpha: 1), metal: 0.55, rough: 0.25)
        let dark = PieceFactory.material(NSColor(red: 0.10, green: 0.10, blue: 0.22, alpha: 1), metal: 0.6, rough: 0.22)
        for s in 0..<64 {
            let tile = SCNBox(width: 0.98, height: 0.12, length: 0.98, chamferRadius: 0.02)
            tile.materials = [Sq.isDark(s) ? dark : light]
            let n = SCNNode(geometry: tile)
            n.name = "tile:\(s)"
            n.position = Self.point(s, y: -0.06)
            boardNode.addChildNode(n)

            let ov = SCNPlane(width: 0.96, height: 0.96)
            ov.materials = [Effects.glowMaterial(.clear)]
            MetalFX.hologram(ov.materials[0])
            let o = SCNNode(geometry: ov)
            o.eulerAngles.x = -.pi / 2
            o.position = Self.point(s, y: 0.004)
            o.isHidden = true
            o.name = "overlay:\(s)"
            boardNode.addChildNode(o)
            overlays.append(o)

            let d = SCNCylinder(radius: 0.13, height: 0.01)
            d.materials = [Effects.glowMaterial(NSColor(red: 0.35, green: 0.95, blue: 1, alpha: 0.85))]
            let dn = SCNNode(geometry: d)
            dn.position = Self.point(s, y: 0.01)
            dn.isHidden = true
            dn.name = "dot:\(s)"
            boardNode.addChildNode(dn)
            dots.append(dn)
        }
        // Frame with an emissive inner rim and coordinates.
        let frameMat = PieceFactory.material(NSColor(red: 0.07, green: 0.06, blue: 0.12, alpha: 1), metal: 0.8, rough: 0.3)
        let frame = SCNBox(width: 8.9, height: 0.16, length: 8.9, chamferRadius: 0.08)
        frame.materials = [frameMat]
        let fn = SCNNode(geometry: frame); fn.position = SCNVector3(0, -0.1, 0); fn.name = "frame"
        boardNode.addChildNode(fn)
        for (i, edge) in [(8.1, 0.03), (0.03, 8.1)].enumerated() {
            for sign in [-1.0, 1.0] {
                let b = SCNBox(width: edge.0, height: 0.02, length: edge.1, chamferRadius: 0)
                b.materials = [Effects.glowMaterial(i == 0 ? FactionPalette.of(sign > 0 ? .white : .black).glow
                                                           : NSColor(red: 0.5, green: 0.4, blue: 1, alpha: 1))]
                let n = SCNNode(geometry: b)
                n.position = i == 0 ? SCNVector3(0, 0.01, CGFloat(sign) * 4.04) : SCNVector3(CGFloat(sign) * 4.04, 0.01, 0)
                boardNode.addChildNode(n)
            }
        }
        let labelMat = Effects.glowMaterial(NSColor(red: 0.7, green: 0.75, blue: 0.95, alpha: 0.9))
        for i in 0..<8 {
            for (text, pos) in [(String(UnicodeScalar(UInt8(97 + i))), SCNVector3(CGFloat(i) - 3.5, 0.0, 4.28)),
                                (String(i + 1), SCNVector3(-4.28, 0.0, 3.5 - CGFloat(i)))] {
                let t = SCNText(string: text, extrusionDepth: 0.01)
                t.font = NSFont.systemFont(ofSize: 0.24, weight: .semibold)
                t.flatness = 0.02
                t.materials = [labelMat]
                let n = SCNNode(geometry: t)
                let (minB, maxB) = n.boundingBox
                n.pivot = SCNMatrix4MakeTranslation((maxB.x + minB.x) / 2, (maxB.y + minB.y) / 2, 0)
                n.eulerAngles.x = -.pi / 2
                n.position = pos
                n.name = "label"
                boardNode.addChildNode(n)
            }
        }
    }

    static func starfield() -> NSImage {
        let w = 1024, h = 512
        let img = NSImage(size: NSSize(width: w, height: h))
        img.lockFocus()
        NSGradient(colors: [NSColor(red: 0.02, green: 0.02, blue: 0.06, alpha: 1), NSColor(red: 0.07, green: 0.03, blue: 0.14, alpha: 1),
                            NSColor(red: 0.02, green: 0.02, blue: 0.05, alpha: 1)])?.draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: 90)
        var rng = Synth.Noise(state: 0xC0FFEE)
        for _ in 0..<700 {
            let x = CGFloat((rng.next() + 1) / 2) * CGFloat(w), y = CGFloat((rng.next() + 1) / 2) * CGFloat(h)
            let r = CGFloat(abs(rng.next())) * 1.3 + 0.3
            NSColor(white: 1, alpha: CGFloat(abs(rng.next())) * 0.8 + 0.2).setFill()
            NSBezierPath(ovalIn: NSRect(x: x, y: y, width: r, height: r)).fill()
        }
        // A distant nova bloom.
        NSGradient(colors: [NSColor(red: 1, green: 0.75, blue: 0.4, alpha: 0.35), NSColor(red: 0.5, green: 0.2, blue: 0.9, alpha: 0.12), .clear])?
            .draw(in: NSBezierPath(ovalIn: NSRect(x: 620, y: 300, width: 260, height: 160)), relativeCenterPosition: .zero)
        img.unlockFocus()
        return img
    }

    // MARK: - Camera

    func placeCamera(animated: Bool, duration: Double = 0.6) {
        let yaw = cameraYaw + (flipped ? .pi : 0)
        let d = cameraDistance
        let pos = SCNVector3(sin(yaw) * cos(cameraPitch) * d, sin(cameraPitch) * d, cos(yaw) * cos(cameraPitch) * d)
        moveCamera(to: pos, lookAt: SCNVector3(0, -0.3, 0), duration: animated ? duration : 0)
    }

    /// Moves the camera with an explicit action (eased position, slerped orientation). Implicit SCNTransaction
    /// animations on the camera could leave its presentation stuck at the battle pose.
    func moveCamera(to pos: SCNVector3, lookAt target: SCNVector3, duration: Double) {
        let goal = SCNNode()
        goal.position = pos
        goal.look(at: target)
        let p1 = goal.simdPosition, q1 = goal.simdOrientation
        cameraNode.removeAction(forKey: "camera")
        guard duration > 0 else { cameraNode.simdPosition = p1; cameraNode.simdOrientation = q1; return }
        let p0 = cameraNode.presentation.simdPosition, q0 = cameraNode.presentation.simdOrientation
        cameraNode.simdPosition = p0
        cameraNode.simdOrientation = q0
        let move = SCNAction.customAction(duration: duration) { n, t in
            let x = Float(min(1, max(0, t / CGFloat(duration))))
            let e = x * x * (3 - 2 * x)
            n.simdPosition = simd_mix(p0, p1, SIMD3<Float>(repeating: e))
            n.simdOrientation = simd_slerp(q0, q1, e)
        }
        cameraNode.runAction(.sequence([move, .run { n in n.simdPosition = p1; n.simdOrientation = q1 }]), forKey: "camera")
    }

    func setFlipped(_ f: Bool, animated: Bool) {
        flipped = f
        placeCamera(animated: animated, duration: 0.9)
    }

    func orbit(dx: CGFloat, dy: CGFloat) {
        cameraYaw -= dx * 0.008
        cameraPitch = min(1.45, max(0.35, cameraPitch + dy * 0.006))
        placeCamera(animated: false)
    }

    func zoom(_ delta: CGFloat) {
        cameraDistance = min(17, max(7, cameraDistance - delta * 0.08))
        placeCamera(animated: false)
    }

    func resetCamera() {
        cameraYaw = 0; cameraPitch = 0.92; cameraDistance = 11.5
        placeCamera(animated: true)
    }

    // MARK: - Pieces

    /// Makes the scene match `position` (used at load, undo, and after every move as a safety net).
    func sync(_ position: Position) {
        guard !stage.isActive else { return }
        if (0..<64).filter({ position.piece(at: $0) != nil }).count == 32 {   // full set = new game or undone to start
            scarsNode.childNodes.forEach { $0.removeFromParentNode() }
        }
        for s in 0..<64 {
            let want = position.piece(at: s)
            if let node = pieces[s] {
                if node.name != want.map(Self.nodeName) {
                    node.removeFromParentNode()
                    pieces[s] = nil
                } else {
                    node.position = Self.point(s)
                    node.eulerAngles.y = Self.baseYaw(want!.side)
                    node.opacity = 1
                    node.scale = SCNVector3(1, 1, 1)
                    continue
                }
            }
            if let p = want {
                let n = PieceFactory.make(p.kind, p.side)
                n.position = Self.point(s)
                n.eulerAngles.y = Self.baseYaw(p.side)
                piecesNode.addChildNode(n)
                pieces[s] = n
            }
        }
        // Any orphan nodes (e.g. after a skipped battle) go.
        let live = Set(pieces.values.map { ObjectIdentifier($0) })
        for n in piecesNode.childNodes where !live.contains(ObjectIdentifier(n)) { n.removeFromParentNode() }
    }

    static func nodeName(_ p: Piece) -> String { "piece:\(p.kind.name):\(p.side.name)" }

    func square(of node: SCNNode) -> Square? {
        var n: SCNNode? = node
        while let cur = n {
            if let name = cur.name {
                if name.hasPrefix("tile:") || name.hasPrefix("overlay:") || name.hasPrefix("dot:") {
                    return Int(name.split(separator: ":")[1])
                }
                if name.hasPrefix("piece:") { return pieces.first { $0.value === cur }?.key }
            }
            n = cur.parent
        }
        return nil
    }

    // MARK: - Highlights

    struct Highlights: Equatable {
        var selected: Square?
        var targets: [Square] = []
        var lastMove: Move?
        var check: Square?
        var hint: Move?
        var threatened: [Square] = []
    }

    private(set) var highlights = Highlights()

    func setHighlights(_ h: Highlights) {
        highlights = h
        var colors: [Square: NSColor] = [:]
        for s in h.threatened { colors[s] = NSColor(red: 1, green: 0.35, blue: 0.2, alpha: 0.28) }
        if let m = h.lastMove {
            colors[m.from] = NSColor(red: 1, green: 0.72, blue: 0.25, alpha: 0.22)
            colors[m.to] = NSColor(red: 1, green: 0.72, blue: 0.25, alpha: 0.35)
        }
        if let m = h.hint {
            colors[m.from] = NSColor(red: 0.3, green: 1, blue: 0.5, alpha: 0.35)
            colors[m.to] = NSColor(red: 0.3, green: 1, blue: 0.5, alpha: 0.55)
        }
        if let s = h.selected { colors[s] = NSColor(red: 1, green: 0.85, blue: 0.3, alpha: 0.55) }
        if let c = h.check { colors[c] = NSColor(red: 1, green: 0.1, blue: 0.2, alpha: 0.6) }
        for s in 0..<64 {
            if let c = colors[s] {
                overlays[s].geometry?.firstMaterial?.diffuse.contents = c
                overlays[s].geometry?.firstMaterial?.emission.contents = c
                overlays[s].isHidden = false
            } else {
                overlays[s].isHidden = true
            }
            dots[s].isHidden = !h.targets.contains(s)
        }
    }

    var visibleOverlayCount: Int { overlays.filter { !$0.isHidden }.count }
    var visibleDotCount: Int { dots.filter { !$0.isHidden }.count }

    // MARK: - Moves

    /// Animates a played move from `before` to `after`. Captures run a battle unless disabled.
    func animate(_ pm: PlayedMove, before: Position, after: Position, prefs: AnimationPrefs, completion: @escaping () -> Void) {
        let m = pm.move
        guard let mover = pieces[m.from] else { sync(after); completion(); return }
        let speed = max(0.1, prefs.speed)
        if pm.captured != nil, prefs.battlesEnabled {
            let victimSq = m.isEnPassant ? m.to + (pm.side == .white ? -8 : 8) : m.to
            if let victim = pieces[victimSq] {
                let plan = BattlePlan.make(attacker: pm.movedKind, victim: pm.captured!)
                runBattle(plan, attacker: mover, victim: victim, from: m.from, to: m.to, attackerSide: pm.side,
                          victimKeeps: false, prefs: prefs) { [weak self] in
                    guard let self else { return }
                    self.pieces[victimSq] = nil
                    self.pieces[m.from] = nil
                    self.pieces[m.to] = mover
                    self.finishMove(pm, after: after, speed: speed, completion: completion)
                }
                return
            }
        }
        if pm.captured != nil {
            let victimSq = m.isEnPassant ? m.to + (pm.side == .white ? -8 : 8) : m.to
            if let v = pieces[victimSq] {
                v.runAction(.sequence([.group([.scale(to: 0.01, duration: 0.18 / speed), .fadeOut(duration: 0.18 / speed)]), .removeFromParentNode()]))
                pieces[victimSq] = nil
            }
            playSound(.capture)
        } else {
            playSound(.move)
        }
        let dest = Self.point(m.to)
        let dur = 0.32 / speed
        let travel: SCNAction = pm.movedKind == .knight ? Effects.arc(from: mover.position, to: dest, height: 0.8, duration: dur)
                                                        : .move(to: dest, duration: dur)
        travel.timingMode = .easeInEaseOut
        pieces[m.from] = nil
        pieces[m.to] = mover
        if m.isCastle {
            let (rf, rt) = Self.castleRook(m.to)
            if let rook = pieces[rf] {
                pieces[rf] = nil
                pieces[rt] = rook
                rook.runAction(.sequence([.wait(duration: dur * 0.3), .move(to: Self.point(rt), duration: dur)]))
            }
        }
        mover.runAction(travel) { [weak self] in
            DispatchQueue.main.async { self?.finishMove(pm, after: after, speed: speed, completion: completion) }
        }
    }

    static func castleRook(_ kingTo: Square) -> (Square, Square) {
        switch kingTo {
        case 6: return (7, 5)
        case 2: return (0, 3)
        case 62: return (63, 61)
        default: return (56, 59)
        }
    }

    private func finishMove(_ pm: PlayedMove, after: Position, speed: Double, completion: @escaping () -> Void) {
        if let promo = pm.move.promotion, let old = pieces[pm.move.to] {
            let n = PieceFactory.make(promo, pm.side)
            n.position = old.position
            n.eulerAngles.y = Self.baseYaw(pm.side)
            n.scale = SCNVector3(0.01, 0.01, 0.01)
            old.removeFromParentNode()
            piecesNode.addChildNode(n)
            pieces[pm.move.to] = n
            let fx = SCNNode()
            fx.position = SCNVector3(n.position.x, 0.5, n.position.z)
            fx.addParticleSystem(Effects.burst(color: FactionPalette.of(pm.side).glow, count: 220, speed: 1.5, gravity: false))
            piecesNode.addChildNode(fx)
            fx.runAction(.sequence([.wait(duration: 1.2), .removeFromParentNode()]))
            n.runAction(.scale(to: 1, duration: 0.35 / speed))
            playSound(.orbital)
        }
        if pm.isCheck { playSound(.check) }
        sync(after)
        completion()
    }

    // MARK: - Battles

    /// Runs the checkmate finale: the mating piece "defeats" the Regent, who kneels and stays on the board.
    func checkmateFinale(attackerSquare: Square, kingSquare: Square, attackerKind: PieceKind, attackerSide: Side,
                         prefs: AnimationPrefs, completion: @escaping () -> Void) {
        guard prefs.battlesEnabled, let a = pieces[attackerSquare], let k = pieces[kingSquare] else { completion(); return }
        let plan = BattlePlan.make(attacker: attackerKind, victim: .king)
        runBattle(plan, attacker: a, victim: k, from: attackerSquare, to: kingSquare, attackerSide: attackerSide,
                  victimKeeps: true, prefs: prefs, returnHome: true, completion: completion)
    }

    func runBattle(_ plan: BattlePlan, attacker: SCNNode, victim: SCNNode, from: Square, to: Square, attackerSide: Side,
                   victimKeeps: Bool, prefs: AnimationPrefs, returnHome: Bool = false, completion: @escaping () -> Void) {
        stage.run(plan, attacker: .init(node: attacker, kind: plan.attacker, palette: .of(attackerSide), yaw: Self.baseYaw(attackerSide)),
                  victim: .init(node: victim, kind: plan.victim, palette: .of(attackerSide.opposite), yaw: Self.baseYaw(attackerSide.opposite)),
                  victimAt: Self.point(to), fate: victimKeeps ? .kneels : .destroyed, returnHome: returnHome, prefs: prefs, completion: completion)
    }

    /// Skips the running battle: final state immediately, completion called once.
    func skipBattle() { stage.skip() }
}
