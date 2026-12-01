//
//  Effects.swift
//  GTNW Chess
//
//  Reusable battle building blocks made from SceneKit primitives and particle systems: spark bursts, beams,
//  projectiles, shockwave rings, debris and stardust. All generated in code.
//

import SceneKit
import AppKit

enum Effects {
    /// A soft round particle sprite, generated once.
    static let sprite: NSImage = {
        let size = 32
        let img = NSImage(size: NSSize(width: size, height: size))
        img.lockFocus()
        let g = NSGradient(colors: [NSColor.white, NSColor.white.withAlphaComponent(0)])
        g?.draw(in: NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: size, height: size)), relativeCenterPosition: .zero)
        img.unlockFocus()
        return img
    }()

    static func color(_ base: NSColor, hueShift: Double) -> NSColor {
        guard let c = base.usingColorSpace(.deviceRGB) else { return base }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: (h + CGFloat(hueShift) * 0.12).truncatingRemainder(dividingBy: 1), saturation: s, brightness: b, alpha: a)
    }

    static func burst(color: NSColor, count: CGFloat = 160, speed: CGFloat = 2.2, size: CGFloat = 0.06, life: CGFloat = 0.6,
                      gravity: Bool = true) -> SCNParticleSystem {
        let p = SCNParticleSystem()
        p.particleImage = sprite
        p.birthRate = count * RenderQuality.live.particleScale
        p.emissionDuration = 0.08
        p.loops = false
        p.particleLifeSpan = life
        p.particleLifeSpanVariation = life * 0.4
        p.particleVelocity = speed
        p.particleVelocityVariation = speed * 0.6
        p.spreadingAngle = 180
        p.particleSize = size
        p.particleSizeVariation = size * 0.5
        p.particleColor = color
        p.particleColorVariation = SCNVector4(0.05, 0.1, 0.2, 0)
        p.blendMode = .additive
        p.isAffectedByGravity = gravity
        p.acceleration = gravity ? SCNVector3(0, -2.5, 0) : SCNVector3Zero
        let fade = CAKeyframeAnimation()
        fade.values = [1.0, 1.0, 0.0]
        fade.keyTimes = [0, 0.6, 1]
        p.propertyControllers = [.opacity: SCNParticlePropertyController(animation: fade)]
        return p
    }

    static func stardust(color: NSColor) -> SCNParticleSystem {
        let p = burst(color: color, count: 260, speed: 0.4, size: 0.04, life: 1.4, gravity: false)
        p.emissionDuration = 0.9
        p.acceleration = SCNVector3(0, 1.4, 0)
        p.emitterShape = SCNCylinder(radius: 0.2, height: 1.0)
        p.birthLocation = .volume
        return p
    }

    static func glowMaterial(_ c: NSColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = c
        m.emission.contents = c
        m.blendMode = .add
        m.writesToDepthBuffer = false
        return m
    }

    static func beam(from a: SCNVector3, to b: SCNVector3, color: NSColor, radius: CGFloat = 0.05) -> SCNNode {
        let dx = b.x - a.x, dy = b.y - a.y, dz = b.z - a.z
        let len = sqrt(dx * dx + dy * dy + dz * dz)
        let cyl = SCNCylinder(radius: radius, height: len)
        cyl.materials = [glowMaterial(color)]
        let n = SCNNode(geometry: cyl)
        n.name = "fx:beam"
        n.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
        n.look(at: b, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 1, 0))
        let core = SCNCylinder(radius: radius * 0.4, height: len)
        core.materials = [glowMaterial(.white)]
        n.addChildNode(SCNNode(geometry: core))
        return n
    }

    static func orb(_ color: NSColor, radius: CGFloat = 0.07) -> SCNNode {
        let s = SCNSphere(radius: radius)
        s.materials = [glowMaterial(color)]
        let n = SCNNode(geometry: s)
        n.name = "fx:orb"
        return n
    }

    static func ring(_ color: NSColor) -> SCNNode {
        let t = SCNTorus(ringRadius: 0.3, pipeRadius: 0.025)
        t.materials = [glowMaterial(color)]
        let n = SCNNode(geometry: t)
        n.name = "fx:ring"
        return n
    }

    static func block(_ material: SCNMaterial?, size: CGFloat) -> SCNNode {
        let b = SCNBox(width: size, height: size, length: size, chamferRadius: size * 0.1)
        if let material { b.materials = [material] }
        let n = SCNNode(geometry: b)
        n.name = "fx:block"
        return n
    }

    /// An arc from a to b peaking `height` above the higher end.
    static func arc(from a: SCNVector3, to b: SCNVector3, height: CGFloat, duration: Double) -> SCNAction {
        SCNAction.customAction(duration: duration) { node, t in
            let k = CGFloat(t) / CGFloat(max(duration, 0.0001))
            let x = a.x + (b.x - a.x) * k, z = a.z + (b.z - a.z) * k
            let y = a.y + (b.y - a.y) * k + height * 4 * k * (1 - k)
            node.position = SCNVector3(x, y, z)
        }
    }

    // MARK: - Fire, smoke, water, gore

    /// A looping fire emitter (stop it by removing the node). `size` scales the flames.
    static func fire(size: CGFloat = 1, duration: CGFloat = 0) -> SCNParticleSystem {
        let p = SCNParticleSystem()
        p.particleImage = sprite
        p.birthRate = 140 * size * RenderQuality.live.particleScale
        p.loops = duration == 0
        p.emissionDuration = duration == 0 ? 1 : duration
        p.particleLifeSpan = 0.55
        p.particleLifeSpanVariation = 0.25
        p.particleVelocity = 0.55 * size
        p.particleVelocityVariation = 0.3 * size
        p.emittingDirection = SCNVector3(0, 1, 0)
        p.spreadingAngle = 18
        p.particleSize = 0.09 * size
        p.particleSizeVariation = 0.04 * size
        p.emitterShape = SCNSphere(radius: 0.12 * size)
        p.birthLocation = .volume
        p.blendMode = .additive
        p.acceleration = SCNVector3(0, 0.9, 0)
        let col = CAKeyframeAnimation()
        col.values = [NSColor(red: 1, green: 0.95, blue: 0.6, alpha: 1), NSColor(red: 1, green: 0.45, blue: 0.05, alpha: 1),
                      NSColor(red: 0.6, green: 0.08, blue: 0.02, alpha: 0)]
        col.keyTimes = [0, 0.4, 1]
        p.propertyControllers = [.color: SCNParticlePropertyController(animation: col)]
        return p
    }

    static func smoke(size: CGFloat = 1) -> SCNParticleSystem {
        let p = SCNParticleSystem()
        p.particleImage = sprite
        p.birthRate = 26 * size * RenderQuality.live.particleScale
        p.loops = true
        p.particleLifeSpan = 2.2
        p.particleVelocity = 0.35
        p.particleVelocityVariation = 0.15
        p.emittingDirection = SCNVector3(0, 1, 0)
        p.spreadingAngle = 14
        p.particleSize = 0.18 * size
        p.particleColor = NSColor(white: 0.08, alpha: 0.55)
        p.blendMode = .alpha
        p.acceleration = SCNVector3(0.08, 0.25, 0)
        let grow = CAKeyframeAnimation()
        grow.values = [0.5, 1.6, 2.6]
        grow.keyTimes = [0, 0.5, 1]
        let fade = CAKeyframeAnimation()
        fade.values = [0.0, 0.6, 0.0]
        fade.keyTimes = [0, 0.2, 1]
        p.propertyControllers = [.size: SCNParticlePropertyController(animation: grow), .opacity: SCNParticlePropertyController(animation: fade)]
        return p
    }

    /// A column of white water (Battleship miss).
    static func splash() -> SCNParticleSystem {
        let p = burst(color: NSColor(red: 0.75, green: 0.9, blue: 1, alpha: 1), count: 520, speed: 2.6, size: 0.05, life: 1.0)
        p.spreadingAngle = 16
        p.emittingDirection = SCNVector3(0, 1, 0)
        p.acceleration = SCNVector3(0, -6.5, 0)
        p.blendMode = .alpha
        return p
    }

    /// Thick hydraulic fluid / oil, sprayed in `dir` (alpha-blended, heavy).
    static func fluid(_ color: NSColor, count: CGFloat, dir: SCNVector3, spread: CGFloat = 40, speed: CGFloat = 3.0) -> SCNParticleSystem {
        let p = burst(color: color, count: count, speed: speed, size: 0.05, life: 1.2)
        p.blendMode = .alpha
        p.spreadingAngle = spread
        p.emittingDirection = dir
        p.acceleration = SCNVector3(0, -7, 0)
        return p
    }

    static let hydraulic = NSColor(red: 0.55, green: 0.02, blue: 0.04, alpha: 1)
    static let oil = NSColor(red: 0.06, green: 0.04, blue: 0.03, alpha: 1)

    /// An additive flame billboard (heat-wobbled by the geometry modifier at High/Ultra).
    static func flameCone(_ color: NSColor, length: CGFloat) -> SCNNode {
        let cone = SCNCone(topRadius: 0.22, bottomRadius: 0.02, height: length)
        cone.heightSegmentCount = 8
        let m = glowMaterial(color)
        if RenderQuality.live.shaderEffects { m.shaderModifiers = [.geometry: MetalFX.flameGeometry] }
        cone.materials = [m]
        let n = SCNNode(geometry: cone)
        n.name = "fx:flame"
        return n
    }

    /// A small missile: a body with a glowing exhaust.
    static func missile(_ color: NSColor) -> SCNNode {
        let body = SCNCapsule(capRadius: 0.025, height: 0.16)
        body.materials = [PieceFactory.material(NSColor(white: 0.75, alpha: 1), metal: 0.9, rough: 0.25)]
        let n = SCNNode(geometry: body)
        n.name = "fx:missile"
        let tail = orb(color, radius: 0.035)
        tail.position = SCNVector3(0, -0.09, 0)
        n.addChildNode(tail)
        return n
    }

    /// A spinning saw disc.
    static func saw(_ color: NSColor) -> SCNNode {
        let disc = SCNCylinder(radius: 0.17, height: 0.012)
        disc.radialSegmentCount = 18
        disc.materials = [PieceFactory.material(NSColor(white: 0.85, alpha: 1), metal: 1, rough: 0.15)]
        let n = SCNNode(geometry: disc)
        n.name = "fx:saw"
        for i in 0..<10 {
            let a = CGFloat(i) / 10 * 2 * .pi
            let tooth = SCNPyramid(width: 0.04, height: 0.05, length: 0.012)
            tooth.materials = [glowMaterial(color)]
            let t = SCNNode(geometry: tooth)
            t.position = SCNVector3(cos(a) * 0.18, 0, sin(a) * 0.18)
            t.eulerAngles = SCNVector3(0, -a, -.pi / 2)
            n.addChildNode(t)
        }
        return n
    }

    /// An electric arc: a jagged glowing polyline from a to b.
    static func bolt(from a: SCNVector3, to b: SCNVector3, color: NSColor, jitter: CGFloat = 0.12) -> SCNNode {
        let n = SCNNode()
        n.name = "fx:bolt"
        var prev = a
        let steps = 6
        for i in 1...steps {
            let k = CGFloat(i) / CGFloat(steps)
            var p = SCNVector3(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k, a.z + (b.z - a.z) * k)
            if i < steps { p.x += CGFloat.random(in: -jitter...jitter); p.y += CGFloat.random(in: -jitter...jitter); p.z += CGFloat.random(in: -jitter...jitter) }
            n.addChildNode(beam(from: prev, to: p, color: color, radius: 0.012))
            prev = p
        }
        return n
    }
}
