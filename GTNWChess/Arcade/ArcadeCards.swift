//
//  ArcadeCards.swift
//  GTNW Chess — the card table: a felt war-room table, 3D playing cards (rank/suit faces and the GTNW back drawn
//  into textures once and cached), chip stacks (seat-coloured, or gold for an unowned pot), a robot at every seat
//  that plays the hand and reacts (cheers a won trick or pot, slumps on a bust; a small explosion when Q♠ lands in
//  Hearts or a Blackjack hand busts). Generic: any game whose cells return `card(_:viewer:)`.
//

@preconcurrency import SceneKit
import AppKit

enum CardArt {
    static let size = CGSize(width: 0.84, height: 1.18)
    nonisolated(unsafe) private static var cache: [String: NSImage] = [:]

    static func isRed(_ card: String) -> Bool { card.contains("♥") || card.contains("♦") }

    /// The face texture for "A♠", "10♥", …; "??" gives the GTNW back.
    static func image(_ card: String) -> NSImage {
        if let i = cache[card] { return i }
        let img = card == "??" ? back() : face(card)
        cache[card] = img
        return img
    }

    private static func face(_ card: String) -> NSImage {
        let w: CGFloat = 256, h: CGFloat = 358
        let img = NSImage(size: NSSize(width: w, height: h))
        img.lockFocus()
        NSColor(white: 0.97, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: w, height: h), xRadius: 18, yRadius: 18).fill()
        NSColor(red: 0.0, green: 0.55, blue: 0.65, alpha: 1).setStroke()
        let border = NSBezierPath(roundedRect: NSRect(x: 8, y: 8, width: w - 16, height: h - 16), xRadius: 12, yRadius: 12)
        border.lineWidth = 3
        border.stroke()
        let color = isRed(card) ? NSColor(red: 0.82, green: 0.08, blue: 0.12, alpha: 1) : NSColor(red: 0.06, green: 0.07, blue: 0.12, alpha: 1)
        let suit = String(card.last ?? "?")
        let rank = String(card.dropLast())
        let corner: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 52, weight: .bold), .foregroundColor: color]
        let corner2: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 44), .foregroundColor: color]
        (rank as NSString).draw(at: NSPoint(x: 18, y: h - 70), withAttributes: corner)
        (suit as NSString).draw(at: NSPoint(x: 20, y: h - 120), withAttributes: corner2)
        // Bottom-right corner, upside down.
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform(); t.translateX(by: w, yBy: 0); t.rotate(byDegrees: 180); t.translateX(by: 0, yBy: -h); t.concat()
        (rank as NSString).draw(at: NSPoint(x: 18, y: h - 70), withAttributes: corner)
        (suit as NSString).draw(at: NSPoint(x: 20, y: h - 120), withAttributes: corner2)
        NSGraphicsContext.restoreGraphicsState()
        let big: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: ["J", "Q", "K"].contains(rank) ? 90 : 130), .foregroundColor: color]
        let label = ["J", "Q", "K"].contains(rank) ? rank + suit : suit
        let sz = (label as NSString).size(withAttributes: big)
        (label as NSString).draw(at: NSPoint(x: (w - sz.width) / 2, y: (h - sz.height) / 2), withAttributes: big)
        img.unlockFocus()
        return img
    }

    /// GTNW back: navy, a neon vector grid, a radar sweep and the WOPR wordmark.
    private static func back() -> NSImage {
        let w: CGFloat = 256, h: CGFloat = 358
        let img = NSImage(size: NSSize(width: w, height: h))
        img.lockFocus()
        NSColor(red: 0.02, green: 0.06, blue: 0.14, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: w, height: h), xRadius: 18, yRadius: 18).fill()
        ArcadeTheme.neonCyan.withAlphaComponent(0.35).setStroke()
        for x in stride(from: CGFloat(16), to: w, by: 20) { let p = NSBezierPath(); p.move(to: NSPoint(x: x, y: 10)); p.line(to: NSPoint(x: x, y: h - 10)); p.lineWidth = 1; p.stroke() }
        for y in stride(from: CGFloat(16), to: h, by: 20) { let p = NSBezierPath(); p.move(to: NSPoint(x: 10, y: y)); p.line(to: NSPoint(x: w - 10, y: y)); p.lineWidth = 1; p.stroke() }
        ArcadeTheme.neonCyan.setStroke()
        let rim = NSBezierPath(roundedRect: NSRect(x: 8, y: 8, width: w - 16, height: h - 16), xRadius: 12, yRadius: 12)
        rim.lineWidth = 4; rim.stroke()
        for r in [40.0, 70.0, 100.0] {
            let c = NSBezierPath(ovalIn: NSRect(x: w / 2 - r, y: h / 2 - r, width: 2 * r, height: 2 * r)); c.lineWidth = 2; c.stroke()
        }
        ArcadeTheme.terminalGreen.withAlphaComponent(0.6).setFill()
        let sweep = NSBezierPath()
        sweep.move(to: NSPoint(x: w / 2, y: h / 2))
        sweep.appendArc(withCenter: NSPoint(x: w / 2, y: h / 2), radius: 100, startAngle: 40, endAngle: 75)
        sweep.close(); sweep.fill()
        let txt: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 34, weight: .heavy), .foregroundColor: ArcadeTheme.terminalAmber]
        let s = "GTNW" as NSString
        let sz = s.size(withAttributes: txt)
        s.draw(at: NSPoint(x: (w - sz.width) / 2, y: 24), withAttributes: txt)
        img.unlockFocus()
        return img
    }

    /// A card node lying flat: the face on top (+y) and the back underneath. `faceUp` false shows the back.
    static func node(_ card: String) -> SCNNode {
        let b = SCNBox(width: size.width, height: 0.012, length: size.height, chamferRadius: 0.004)
        let edge = PieceFactory.material(NSColor(white: 0.92, alpha: 1), metal: 0, rough: 0.6)
        let top = SCNMaterial()
        top.lightingModel = .physicallyBased
        top.diffuse.contents = image(card == "??" ? "??" : card)
        top.roughness.contents = 0.45
        top.diffuse.intensity = 0.7   // white faces stay under the bloom threshold
        top.metalness.contents = 0
        let bottom = SCNMaterial()
        bottom.lightingModel = .physicallyBased
        bottom.diffuse.contents = image("??")
        bottom.roughness.contents = 0.45
        // SCNBox: front, right, back, left, top, bottom.
        b.materials = [edge, edge, edge, edge, top, bottom]
        let n = SCNNode(geometry: b)
        n.name = "card:\(card)"
        n.castsShadow = true
        return n
    }
}

