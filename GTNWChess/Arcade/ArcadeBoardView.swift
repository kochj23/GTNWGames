//
//  ArcadeBoardView.swift
//  GTNW Chess — one SceneKit renderer for every BoardGameKind, in the GTNW vector-map look: a navy board whose
//  grid glows neon cyan through the gaps, emissive force-coloured pieces, HDR bloom. Click to select/move,
//  drag to orbit, scroll to zoom (SceneKit camera control). The sidebar move list is the keyboard/VoiceOver path.
//

import SceneKit
import SwiftUI

struct ArcadeBoardView: NSViewRepresentable {
    @ObservedObject var controller: ArcadeController

    func makeCoordinator() -> Coordinator { Coordinator(controller) }

    func makeNSView(context: Context) -> SCNView {
        let v = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        v.scene = context.coordinator.scene
        v.allowsCameraControl = true
        v.backgroundColor = ArcadeTheme.table
        v.antialiasingMode = .multisampling4X
        v.pointOfView = context.coordinator.cameraNode
        v.setAccessibilityElement(true)
        v.setAccessibilityRole(.group)
        v.setAccessibilityLabel("Game board. Use the Moves list to play with the keyboard or VoiceOver.")
        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked(_:)))
        v.addGestureRecognizer(click)
        context.coordinator.view = v
        context.coordinator.sync()
        return v
    }

    func updateNSView(_ v: SCNView, context: Context) { context.coordinator.sync() }

    @MainActor
    final class Coordinator: NSObject {
        let controller: ArcadeController
        let scene = SCNScene()
        let cameraNode = SCNNode()
        weak var view: SCNView?
        private let boardNode = SCNNode()
        private let pieceNode = SCNNode()
        private let markNode = SCNNode()
        private var boardKey = ""
        private var stateKey = ""
        private var centre = (x: 0.0, y: 0.0)

        init(_ c: ArcadeController) {
            controller = c
            super.init()
            scene.rootNode.addChildNode(boardNode)
            scene.rootNode.addChildNode(pieceNode)
            scene.rootNode.addChildNode(markNode)
            let cam = SCNCamera()
            cam.fieldOfView = 40
            cam.wantsHDR = true
            cam.bloomIntensity = 1.4
            cam.bloomThreshold = 0.55
            cam.bloomBlurRadius = 10
            cam.zFar = 200
            cameraNode.camera = cam
            scene.rootNode.addChildNode(cameraNode)
            let amb = SCNNode(); amb.light = SCNLight(); amb.light!.type = .ambient; amb.light!.intensity = 250
            amb.light!.color = NSColor(red: 0.6, green: 0.75, blue: 1, alpha: 1)
            scene.rootNode.addChildNode(amb)
            let key = SCNNode(); key.light = SCNLight(); key.light!.type = .directional; key.light!.intensity = 700
            key.eulerAngles = SCNVector3(-1.1, 0.4, 0)
            scene.rootNode.addChildNode(key)
        }

        func sync() {
            let g = controller.game
            let bk = "\(controller.kind.rawValue)-\(g.playerCount)"
            if bk != boardKey { boardKey = bk; buildBoard(g) }
            let sk = "\(g.history)-\(String(describing: controller.selected))-\(controller.thinking)-\(g.isOver)-\(String(describing: controller.viewer))"
            if sk != stateKey { stateKey = sk; buildPieces(g); buildMarks() }
        }

        private func pos(_ c: Cell, lift: Double = 0) -> SCNVector3 {
            let p = controller.game.point(c)
            return SCNVector3(CGFloat(p.x - centre.x), CGFloat(lift), CGFloat(p.y - centre.y))
        }

        private static func material(_ color: NSColor, emission: CGFloat, metal: CGFloat = 0.3, rough: CGFloat = 0.35) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = color
            m.emission.contents = color.withAlphaComponent(1).blended(withFraction: 1 - emission, of: .black)
            m.metalness.contents = metal
            m.roughness.contents = rough
            return m
        }

        private func buildBoard(_ g: AnyBoardGame) {
            boardNode.childNodes.forEach { $0.removeFromParentNode() }
            let pts = g.layout.cells.map { g.point($0) }
            let minX = pts.map(\.x).min()!, maxX = pts.map(\.x).max()!, minY = pts.map(\.y).min()!, maxY = pts.map(\.y).max()!
            centre = ((minX + maxX) / 2, (minY + maxY) / 2)
            let w = CGFloat(maxX - minX + 1.6), d = CGFloat(maxY - minY + 1.6)
            let star = controller.kind == .chineseCheckers
            let tiles = g.layout.cells.allSatisfy { if case .tile = g.cellStyle($0) { return true }; return false }

            // Base plate. Tile boards: the plate glows cyan and the gaps between tiles read as GTNW's vector grid.
            // Everything else: a dark navy plate with a neon rim.
            let plate: SCNGeometry = star ? SCNCylinder(radius: max(w, d) / 2 + 0.2, height: 0.3) : SCNBox(width: w, height: 0.3, length: d, chamferRadius: 0.08)
            plate.materials = [Self.material(tiles ? ArcadeTheme.neonCyan : ArcadeTheme.boardDark, emission: tiles ? 0.35 : 0.05)]
            let plateNode = SCNNode(geometry: plate)
            plateNode.position = SCNVector3(0, -0.2, 0)
            boardNode.addChildNode(plateNode)
            if !tiles {
                let rim: SCNGeometry = star ? SCNTube(innerRadius: max(w, d) / 2 + 0.15, outerRadius: max(w, d) / 2 + 0.25, height: 0.32)
                                            : SCNBox(width: w + 0.2, height: 0.02, length: d + 0.2, chamferRadius: 0.05)
                rim.materials = [Self.material(ArcadeTheme.neonCyan, emission: 0.6)]
                let n = SCNNode(geometry: rim); n.position = SCNVector3(0, star ? -0.2 : -0.36, 0); boardNode.addChildNode(n)
            }

            // Lines (Go/Gomoku grid, Morris lines, map borders): thin glowing bars between cell centres.
            let lineMat = Self.material(ArcadeTheme.grid, emission: 0.5)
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

            // Camera: tilted over seat 0's edge (GTNW "situation room" angle), distance fits the board.
            let span = Double(max(w, d))
            cameraNode.position = SCNVector3(0, CGFloat(span * 1.15), CGFloat(span * 0.95))
            cameraNode.look(at: SCNVector3(0, 0, 0.3))
        }

        private func cellNode(_ style: CellStyle) -> SCNNode {
            let holeR: CGFloat = controller.kind == .chineseCheckers ? 0.36 : 0.42
            switch style {
            case .tile(let dark):
                let t = SCNBox(width: 0.94, height: 0.1, length: 0.94, chamferRadius: 0.02)
                t.materials = [Self.material(dark ? ArcadeTheme.boardDark : ArcadeTheme.boardLight, emission: 0.08, metal: 0.2, rough: 0.6)]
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
                h.materials = [Self.material(ArcadeTheme.boardLight, emission: 0.08, metal: 0.2, rough: 0.6)]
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
                shape.materials = [Self.material(ArcadeTheme.boardLight, emission: 0.25, metal: 0.2, rough: 0.6)]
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
                pad.materials = [Self.material(ArcadeTheme.boardLight, emission: 0.1, metal: 0.2, rough: 0.6)]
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

        private func addText(_ text: String, at p: SCNVector3, dz: CGFloat = 0, lift: CGFloat = 0, size: CGFloat, color: NSColor, to parent: SCNNode) {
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
        }

        private func buildPieces(_ g: AnyBoardGame) {
            pieceNode.childNodes.forEach { $0.removeFromParentNode() }
            let viewer = controller.viewer
            for c in g.layout.cells {
                let style = g.cellStyle(c)
                let marker = g.marker(c)
                if let owner = g.occupant(c, viewer: viewer) {
                    let color = ArcadeTheme.seatColor(owner)
                    let mat = Self.material(color, emission: 0.55, metal: 0.5, rough: 0.25)
                    // Dots & Boxes: a claimed edge lights up as a bar, a claimed box fills in.
                    if case .slot(let horizontal) = style {
                        let b = SCNBox(width: horizontal ? 1.5 : 0.16, height: 0.08, length: horizontal ? 0.16 : 1.5, chamferRadius: 0.03)
                        b.materials = [Self.material(color, emission: 0.9)]
                        let n = SCNNode(geometry: b); n.position = pos(c, lift: 0.04); n.name = "cell:\(c.col),\(c.row)"
                        pieceNode.addChildNode(n); continue
                    }
                    if style == .box {
                        let b = SCNBox(width: 1.3, height: 0.04, length: 1.3, chamferRadius: 0.05)
                        b.materials = [Self.material(color, emission: 0.5)]
                        let n = SCNNode(geometry: b); n.position = pos(c, lift: 0.0); n.name = "cell:\(c.col),\(c.row)"
                        pieceNode.addChildNode(n); continue
                    }
                    let geo: SCNGeometry
                    var h: CGFloat = 0.15
                    switch g.pieceStyle {
                    case .sphere: geo = SCNSphere(radius: 0.3); h = 0.5
                    case .flat: geo = SCNCylinder(radius: 0.4, height: 0.08); h = 0.09
                    case .stone: let s = SCNSphere(radius: 0.4); geo = s; h = 0.2
                    case .block: geo = SCNBox(width: 0.82, height: 0.22, length: 0.82, chamferRadius: 0.06); h = 0.23
                    case .disc: geo = SCNCylinder(radius: 0.38, height: 0.14)
                    }
                    geo.materials = [mat]
                    let n = SCNNode()
                    n.position = pos(c, lift: g.pieceStyle == .sphere ? 0.28 : (g.pieceStyle == .stone ? 0.08 : 0.1))
                    n.name = "cell:\(c.col),\(c.row)"
                    let count = max(1, g.stack(c))
                    for k in 0..<min(count, 5) {
                        let p = SCNNode(geometry: geo); p.position = SCNVector3(0, CGFloat(k) * h, 0)
                        if g.pieceStyle == .stone { p.scale = SCNVector3(1, 0.4, 1) }
                        n.addChildNode(p)
                    }
                    if marker == "K" {   // crowned: a second disc + a gold ring
                        let top = SCNNode(geometry: geo.copy() as? SCNGeometry); top.position = SCNVector3(0, 0.15, 0); n.addChildNode(top)
                        let ring = SCNTorus(ringRadius: 0.3, pipeRadius: 0.035)
                        ring.materials = [Self.material(ArcadeTheme.selection, emission: 0.9)]
                        let rn = SCNNode(geometry: ring); rn.position = SCNVector3(0, 0.24, 0); n.addChildNode(rn)
                    }
                    pieceNode.addChildNode(n)
                    if count > 1, marker == nil {
                        addText("\(count)", at: n.position, lift: CGFloat(min(count, 5)) * h + 0.35, size: 0.4, color: ArcadeTheme.terminalAmber, to: pieceNode)
                    }
                }
                // Neutral seeds (Mancala): small pearls in the pit.
                if style == .pit, let n = marker.flatMap(Int.init), n > 0 {
                    for k in 0..<min(n, 12) {
                        let a = Double(k) * 2.4, r = 0.1 + 0.025 * Double(k)
                        let s = SCNSphere(radius: 0.09)
                        s.materials = [Self.material(ArcadeTheme.neonPurple.blended(withFraction: Double(k % 3) * 0.3, of: ArcadeTheme.neonCyan) ?? ArcadeTheme.neonCyan, emission: 0.6)]
                        let sn = SCNNode(geometry: s)
                        let base = pos(c, lift: 0.06)
                        sn.position = SCNVector3(base.x + CGFloat(r * cos(a)), base.y, base.z + CGFloat(r * sin(a)))
                        sn.name = "cell:\(c.col),\(c.row)"
                        pieceNode.addChildNode(sn)
                    }
                }
                if let m = marker, m != "K" {
                    let hit = m == "X"
                    addText(m, at: pos(c, lift: 0.3), lift: hit ? 0.25 : 0.1, size: hit ? 0.5 : 0.4,
                            color: hit ? ArcadeTheme.terminalRed : ArcadeTheme.terminalAmber, to: pieceNode)
                }
            }
        }

        private func ring(_ c: Cell, _ color: NSColor, r: CGFloat = 0.44, lift: Double = 0.05) {
            let t = SCNTorus(ringRadius: r, pipeRadius: r < 0.35 ? 0.025 : 0.04)
            t.materials = [Self.material(color, emission: 1.0)]
            let n = SCNNode(geometry: t)
            n.position = pos(c, lift: lift)
            n.name = "cell:\(c.col),\(c.row)"
            markNode.addChildNode(n)
        }

        private func buildMarks() {
            markNode.childNodes.forEach { $0.removeFromParentNode() }
            if let m = controller.lastMove, let a = m.path.first, let b = m.path.last {
                for c in Set([a, b]) { ring(c, ArcadeTheme.lastMove, r: 0.47, lift: 0.03) }
            }
            // Above the piece tops so they read as "this one can move".
            let top = controller.kind == .chineseCheckers ? 0.6 : (controller.game.pieceStyle == .block ? 0.4 : 0.2)
            if let s = controller.selected { ring(s, ArcadeTheme.selection, r: 0.42, lift: top + 0.1) }
            else { for c in controller.movableCells { ring(c, ArcadeTheme.terminalGreen, r: 0.3, lift: top) } }
            // Placement targets only when they say something: on Go/Gomoku/Hex/Battleship every empty cell is legal.
            let targets = controller.targetCells
            if controller.selected != nil || targets.count <= 30 { for c in targets { ring(c, ArcadeTheme.highlight, r: 0.3, lift: 0.06) } }
        }

        @objc func clicked(_ gr: NSClickGestureRecognizer) {
            guard let v = view else { return }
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
