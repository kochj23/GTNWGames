//
//  ArcadeBoardView.swift
//  GTNW Chess — one SceneKit renderer for every BoardGameKind, in the GTNW vector-map look: a navy board whose
//  grid glows neon cyan through the gaps, the chess mode's robot pieces (PieceFactory, one faction per seat,
//  picked by `rank`), HDR bloom, IBL from the war-room environment, soft shadows and the Metal post pass.
//  Moves animate (ArcadeBoardMotion.swift) and captures run the chess battles through BattleStage; card cells
//  render as 3D playing cards on a felt table (ArcadeCards.swift). Click to select/move (or skip an animation),
//  drag to orbit, scroll to zoom. The sidebar move list is the keyboard/VoiceOver path.
//

@preconcurrency import SceneKit
import SwiftUI

/// The board's SCNView: Space or Esc skips a running animation.
final class ArcadeSCNView: SCNView {
    var onSkip: () -> Void = {}
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " || event.keyCode == 53 { onSkip(); return }
        super.keyDown(with: event)
    }
}

struct ArcadeBoardView: NSViewRepresentable {
    @ObservedObject var controller: ArcadeController

    func makeCoordinator() -> Coordinator { Coordinator(controller) }

    func makeNSView(context: Context) -> ArcadeSCNView {
        let v = ArcadeSCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        v.scene = context.coordinator.scene
        v.allowsCameraControl = true
        v.backgroundColor = ArcadeTheme.table
        v.pointOfView = context.coordinator.cameraNode
        v.setAccessibilityElement(true)
        v.setAccessibilityRole(.group)
        v.setAccessibilityLabel("Game board. Use the Moves list to play with the keyboard or VoiceOver.")
        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked(_:)))
        v.addGestureRecognizer(click)
        context.coordinator.attach(v)
        context.coordinator.sync()
        return v
    }

    func updateNSView(_ v: ArcadeSCNView, context: Context) { context.coordinator.sync() }

    static func dismantleNSView(_ v: ArcadeSCNView, coordinator: Coordinator) { coordinator.detach() }

    @MainActor
    final class Coordinator: NSObject {
        let controller: ArcadeController
        let scene = SCNScene()
        let cameraNode = SCNNode()
        weak var view: SCNView?
        let boardNode = SCNNode()
        let pieceNode = SCNNode()
        let staticNode = SCNNode()     // Dots & Boxes bars, Mancala seeds, marker text, Battleship pegs
        let fireNode = SCNNode()       // Battleship: hulls burning where hit
        let scarsNode = SCNNode()      // oil, hydraulic fluid and scorch marks from kills
        let cardNode = SCNNode()
        let markNode = SCNNode()
        let fxNode = SCNNode()         // transient animation nodes
        private(set) var stage: BattleStage!
        var post: PostFX?
        var boardKey = ""
        var stateKey = ""
        var centre = (x: 0.0, y: 0.0)
        var bounds = (minX: 0.0, maxX: 0.0, minY: 0.0, maxY: 0.0)
        /// Robot scale on this board (cell spacing × 0.6).
        var robotScale: CGFloat = 0.6
        var home = (pos: SCNVector3Zero, look: SCNVector3Zero)
        /// The unit (a robot, or a squad container) standing on each cell, and what it shows.
        var units: [Cell: SCNNode] = [:]
        var unitSig: [Cell: String] = [:]
        var fires: [Cell: SCNNode] = [:]
        var cardNodes: [Cell: SCNNode] = [:]
        var cardSig: [Cell: String] = [:]
        var seatRobots: [Int: SCNNode] = [:]
        /// What the board currently shows, and the move history it shows.
        var shown: ArcadeSnapshot?
        var shownHistory: [Int]?
        var animGen = 0
        var running = false
        /// A card table (felt, playing cards, chips, seat robots) instead of a board.
        var cardMode = false
        /// Nodes that only live until the current animation ends (dealt cards, robots joining a squad).
        var transientCards: [SCNNode] = []
        static let lift: CGFloat = 0.03

        init(_ c: ArcadeController) {
            controller = c
            super.init()
            for n in [boardNode, scarsNode, pieceNode, staticNode, fireNode, cardNode, markNode, fxNode] { scene.rootNode.addChildNode(n) }
            let cam = SCNCamera()
            cam.fieldOfView = 40
            cam.wantsHDR = true
            cam.bloomIntensity = 1.4
            cam.bloomThreshold = 0.55
            cam.bloomBlurRadius = 10
            cam.zFar = 200
            cameraNode.camera = cam
            cameraNode.name = "camera"
            scene.rootNode.addChildNode(cameraNode)
            scene.lightingEnvironment.contents = MetalFX.environmentMap(accent: ArcadeTheme.neonCyan, warm: ArcadeTheme.terminalAmber)
            scene.lightingEnvironment.intensity = 1.0
            let amb = SCNNode(); amb.light = SCNLight(); amb.light!.type = .ambient; amb.light!.intensity = 160
            amb.light!.color = NSColor(red: 0.6, green: 0.75, blue: 1, alpha: 1)
            scene.rootNode.addChildNode(amb)
            let key = SCNNode(); key.light = SCNLight(); key.light!.type = .directional; key.light!.intensity = 900
            key.light!.shadowColor = NSColor.black.withAlphaComponent(0.55)
            key.light!.orthographicScale = 12
            key.name = "key"
            key.eulerAngles = SCNVector3(-1.1, 0.4, 0)
            scene.rootNode.addChildNode(key)
            for (seat, z) in [(0, 9.0), (1, -9.0)] {
                let l = SCNLight(); l.type = .omni; l.intensity = 220; l.color = ArcadeTheme.seatColor(seat)
                l.attenuationStartDistance = 3; l.attenuationEndDistance = 18
                let n = SCNNode(); n.light = l; n.position = SCNVector3(0, 7, CGFloat(z))
                scene.rootNode.addChildNode(n)
            }
            stage = BattleStage(scene: scene, shakeNodes: [boardNode, pieceNode, scarsNode, staticNode], scars: scarsNode,
                                playSound: { SoundPlayer.shared.play($0) })
            stage.camera = cam
            stage.darkBoard = true
            stage.moveCamera = { [weak self] p, t, d in self?.moveCamera(to: p, lookAt: t, duration: d) }
            stage.restoreCamera = { [weak self] in guard let self else { return }; self.moveCamera(to: self.home.pos, lookAt: self.home.look, duration: 0.45) }
        }

        // MARK: - View hookup (Metal quality)

        func attach(_ v: ArcadeSCNView) {
            view = v
            let q = RenderQuality.current
            q.configure(v)
            if let cam = cameraNode.camera { q.configure(cam, arcade: true); cam.bloomIntensity = 1.4; cam.bloomThreshold = 0.55; cam.bloomBlurRadius = 10 }
            if let key = scene.rootNode.childNode(withName: "key", recursively: false)?.light { q.configure(shadow: key) }
            stage.quality = q
            post = q.postProcess ? PostFX(scanlines: true) : nil
            post?.renderer = v
            v.technique = post?.technique
            stage.post = post
            v.rendersContinuously = false
            stage.onActivity = { [weak self] _ in self?.updateRendering() }
            v.onSkip = { [weak self] in self?.skip() }
            controller.animatesMoves = true
            controller.onSkipAnimation = { [weak self] in self?.skip() }
            // Pre-compile every robot material/shader this table will use so the first battle doesn't hitch.
            let seats = max(2, controller.players)
            let samples = (0..<seats).flatMap { s in PieceKind.allCases.map { robot(rank: $0.rawValue, owner: s, scale: 0.5) } }
            v.prepare(samples, completionHandler: nil)
        }

        func detach() {
            skip()
            controller.animatesMoves = false
            controller.onSkipAnimation = nil
        }

        /// Render continuously only while something animates; idle boards draw on demand.
        func updateRendering() { view?.rendersContinuously = running || stage.isActive }

        // MARK: - Sync

        var prefs: AnimationPrefs { Prefs.animation }

        func sync() {
            let g = controller.game
            let snap = ArcadeSnapshot.of(g, viewer: controller.viewer)
            let bk = "\(controller.kind.rawValue)-\(g.playerCount)"
            if bk != boardKey {
                boardKey = bk
                // A card game is one whose cells carry cards (now, or at the start of a fresh game).
                cardMode = !snap.cards.isEmpty || !ArcadeSnapshot.of(controller.kind.make(players: g.playerCount, seed: g.seed), viewer: nil).cards.isEmpty
                abort()
                clearPieces()
                scarsNode.childNodes.forEach { $0.removeFromParentNode() }
                buildBoard(g, cardMode: cardMode)
                shown = nil; shownHistory = nil
            }
            let sk = "\(g.history)-\(g.seed)-\(String(describing: controller.selected))-\(controller.thinking)-\(g.isOver)-\(String(describing: controller.viewer))-\(controller.animating)"
            guard sk != stateKey else { return }
            stateKey = sk
            if g.history != shownHistory || snap != shown {
                let prev = shownHistory ?? []
                let isNext = shownHistory != nil && g.history.count == prev.count + 1 && Array(g.history.prefix(prev.count)) == prev
                if running { abort() }
                if g.history.isEmpty { scarsNode.childNodes.forEach { $0.removeFromParentNode() } }
                shownHistory = g.history
                if isNext, controller.animating, let before = shown {
                    animate(from: before, to: snap, game: g)
                } else {
                    show(snap, g)
                    if controller.animating { controller.animationFinished() }
                }
            }
            buildMarks()
        }

        // MARK: - Geometry

        func pos(_ c: Cell, lift: CGFloat = 0) -> SCNVector3 {
            let p = controller.game.point(c)
            return SCNVector3(CGFloat(p.x - centre.x), lift, CGFloat(p.y - centre.y))
        }

        func distance(_ a: Cell, _ b: Cell) -> Double {
            let g = controller.game
            let p = g.point(a), q = g.point(b)
            return ((p.x - q.x) * (p.x - q.x) + (p.y - q.y) * (p.y - q.y)).squareRoot()
        }

        static func material(_ color: NSColor, emission: CGFloat, metal: CGFloat = 0.3, rough: CGFloat = 0.35) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = color
            m.emission.contents = color.withAlphaComponent(1).blended(withFraction: 1 - emission, of: .black)
            m.metalness.contents = metal
            m.roughness.contents = rough
            return m
        }

        /// The robots' rest yaw: seat 0 (bottom) faces up the board, seat 1 down, others the centre.
        func restYaw(owner: Int, at p: SCNVector3) -> CGFloat {
            switch owner {
            case 0: return .pi
            case 1: return 0
            default: return atan2(-p.x, -p.z)
            }
        }

        func palette(_ owner: Int) -> FactionPalette { FactionPalette.arcade(owner, light: ArcadeTheme.seatColor(owner)) }

        /// A seat's robot, scaled, with a seat-coloured footprint disc so stones/discs still read from overhead.
        func robot(rank: Int, owner: Int, scale s: CGFloat) -> SCNNode {
            let kind = PieceKind(rawValue: min(5, max(0, rank))) ?? .pawn
            let n = PieceFactory.make(kind, palette: palette(owner), name: "piece:\(kind.name):seat\(owner)", flaredCrest: owner % 2 == 0)
            n.scale = SCNVector3(s, s, s)
            let disc = SCNCylinder(radius: 0.42, height: 0.012)
            let m = Effects.glowMaterial(ArcadeTheme.seatColor(owner).withAlphaComponent(0.55))
            disc.materials = [m]
            let d = SCNNode(geometry: disc)
            d.name = "footprint"
            d.position = SCNVector3(0, 0.004, 0)
            n.addChildNode(d)
            return n
        }

        // MARK: - Board

        func buildBoard(_ g: AnyBoardGame, cardMode: Bool) {
            boardNode.childNodes.forEach { $0.removeFromParentNode() }
            seatRobots.values.forEach { $0.removeFromParentNode() }
            seatRobots = [:]
            let pts = g.layout.cells.map { g.point($0) }
            let minX = pts.map(\.x).min()!, maxX = pts.map(\.x).max()!, minY = pts.map(\.y).min()!, maxY = pts.map(\.y).max()!
            centre = ((minX + maxX) / 2, (minY + maxY) / 2)
            bounds = (minX - centre.x, maxX - centre.x, minY - centre.y, maxY - centre.y)
            // Robot size from the closest pair of cells (sampled), so neighbours don't collide.
            var spacing = 10.0
            let sample = Array(pts.prefix(200))
            for i in sample.indices { for j in sample.indices where j > i {
                let d = ((sample[i].x - sample[j].x) * (sample[i].x - sample[j].x) + (sample[i].y - sample[j].y) * (sample[i].y - sample[j].y)).squareRoot()
                if d > 0.01 { spacing = min(spacing, d) }
            } }
            robotScale = CGFloat(min(1.4, spacing)) * (controller.kind == .conquest ? 0.9 : 0.82)
            stage.scale = robotScale
            let w = CGFloat(maxX - minX + 1.6), d = CGFloat(maxY - minY + 1.6)
            if cardMode { buildFeltTable(w: w, d: d, players: g.playerCount) } else { buildGrid(g, w: w, d: d) }

            // Camera: tilted over seat 0's edge (GTNW "situation room" angle), distance fits the board.
            let span = Double(max(w, d)) + (cardMode ? 3 : 0)
            home = (SCNVector3(0, CGFloat(span * 1.15), CGFloat(span * 0.95)), SCNVector3(0, 0, 0.3))
            cameraNode.removeAction(forKey: "camera")
            cameraNode.position = home.pos
            cameraNode.look(at: home.look)
            if let key = scene.rootNode.childNode(withName: "key", recursively: false)?.light { key.orthographicScale = CGFloat(span) * 0.7 }
        }

        private func buildGrid(_ g: AnyBoardGame, w: CGFloat, d: CGFloat) {
            let star = controller.kind == .chineseCheckers
            let tiles = g.layout.cells.allSatisfy { if case .tile = g.cellStyle($0) { return true }; return false }

            // Base plate. Tile boards: the plate glows cyan and the gaps between tiles read as GTNW's vector grid.
            // Everything else: a dark navy plate with a neon rim.
            let plate: SCNGeometry = star ? SCNCylinder(radius: max(w, d) / 2 + 0.2, height: 0.3) : SCNBox(width: w, height: 0.3, length: d, chamferRadius: 0.08)
            plate.materials = [Self.material(tiles ? ArcadeTheme.neonCyan : ArcadeTheme.boardDark, emission: tiles ? 0.35 : 0.05, metal: 0.4, rough: 0.55)]
            let plateNode = SCNNode(geometry: plate)
            plateNode.position = SCNVector3(0, -0.2, 0)
            boardNode.addChildNode(plateNode)
            let scan = RenderQuality.live.shaderEffects
            if !tiles {
                let rim: SCNGeometry = star ? SCNTube(innerRadius: max(w, d) / 2 + 0.15, outerRadius: max(w, d) / 2 + 0.25, height: 0.32)
                                            : SCNBox(width: w + 0.2, height: 0.02, length: d + 0.2, chamferRadius: 0.05)
                let rm = Self.material(ArcadeTheme.neonCyan, emission: 0.6)
                if scan { rm.shaderModifiers = [.fragment: MetalFX.scanlineFragment] }
                rim.materials = [rm]
                let n = SCNNode(geometry: rim); n.position = SCNVector3(0, star ? -0.2 : -0.36, 0); boardNode.addChildNode(n)
            }

            // Lines (Go/Gomoku grid, Morris lines, map borders): thin glowing bars between cell centres.
            let lineMat = Self.material(ArcadeTheme.grid, emission: 0.5)
            if scan { lineMat.shaderModifiers = [.fragment: MetalFX.scanlineFragment] }
            for (a, b) in g.lines {
                let pa = pos(a, lift: -0.03), pb = pos(b, lift: -0.03)
                let dx = pb.x - pa.x, dz = pb.z - pa.z, len = (dx * dx + dz * dz).squareRoot()
                guard len > 0 else { continue }
                let bar = SCNBox(width: len, height: 0.02, length: 0.05, chamferRadius: 0)
                bar.materials = [lineMat]
                let n = SCNNode(geometry: bar)
                n.position = SCNVector3((pa.x + pb.x) / 2, pa.y, (pa.z + pb.z) / 2)
                n.eulerAngles.y = -atan2(dz, dx)
                boardNode.addChildNode(n)
            }

            for c in g.layout.cells {
                let node = cellNode(g.cellStyle(c))
                node.position = pos(c, lift: -0.02)
                node.name = "cell:\(c.col),\(c.row)"
                boardNode.addChildNode(node)
                if let text = g.label(c) { addText(text, at: pos(c, lift: 0.1), dz: 0.62, size: 0.26, color: ArcadeTheme.neonCyan, to: boardNode) }
            }

            // Hex: the goal edges in each force's colour (BLUE joins top-bottom, RED joins left-right).
            if controller.kind == .hex {
                let maxRow = g.layout.cells.map(\.row).max() ?? 0, maxCol = g.layout.cells.map(\.col).max() ?? 0
                for c in g.layout.cells {
                    var marks: [(Int, CGFloat, CGFloat)] = []
                    if c.row == 0 { marks.append((0, 0, -0.62)) }
                    if c.row == maxRow { marks.append((0, 0, 0.62)) }
                    if c.col == 0 { marks.append((1, -0.62, 0)) }
                    if c.col == maxCol { marks.append((1, 0.62, 0)) }
                    for (seat, dx, dz) in marks {
                        let b = SCNBox(width: dx == 0 ? 0.9 : 0.12, height: 0.05, length: dz == 0 ? 0.9 : 0.12, chamferRadius: 0.02)
                        b.materials = [Self.material(ArcadeTheme.seatColor(seat), emission: 0.9)]
                        let n = SCNNode(geometry: b)
                        let p = pos(c, lift: -0.01)
                        n.position = SCNVector3(p.x + dx, p.y, p.z + dz)
                        if dz == 0 { n.eulerAngles.y = -.pi / 6 }   // follow the rhombus's slanted side
                        boardNode.addChildNode(n)
                    }
                }
            }
        }

        private func cellNode(_ style: CellStyle) -> SCNNode {
            let holeR: CGFloat = controller.kind == .chineseCheckers ? 0.36 : 0.42
            switch style {
            case .tile(let dark):
                let t = SCNBox(width: 0.94, height: 0.1, length: 0.94, chamferRadius: 0.02)
                t.materials = [Self.material(dark ? ArcadeTheme.boardDark : ArcadeTheme.boardLight, emission: 0.08, metal: 0.25, rough: 0.6)]
                return SCNNode(geometry: t)
            case .hole, .pit:
                let r: CGFloat = style == .pit ? 0.46 : holeR
                let h = SCNCylinder(radius: r, height: 0.04)
                h.materials = [Self.material(ArcadeTheme.hole, emission: 0, metal: 0.1, rough: 0.8)]
                let n = SCNNode(geometry: h)
                let ring = SCNTube(innerRadius: r, outerRadius: r + 0.04, height: 0.05)
                ring.materials = [Self.material(ArcadeTheme.grid, emission: 0.45)]
                n.addChildNode(SCNNode(geometry: ring))
                return n
            case .point:
                let dot = SCNSphere(radius: 0.09)
                dot.materials = [Self.material(ArcadeTheme.neonCyan, emission: 0.7)]
                let n = SCNNode(geometry: dot)
                // An invisible pad makes the whole intersection clickable, not just the dot.
                let pad = SCNCylinder(radius: 0.42, height: 0.01)
                pad.materials = [Self.material(.black, emission: 0)]
                pad.firstMaterial?.transparency = 0.02
                n.addChildNode(SCNNode(geometry: pad))
                return n
            case .hex:
                let h = SCNCylinder(radius: 0.55, height: 0.1)
                h.radialSegmentCount = 6
                h.materials = [Self.material(ArcadeTheme.boardLight, emission: 0.08, metal: 0.45, rough: 0.35)]
                let n = SCNNode(geometry: h)
                n.eulerAngles.y = .pi / 6
                let ring = SCNTube(innerRadius: 0.53, outerRadius: 0.57, height: 0.11)
                ring.radialSegmentCount = 6
                ring.materials = [Self.material(ArcadeTheme.grid, emission: 0.45)]
                n.addChildNode(SCNNode(geometry: ring))
                return n
            case .slot(let horizontal):
                let b = SCNBox(width: horizontal ? 1.5 : 0.12, height: 0.03, length: horizontal ? 0.12 : 1.5, chamferRadius: 0.02)
                b.materials = [Self.material(ArcadeTheme.grid, emission: 0.15)]
                b.firstMaterial?.transparency = 0.5
                return SCNNode(geometry: b)
            case .box:
                let b = SCNBox(width: 1.4, height: 0.01, length: 1.4, chamferRadius: 0)
                b.materials = [Self.material(.black, emission: 0)]
                b.firstMaterial?.transparency = 0.02
                return SCNNode(geometry: b)
            case .triangle(let up):
                let path = NSBezierPath()
                path.move(to: NSPoint(x: -0.45, y: 0)); path.line(to: NSPoint(x: 0.45, y: 0)); path.line(to: NSPoint(x: 0, y: 2.3)); path.close()
                let shape = SCNShape(path: path, extrusionDepth: 0.03)
                shape.materials = [Self.material(ArcadeTheme.boardLight, emission: 0.25, metal: 0.4, rough: 0.4)]
                let tri = SCNNode(geometry: shape)
                // The shape is drawn in x/y; lay it flat with its tip pointing toward -z (up the screen) or +z.
                tri.eulerAngles.x = up ? -.pi / 2 : .pi / 2
                tri.position = SCNVector3(0, 0, up ? 0.45 : -0.45)
                let n = SCNNode()
                n.addChildNode(tri)
                let pad = SCNBox(width: 0.9, height: 0.01, length: 0.9, chamferRadius: 0)
                pad.materials = [Self.material(.black, emission: 0)]; pad.firstMaterial?.transparency = 0.02
                n.addChildNode(SCNNode(geometry: pad))
                return n
            case .node:
                let pad = SCNCylinder(radius: 0.5, height: 0.08)
                pad.materials = [Self.material(ArcadeTheme.boardLight, emission: 0.1, metal: 0.45, rough: 0.35)]
                let n = SCNNode(geometry: pad)
                let ring = SCNTube(innerRadius: 0.5, outerRadius: 0.55, height: 0.09)
                ring.materials = [Self.material(ArcadeTheme.neonCyan, emission: 0.5)]
                n.addChildNode(SCNNode(geometry: ring))
                return n
            case .blank:
                let b = SCNBox(width: 0.9, height: 0.02, length: 0.9, chamferRadius: 0.1)
                b.materials = [Self.material(ArcadeTheme.grid, emission: 0.05)]
                b.firstMaterial?.transparency = 0.12
                return SCNNode(geometry: b)
            }
        }

        @discardableResult
        func addText(_ text: String, at p: SCNVector3, dz: CGFloat = 0, lift: CGFloat = 0, size: CGFloat, color: NSColor, to parent: SCNNode) -> SCNNode {
            let t = SCNText(string: text, extrusionDepth: 0)
            t.font = NSFont.monospacedSystemFont(ofSize: 1, weight: .bold)
            t.flatness = 0.05
            t.materials = [Self.material(color, emission: 1)]
            let n = SCNNode(geometry: t)
            let (lo, hi) = n.boundingBox
            n.pivot = SCNMatrix4MakeTranslation((hi.x + lo.x) / 2, (hi.y + lo.y) / 2, 0)
            n.scale = SCNVector3(size, size, size)
            n.position = SCNVector3(p.x, p.y + lift, p.z + dz)
            n.constraints = [SCNBillboardConstraint()]
            parent.addChildNode(n)
            return n
        }

        // MARK: - Pieces (instant)

        func clearPieces() {
            for n in units.values { n.removeFromParentNode() }
            units = [:]; unitSig = [:]
            for n in fires.values { n.removeFromParentNode() }
            fires = [:]
            for n in cardNodes.values { n.removeFromParentNode() }
            cardNodes = [:]; cardSig = [:]
            staticNode.childNodes.forEach { $0.removeFromParentNode() }
            fxNode.childNodes.forEach { $0.removeFromParentNode() }
        }

        /// Squads (backgammon stacks) line up toward the board's middle; everything else is one robot.
        func isSquad(_ v: ArcadeCellView) -> Bool { v.stack > 1 && controller.kind != .conquest }

        func memberOffset(_ c: Cell, _ k: Int) -> SCNVector3 {
            let p = pos(c)
            let toward: CGFloat = p.z > 0 ? -1 : 1
            return SCNVector3(0, 0, toward * CGFloat(k) * 0.42)
        }

        func squadScale(_ v: ArcadeCellView) -> CGFloat { isSquad(v) || controller.kind == .backgammon ? robotScale * 0.72 : robotScale }

        /// A cell's unit: a robot (with a count badge for armies), or a squad of up to five small robots.
        func makeUnit(_ c: Cell, _ v: ArcadeCellView) -> SCNNode {
            let p = pos(c, lift: Self.lift)
            if isSquad(v) {
                let n = SCNNode()
                n.position = p
                for k in 0..<min(v.stack, 5) {
                    let r = robot(rank: v.rank, owner: v.owner, scale: squadScale(v))
                    r.position = memberOffset(c, k)
                    r.eulerAngles.y = restYaw(owner: v.owner, at: p)
                    n.addChildNode(r)
                }
                if v.stack > 5 { addText("\(v.stack)", at: memberOffset(c, 4), lift: 0.75, size: 0.32, color: ArcadeTheme.terminalAmber, to: n) }
                n.name = "cell:\(c.col),\(c.row)"
                return n
            }
            let r = robot(rank: v.rank, owner: v.owner, scale: squadScale(v))
            r.position = p
            r.eulerAngles.y = restYaw(owner: v.owner, at: p)
            r.name = "cell:\(c.col),\(c.row)"
            if controller.kind == .conquest || v.stack > 1 {
                let badge = addText("\(v.stack)", at: SCNVector3Zero, lift: 1.45, size: 0.55 / max(0.3, robotScale), color: ArcadeTheme.terminalAmber, to: r)
                badge.name = "badge"
            }
            return r
        }

        static func sig(_ v: ArcadeCellView) -> String { "\(v.owner)/\(v.rank)/\(v.stack)/\(v.king)" }

        /// Makes the table match `snap` immediately, reusing robots that didn't change (keeps their idle phase).
        func show(_ snap: ArcadeSnapshot, _ g: AnyBoardGame) {
            fxNode.childNodes.forEach { $0.removeAllActions(); $0.removeFromParentNode() }
            for (c, v) in robotsEnabled ? snap.pieces : [:] {
                let s = Self.sig(v)
                if let n = units[c], unitSig[c] == s, n.parent != nil {
                    n.removeAllActions()
                    n.position = pos(c, lift: Self.lift)
                    n.scale = isSquad(v) ? SCNVector3(1, 1, 1) : SCNVector3(squadScale(v), squadScale(v), squadScale(v))
                    if !isSquad(v) { n.eulerAngles = SCNVector3(0, restYaw(owner: v.owner, at: n.position), 0) }
                    n.opacity = 1
                    n.isHidden = false
                    MetalFX.resetRobot(n)
                    if let m = n.childNode(withName: "model", recursively: false), m.actionKeys.isEmpty {
                        m.eulerAngles = SCNVector3Zero; m.position = SCNVector3Zero; m.scale = SCNVector3(1, 1, 1)
                        PieceFactory.addIdle(PieceKind(rawValue: min(5, max(0, v.rank))) ?? .pawn, m)
                    }
                    continue
                }
                units[c]?.removeFromParentNode()
                let n = makeUnit(c, v)
                pieceNode.addChildNode(n)
                units[c] = n
                unitSig[c] = s
            }
            for c in Array(units.keys) where snap.pieces[c] == nil || !robotsEnabled {
                units[c]?.removeFromParentNode()
                units[c] = nil; unitSig[c] = nil
            }
            // Orphans (from an aborted animation).
            let live = Set(units.values.map { ObjectIdentifier($0) })
            for n in pieceNode.childNodes where !live.contains(ObjectIdentifier(n)) { n.removeFromParentNode() }
            buildStatic(g, snap)
            showCards(snap)
            shown = snap
        }

        /// Dots & Boxes bars/boxes, Mancala seeds, markers (Battleship pegs and burning hulls).
        func buildStatic(_ g: AnyBoardGame, _ snap: ArcadeSnapshot) {
            staticNode.childNodes.forEach { $0.removeFromParentNode() }
            let viewer = controller.viewer
            var burning = Set<Cell>()
            for c in g.layout.cells {
                let style = g.cellStyle(c)
                if let owner = g.occupant(c, viewer: viewer) {
                    let color = ArcadeTheme.seatColor(owner)
                    if case .slot(let horizontal) = style {
                        let b = SCNBox(width: horizontal ? 1.5 : 0.16, height: 0.08, length: horizontal ? 0.16 : 1.5, chamferRadius: 0.03)
                        b.materials = [Self.material(color, emission: 0.9)]
                        let n = SCNNode(geometry: b); n.position = pos(c, lift: 0.04); n.name = "cell:\(c.col),\(c.row)"
                        staticNode.addChildNode(n)
                    } else if style == .box {
                        let b = SCNBox(width: 1.3, height: 0.04, length: 1.3, chamferRadius: 0.05)
                        b.materials = [Self.material(color, emission: 0.5)]
                        let n = SCNNode(geometry: b); n.position = pos(c, lift: 0.0); n.name = "cell:\(c.col),\(c.row)"
                        staticNode.addChildNode(n)
                    } else if controller.kind == .battleship, !cardMode {
                        staticNode.addChildNode(hull(c, owner: owner, g))
                    }
                }
                let marker = snap.markers[c]
                // Neutral seeds (Mancala): small pearls in the pit.
                if style == .pit, let n = marker.flatMap(Int.init), n > 0 {
                    for k in 0..<min(n, 14) { staticNode.addChildNode(pearl(c, k)) }
                    addText("\(n)", at: pos(c, lift: 0.3), lift: 0.35, size: 0.34, color: ArcadeTheme.terminalAmber, to: staticNode)
                    continue
                }
                guard !cardMode, let m = marker, m != "K", controller.kind != .conquest, snap.pieces[c] == nil || controller.kind == .battleship else { continue }
                if controller.kind == .battleship {
                    let peg = SCNNode(geometry: SCNCylinder(radius: 0.08, height: 0.22))
                    peg.geometry?.materials = [Self.material(m == "X" ? ArcadeTheme.terminalRed : NSColor(white: 0.9, alpha: 1), emission: m == "X" ? 0.9 : 0.3)]
                    peg.position = pos(c, lift: 0.14)
                    staticNode.addChildNode(peg)
                    if m == "X" { burning.insert(c) }
                    continue
                }
                let hit = m == "X"
                addText(m, at: pos(c, lift: 0.3), lift: hit ? 0.25 : 0.1, size: hit ? 0.5 : 0.4,
                        color: hit ? ArcadeTheme.terminalRed : ArcadeTheme.terminalAmber, to: staticNode)
            }
            // Burning hulls: fire + smoke wherever a shell hit (kept alive across states so the flames don't restart).
            for c in burning where fires[c] == nil {
                let f = SCNNode()
                f.position = pos(c, lift: 0.2)
                f.addParticleSystem(Effects.fire(size: 0.75))
                f.addParticleSystem(Effects.smoke(size: 0.6))
                fireNode.addChildNode(f)
                fires[c] = f
            }
            for (c, n) in fires where !burning.contains(c) { n.removeFromParentNode(); fires[c] = nil }
        }

        func pearl(_ c: Cell, _ k: Int) -> SCNNode {
            let a = Double(k) * 2.4, r = 0.1 + 0.022 * Double(k)
            let s = SCNSphere(radius: 0.09)
            s.materials = [Self.material(ArcadeTheme.neonPurple.blended(withFraction: Double(k % 3) * 0.3, of: ArcadeTheme.neonCyan) ?? ArcadeTheme.neonCyan,
                                         emission: 0.6, metal: 0.2, rough: 0.15)]
            let sn = SCNNode(geometry: s)
            let base = pos(c, lift: 0.06)
            sn.position = SCNVector3(base.x + CGFloat(r * cos(a)), base.y, base.z + CGFloat(r * sin(a)))
            sn.name = "cell:\(c.col),\(c.row)"
            return sn
        }

        /// A steel hull section in the owner's colour stripe.
        func hull(_ c: Cell, owner: Int, _ g: AnyBoardGame) -> SCNNode {
            let b = SCNBox(width: 0.86, height: 0.22, length: 0.86, chamferRadius: 0.08)
            b.materials = [PieceFactory.material(NSColor(red: 0.32, green: 0.36, blue: 0.42, alpha: 1), metal: 0.85, rough: 0.35)]
            let n = SCNNode(geometry: b)
            n.position = pos(c, lift: 0.12)
            n.name = "cell:\(c.col),\(c.row)"
            let stripe = SCNBox(width: 0.88, height: 0.04, length: 0.88, chamferRadius: 0.02)
            stripe.materials = [Self.material(ArcadeTheme.seatColor(owner), emission: 0.8)]
            let s = SCNNode(geometry: stripe); s.position = SCNVector3(0, 0.06, 0)
            n.addChildNode(s)
            let deck = SCNBox(width: 0.3, height: 0.14, length: 0.3, chamferRadius: 0.03)
            deck.materials = b.materials
            let dn = SCNNode(geometry: deck); dn.position = SCNVector3(0, 0.17, 0)
            n.addChildNode(dn)
            return n
        }

        // MARK: - Highlights

        private func ring(_ c: Cell, _ color: NSColor, r: CGFloat = 0.44, lift: Double = 0.05) {
            let t = SCNTorus(ringRadius: r, pipeRadius: r < 0.35 ? 0.025 : 0.04)
            t.materials = [Self.material(color, emission: 1.0)]
            let n = SCNNode(geometry: t)
            n.position = pos(c, lift: CGFloat(lift))
            n.name = "cell:\(c.col),\(c.row)"
            if RenderQuality.live.shaderEffects {
                n.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.55, duration: 0.6), .fadeOpacity(to: 1, duration: 0.6)])))
            }
            markNode.addChildNode(n)
        }

        func buildMarks() {
            markNode.childNodes.forEach { $0.removeFromParentNode() }
            guard !running else { return }
            if let m = controller.lastMove, let a = m.path.first, let b = m.path.last {
                for c in Set([a, b]) { ring(c, ArcadeTheme.lastMove, r: 0.47, lift: 0.03) }
            }
            // Above the robots' heads so they read as "this one can move".
            let top = Double(robotScale) * 1.15 + 0.1
            if let s = controller.selected { ring(s, ArcadeTheme.selection, r: 0.42, lift: top + 0.1) }
            else { for c in controller.movableCells { ring(c, ArcadeTheme.terminalGreen, r: 0.3, lift: top) } }
            // Placement targets only when they say something: on Go/Gomoku/Hex/Battleship every empty cell is legal.
            let targets = controller.targetCells
            if controller.selected != nil || targets.count <= 30 { for c in targets { ring(c, ArcadeTheme.highlight, r: 0.3, lift: 0.06) } }
        }

        // MARK: - Camera

        func moveCamera(to pos: SCNVector3, lookAt target: SCNVector3, duration: Double) {
            let goal = SCNNode()
            goal.position = pos
            goal.look(at: target)
            let p1 = goal.simdPosition, q1 = goal.simdOrientation
            cameraNode.removeAction(forKey: "camera")
            guard duration > 0 else { cameraNode.simdPosition = p1; cameraNode.simdOrientation = q1; return }
            let p0 = cameraNode.presentation.simdPosition, q0 = cameraNode.presentation.simdOrientation
            let move = SCNAction.customAction(duration: duration) { n, t in
                let x = Float(min(1, max(0, t / CGFloat(duration))))
                let e = x * x * (3 - 2 * x)
                n.simdPosition = simd_mix(p0, p1, SIMD3<Float>(repeating: e))
                n.simdOrientation = simd_slerp(q0, q1, e)
            }
            cameraNode.runAction(.sequence([move, .run { n in n.simdPosition = p1; n.simdOrientation = q1 }]), forKey: "camera")
        }

        // MARK: - Input

        @objc func clicked(_ gr: NSClickGestureRecognizer) {
            guard let v = view else { return }
            if running || controller.animating { skip(); return }
            let hits = v.hitTest(gr.location(in: v), options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
            for h in hits {
                var n: SCNNode? = h.node
                while let cur = n, cur.name?.hasPrefix("cell:") != true { n = cur.parent }
                guard let name = n?.name else { continue }
                let parts = name.dropFirst(5).split(separator: ",").compactMap { Int($0) }
                guard parts.count == 2 else { continue }
                controller.click(Cell(parts[0], parts[1]))
                return
            }
        }
    }
}