extension ArcadeBoardView.Coordinator {
    // MARK: - Table

    func buildFeltTable(w: CGFloat, d: CGFloat, players: Int) {
        let tw = w + 3.2, td = d + 3.0
        let felt = SCNBox(width: tw, height: 0.3, length: td, chamferRadius: 0.6)
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(red: 0.02, green: 0.20, blue: 0.12, alpha: 1)
        m.roughness.contents = 0.95
        m.metalness.contents = 0
        felt.materials = [m]
        let n = SCNNode(geometry: felt); n.position = SCNVector3(0, -0.16, 0)
        boardNode.addChildNode(n)
        let rail = SCNBox(width: tw + 0.5, height: 0.36, length: td + 0.5, chamferRadius: 0.75)
        rail.materials = [PieceFactory.material(NSColor(red: 0.08, green: 0.05, blue: 0.04, alpha: 1), metal: 0.3, rough: 0.35)]
        let r = SCNNode(geometry: rail); r.position = SCNVector3(0, -0.2, 0)
        boardNode.addChildNode(r)
        let neon = SCNBox(width: tw + 0.08, height: 0.03, length: td + 0.08, chamferRadius: 0.62)
        let nm = Self.material(ArcadeTheme.neonCyan, emission: 0.8)
        if RenderQuality.live.shaderEffects { nm.shaderModifiers = [.fragment: MetalFX.scanlineFragment] }
        neon.materials = [nm]
        let nn = SCNNode(geometry: neon); nn.position = SCNVector3(0, -0.04, 0)   // just below the felt top: only the rim shows
        boardNode.addChildNode(nn)
        // A GTNW sigil printed in the felt.
        addText("WOPR", at: SCNVector3(0, -0.005, 0), size: 0.9, color: NSColor(red: 0.05, green: 0.35, blue: 0.22, alpha: 1), to: boardNode).constraints = nil
        boardNode.childNodes.last?.eulerAngles.x = -.pi / 2
        // The robots playing the hand, one per seat around the table.
        for s in 0..<players {
            let a = Double.pi / 2 + 2 * Double.pi * Double(s) / Double(players)
            let p = SCNVector3(CGFloat(cos(a)) * (tw / 2 + 1.0), 0, CGFloat(sin(a)) * (td / 2 + 1.0))
            let rank = s == 1 && controller.kind.rawValue == "blackjack" ? 5 : [5, 4, 3, 2, 1, 0][s % 6]
            let bot = robot(rank: rank, owner: s, scale: 1.6)
            bot.position = p
            bot.eulerAngles.y = atan2(-p.x, -p.z)
            bot.name = "seat:\(s)"
            boardNode.addChildNode(bot)
            seatRobots[s] = bot
        }
    }

