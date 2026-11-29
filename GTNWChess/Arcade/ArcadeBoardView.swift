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
            let sk = "\(g.history)-\(String(describing: controller.selected))-\(controller.thinking)-\(g.isOver)"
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
            let w = CGFloat(maxX - minX + 1.4), d = CGFloat(maxY - minY + 1.4)
            let star = controller.kind == .chineseCheckers
            let holes = star || controller.kind == .connectFour

            // Base plate: glows cyan; on grid games the tiles sit on it and the gaps read as the vector grid.
            let plate: SCNGeometry = star ? SCNCylinder(radius: max(w, d) / 2 + 0.2, height: 0.3) : SCNBox(width: w, height: 0.3, length: d, chamferRadius: 0.08)
            plate.materials = [Self.material(holes ? ArcadeTheme.boardDark : ArcadeTheme.neonCyan, emission: holes ? 0.05 : 0.35)]
            let plateNode = SCNNode(geometry: plate)
            plateNode.position = SCNVector3(0, -0.2, 0)
            boardNode.addChildNode(plateNode)
            if holes {
                let rim = SCNTube(innerRadius: max(w, d) / 2 + 0.15, outerRadius: max(w, d) / 2 + 0.25, height: 0.32)
                if !star { let r = SCNBox(width: w + 0.2, height: 0.02, length: d + 0.2, chamferRadius: 0.05); r.materials = [Self.material(ArcadeTheme.neonCyan, emission: 0.6)]
                    let n = SCNNode(geometry: r); n.position = SCNVector3(0, -0.36, 0); boardNode.addChildNode(n) }
                else { rim.materials = [Self.material(ArcadeTheme.neonCyan, emission: 0.6)]; let n = SCNNode(geometry: rim); n.position = SCNVector3(0, -0.2, 0); boardNode.addChildNode(n) }
            }

            for c in g.layout.cells {
                let node: SCNNode
                if holes {
                    let h = SCNCylinder(radius: star ? 0.36 : 0.42, height: 0.04)
                    h.materials = [Self.material(ArcadeTheme.hole, emission: 0.0, metal: 0.1, rough: 0.8)]
                    node = SCNNode(geometry: h)
                    let ring = SCNTube(innerRadius: star ? 0.36 : 0.42, outerRadius: star ? 0.40 : 0.46, height: 0.05)
                    ring.materials = [Self.material(ArcadeTheme.grid, emission: 0.45)]
                    node.addChildNode(SCNNode(geometry: ring))
                } else {
                    let dark = (c.col + c.row) % 2 == 1
                    let t = SCNBox(width: 0.94, height: 0.1, length: 0.94, chamferRadius: 0.02)
                    t.materials = [Self.material(dark ? ArcadeTheme.boardDark : ArcadeTheme.boardLight, emission: 0.08, metal: 0.2, rough: 0.6)]
                    node = SCNNode(geometry: t)
                }
                node.position = pos(c, lift: -0.02)
                node.name = "cell:\(c.col),\(c.row)"
                boardNode.addChildNode(node)
            }

            // Camera: tilted over seat 0's edge (GTNW "situation room" angle), distance fits the board.
            let span = Double(max(w, d))
            cameraNode.position = SCNVector3(0, CGFloat(span * 1.15), CGFloat(span * 0.95))
            cameraNode.look(at: SCNVector3(0, 0, 0.3))
        }

        private func buildPieces(_ g: AnyBoardGame) {
            pieceNode.childNodes.forEach { $0.removeFromParentNode() }
            for c in g.layout.cells {
                guard let owner = g.occupant(c) else { continue }
                let color = ArcadeTheme.seatColor(owner)
                let geo: SCNGeometry
                switch controller.kind {
                case .chineseCheckers: geo = SCNSphere(radius: 0.3)
                case .reversi: geo = SCNCylinder(radius: 0.4, height: 0.08)
                default: geo = SCNCylinder(radius: 0.38, height: 0.14)
                }
                geo.materials = [Self.material(color, emission: 0.55, metal: 0.5, rough: 0.25)]
                let n = SCNNode(geometry: geo)
                n.position = pos(c, lift: controller.kind == .chineseCheckers ? 0.28 : 0.1)
                n.name = "cell:\(c.col),\(c.row)"
                if g.marker(c) == "K" {   // crowned: a second disc + a gold ring
                    let top = SCNNode(geometry: geo.copy() as? SCNGeometry)
                    top.position = SCNVector3(0, 0.15, 0)
                    n.addChildNode(top)
                    let ring = SCNTorus(ringRadius: 0.3, pipeRadius: 0.035)
                    ring.materials = [Self.material(ArcadeTheme.selection, emission: 0.9)]
                    let rn = SCNNode(geometry: ring); rn.position = SCNVector3(0, 0.24, 0); n.addChildNode(rn)
                }
                pieceNode.addChildNode(n)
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
            if let m = controller.lastMove {
                for c in [m.path.first!, m.path.last!] { ring(c, ArcadeTheme.lastMove, r: 0.47, lift: 0.03) }
            }
            if let s = controller.selected { ring(s, ArcadeTheme.selection, r: 0.42, lift: 0.3) }
            else {
                // Above the piece tops so they read as "this one can move".
                let top = controller.kind == .chineseCheckers ? 0.6 : 0.2
                for c in controller.movableCells { ring(c, ArcadeTheme.terminalGreen, r: 0.3, lift: top) }
            }
            for c in controller.targetCells { ring(c, ArcadeTheme.highlight, r: 0.3, lift: 0.06) }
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