    var deckPosition: SCNVector3 { SCNVector3(CGFloat(bounds.minX) - 1.4, 0.3, 0) }

    func cardPos(_ c: Cell) -> SCNVector3 { pos(c, lift: 0.02) }

    // MARK: - Cards (instant)

    func showCards(_ snap: ArcadeSnapshot) {
        guard cardMode else { return }
        for (c, face) in snap.cards {
            if cardSig[c] == face, let n = cardNodes[c] {
                n.removeAllActions(); n.position = cardPos(c); n.eulerAngles = SCNVector3Zero; n.opacity = 1
                continue
            }
            cardNodes[c]?.removeFromParentNode()
            let n = CardArt.node(face)
            n.position = cardPos(c)
            cardNode.addChildNode(n)
            cardNodes[c] = n
            cardSig[c] = face
        }
        for c in Array(cardNodes.keys) where snap.cards[c] == nil {
            cardNodes[c]?.removeFromParentNode(); cardNodes[c] = nil; cardSig[c] = nil
        }
        // Chips, markers and labels are redrawn each state (cheap).
        for (c, count) in snap.chips {
            staticNode.addChildNode(chipStack(c, count: count, owner: snap.chipOwners[c]))
        }
        for (c, m) in snap.markers where m != "??" {
            addText(m, at: cardPos(c), dz: snap.cards[c] != nil ? -0.75 : 0, lift: 0.45, size: 0.3, color: ArcadeTheme.terminalAmber, to: staticNode)
        }
        for (c, l) in snap.labels {
            addText(l, at: cardPos(c), dz: 0.72, lift: 0.05, size: 0.22, color: ArcadeTheme.neonCyan, to: staticNode)
        }
    }

    /// A chip stack: height grows with the log of the amount; seat colour, or gold for an unowned pot.
    func chipStack(_ c: Cell, count: Int, owner: Int?) -> SCNNode {
        let n = SCNNode()
        n.position = cardPos(c)
        n.name = "cell:\(c.col),\(c.row)"
        let color = owner.map(ArcadeTheme.seatColor) ?? ArcadeTheme.selection
        let chips = max(1, min(14, Int(log2(Double(max(1, count)))) + 1))
        let geo = SCNCylinder(radius: 0.2, height: 0.05)
        let mat = PieceFactory.material(color, metal: 0.2, rough: 0.35, emission: color.withAlphaComponent(0.25))
        let stripe = PieceFactory.material(.white, metal: 0, rough: 0.4)
        geo.materials = [mat, stripe, stripe]
        for k in 0..<chips {
            let chip = SCNNode(geometry: geo)
            chip.position = SCNVector3(CGFloat(k % 2) * 0.02, 0.03 + CGFloat(k) * 0.052, 0)
            n.addChildNode(chip)
        }
        return n
    }

    // MARK: - Card animation

    /// Deals, plays, flips and sweeps, with the seat robots' reactions. Calls `done` when all has landed.
    func animateCards(_ p: ArcadeCardPlan, after: ArcadeSnapshot, speed: Double, done: @escaping () -> Void) {
        let k = 1 / max(0.1, speed)
        var longest = 0.0
        // Played/moved: lift, travel, land (and turn over if the face changed).
        for (i, m) in p.moved.enumerated() {
            guard let n = cardNodes[m.from] else { continue }
            cardNodes[m.from] = nil; cardSig[m.from] = nil
            let t = 0.45 * k, delay = 0.08 * Double(i) * k
            let from = n.position, to = cardPos(m.to)
            n.runAction(.sequence([.wait(duration: delay), Effects.arc(from: from, to: to, height: 0.8, duration: t)]), forKey: "anim")
            if (after.cards[m.to] == "??") != (n.name == "card:??") { flip(n, to: after.cards[m.to] ?? "??", delay: delay, duration: t) }
            longest = max(longest, delay + t)
        }
        // Dealt: from the shoe/deck, spinning in, then turned face up.
        for (i, c) in p.dealt.enumerated() {
            let face = after.cards[c] ?? "??"
            let n = CardArt.node("??")
            n.position = deckPosition
            cardNode.addChildNode(n)
            let t = 0.4 * k, delay = 0.12 * Double(i) * k
            n.runAction(.sequence([.wait(duration: delay), .group([Effects.arc(from: deckPosition, to: cardPos(c), height: 0.6, duration: t),
                                                                   .rotateBy(x: 0, y: .pi * 2, z: 0, duration: t)])]), forKey: "anim")
            if face != "??" { flip(n, to: face, delay: delay + t, duration: 0.25 * k) }
            transientCards.append(n)
            longest = max(longest, delay + t + (face != "??" ? 0.25 * k : 0))
            SoundPlayer.shared.play(.click)
        }
        for c in p.flipped {
            guard let n = cardNodes[c] else { continue }
            flip(n, to: after.cards[c] ?? "??", delay: 0, duration: 0.3 * k)
            longest = max(longest, 0.3 * k)
        }
        // Swept: the trick/hand slides to the winner's robot (or back to the deck).
        let sweepTarget = p.sweepTo.flatMap { seatRobots[$0]?.position } ?? deckPosition
        for (i, s) in p.swept.enumerated() {
            guard let n = cardNodes[s.cell] else { continue }
            cardNodes[s.cell] = nil; cardSig[s.cell] = nil
            let t = 0.4 * k, delay = 0.25 * k + 0.04 * Double(i) * k
            n.runAction(.sequence([.wait(duration: delay), .group([.move(to: SCNVector3(sweepTarget.x, 0.1, sweepTarget.z), duration: t), .fadeOut(duration: t)]),
                                   .removeFromParentNode()]), forKey: "anim")
            longest = max(longest, delay + t)
        }
        if !p.swept.isEmpty { SoundPlayer.shared.play(.whoosh) }
        for s in p.cheer { cheer(s, speed: speed) }
        for s in p.slump { slump(s, speed: speed) }
        for c in p.explode { cardBlast(at: cardPos(c), speed: speed) }
        if !p.cheer.isEmpty || !p.slump.isEmpty || !p.explode.isEmpty { longest = max(longest, 0.9 * k) }
        later(longest + 0.05, done)
    }

    /// Turns a card over (a half-turn about its long axis) swapping the face at the midpoint.
    func flip(_ n: SCNNode, to face: String, delay: Double, duration t: Double) {
        n.runAction(.sequence([.wait(duration: delay),
                               .group([.rotateBy(x: 0, y: 0, z: .pi / 2, duration: t / 2), .moveBy(x: 0, y: 0.25, z: 0, duration: t / 2)]),
                               .run { node in DispatchQueue.main.async {
                                   if let g = node.geometry as? SCNBox { g.materials[4].diffuse.contents = CardArt.image(face) }
                                   node.name = "card:\(face)"
                                   node.eulerAngles.z = -.pi / 2
                               } },
                               .group([.rotateBy(x: 0, y: 0, z: .pi / 2, duration: t / 2), .moveBy(x: 0, y: -0.25, z: 0, duration: t / 2)])]), forKey: "flip")
        SoundPlayer.shared.play(.click)
    }

    // MARK: - Seat robots react

    func cheer(_ seat: Int, speed: Double) {
        guard let bot = seatRobots[seat] else { return }
        let k = 1 / max(0.1, speed)
        let model = bot.childNode(withName: "model", recursively: false) ?? bot
        bot.runAction(.sequence([.moveBy(x: 0, y: 0.45, z: 0, duration: 0.18 * k), .moveBy(x: 0, y: -0.45, z: 0, duration: 0.18 * k),
                                 .moveBy(x: 0, y: 0.25, z: 0, duration: 0.12 * k), .moveBy(x: 0, y: -0.25, z: 0, duration: 0.12 * k)]), forKey: "react")
        model.runAction(.rotateBy(x: 0, y: 2 * .pi, z: 0, duration: 0.5 * k), forKey: "react")
        let fx = SCNNode()
        fx.position = SCNVector3(bot.position.x, 1.3, bot.position.z)
        fx.addParticleSystem(Effects.burst(color: ArcadeTheme.seatColor(seat), count: 140, speed: 1.4, size: 0.05, life: 0.7, gravity: false))
        fxNode.addChildNode(fx)
        fx.runAction(.sequence([.wait(duration: 1.2), .removeFromParentNode()]))
        SoundPlayer.shared.play(.victory)
    }

    func slump(_ seat: Int, speed: Double) {
        guard let bot = seatRobots[seat] else { return }
        let k = 1 / max(0.1, speed)
        let model = bot.childNode(withName: "model", recursively: false) ?? bot
        model.runAction(.sequence([.rotateBy(x: 0.45, y: 0, z: 0, duration: 0.3 * k), .wait(duration: 0.6 * k), .rotateBy(x: -0.45, y: 0, z: 0, duration: 0.3 * k)]), forKey: "react")
        bot.enumerateHierarchy { n, _ in
            if n.name == "eye" { n.runAction(.sequence([.fadeOpacity(to: 0.1, duration: 0.25 * k), .wait(duration: 0.6 * k), .fadeOpacity(to: 1, duration: 0.3 * k)])) }
        }
        SoundPlayer.shared.play(.powerDown)
    }

    /// A small explosion on the table (Q♠ in Hearts, a bust): fireball, sparks, a shockwave and, with carnage on,
    /// a scorch mark on the felt.
    func cardBlast(at p: SCNVector3, speed: Double) {
        let fx = SCNNode()
        fx.position = SCNVector3(p.x, 0.3, p.z)
        fx.addParticleSystem(Effects.burst(color: NSColor(red: 1, green: 0.5, blue: 0.1, alpha: 1), count: 320, speed: 1.6, size: 0.1, life: 0.6, gravity: false))
        fx.addParticleSystem(Effects.burst(color: .white, count: 160, speed: 2.6, size: 0.04, life: 0.5))
        let light = SCNLight(); light.type = .omni; light.color = NSColor(red: 1, green: 0.55, blue: 0.2, alpha: 1); light.intensity = 5000
        fx.light = light
        fx.runAction(.sequence([.customAction(duration: 0.4) { n, t in n.light?.intensity = 5000 * (1 - t / 0.4) }, .wait(duration: 1), .removeFromParentNode()]))
        fxNode.addChildNode(fx)
        post?.shockwave(at: fx.position, on: fx, strength: 0.03)
        if prefs.carnage > 0 {
            let scorch = SCNNode(geometry: SCNCylinder(radius: 0.35, height: 0.002))
            scorch.geometry?.materials = [MetalFX.decal(BattleStage.stainScorch, rough: 0.9)]
            scorch.position = SCNVector3(p.x, 0.004, p.z)
            scorch.name = "scar"
            scarsNode.addChildNode(scorch)
        }
        SoundPlayer.shared.play(.cannon)
    }
}
