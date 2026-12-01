//
//  MetalFX.swift
//  GTNW Chess — Metal shader modifiers and the full-screen post-process technique.
//
//  Shader modifiers (compiled once by SceneKit, per-material uniforms):
//    robot surface  – `energy` (0…1) pulses the attacker's armour with its own colour; `dissolve` (0…1) burns the
//                     defeated robot away from a noisy edge that glows white-hot. Both 0 = the original look.
//    decal surface  – scorch and oil marks keep a wet, rainbow thin-film sheen that shifts with the view angle.
//    flame geometry – fire billboards wobble like rising heat.
//    scanline frag. – the arcade's neon glow carries faint CRT scanlines.
//  PostFX (SCNTechnique + PostFX.metal): a shockwave ring that refracts the frame, heat shimmer around fires, and
//  the arcade's scanline/phosphor pass. Ultra only.
//

import AppKit
@preconcurrency import SceneKit

enum MetalFX {
    static let robotSurface = """
        #pragma arguments
        float energy;
        float dissolve;
        #pragma body
        if (energy > 0.0) {
            float pulse = 0.55 + 0.45 * sin(scn_frame.time * 16.0);
            _surface.emission.rgb += (_surface.diffuse.rgb * 1.6 + float3(0.25)) * energy * pulse;
        }
        if (dissolve > 0.0) {
            float3 wp = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
            float3 c = floor(wp * 22.0);
            float n = fract(sin(dot(c, float3(12.9898, 78.233, 37.719))) * 43758.5453);
            n = n * 0.55 + 0.45 * fract(sin(dot(floor(wp * 7.0), float3(39.3468, 11.135, 83.155))) * 24634.6345);
            if (n < dissolve) { discard_fragment(); }
            float edge = 1.0 - smoothstep(0.0, 0.09, n - dissolve);
            _surface.emission.rgb += float3(5.0, 1.6, 0.35) * edge;
            _surface.diffuse.rgb *= 1.0 - 0.7 * dissolve;
        }
        """

    /// Eyes and glow rings breathe (robot glow materials, on top of the robot modifier).
    static let glowSurface = robotSurface + """

        _surface.emission.rgb *= 0.82 + 0.3 * (0.5 + 0.5 * sin(scn_frame.time * 2.6));
        """

    /// Hologram highlight squares: scrolling scan bands and a bright rim.
    static let hologramSurface = """
        float3 wp = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
        float2 uv = fract(wp.xz);   // chess tiles are centred on half-integers, so this is 0…1 across a tile
        float band = 0.65 + 0.35 * sin((uv.y * 18.0 - scn_frame.time * 3.0) * 3.14159);
        float2 e = min(uv, 1.0 - uv);
        float rim = 1.0 - smoothstep(0.0, 0.08, min(e.x, e.y));
        _surface.emission.rgb *= band + rim * 1.4;
        _surface.diffuse.a *= band + rim;
        """

    static let decalSurface = """
        float f = clamp(dot(_surface.normal, _surface.view), 0.0, 1.0);
        float3 film = 0.5 + 0.5 * cos(6.2831 * (f * 2.2 + float3(0.0, 0.33, 0.67)));
        _surface.emission.rgb += film * 0.07 * (1.0 - f * 0.6);
        """

    static let flameGeometry = """
        float k = _geometry.position.y + 0.5;
        _geometry.position.x += sin(scn_frame.time * 11.0 + _geometry.position.y * 9.0) * 0.06 * k;
        _geometry.position.z += cos(scn_frame.time * 9.0 + _geometry.position.y * 7.0) * 0.04 * k;
        """

    static let scanlineFragment = """
        float s = 0.86 + 0.14 * sin(_surface.position.y * 220.0 + scn_frame.time * 6.0);
        _output.color.rgb *= s;
        """

    /// Robot materials get the energy/dissolve modifier (High/Ultra); uniforms start at 0. Glow materials also pulse.
    static func prepareRobot(_ materials: [SCNMaterial], glow: SCNMaterial) {
        guard RenderQuality.live.shaderEffects else { return }
        for m in materials + [glow] {
            m.shaderModifiers = [.surface: m === glow ? glowSurface : robotSurface]
            m.setValue(0.0, forKey: "energy")
            m.setValue(0.0, forKey: "dissolve")
        }
    }

    static func hasRobotModifier(_ m: SCNMaterial) -> Bool {
        let src = m.shaderModifiers?[.surface]
        return src == robotSurface || src == glowSurface
    }

    /// Gives one robot private copies of its (faction-shared) materials, so its uniforms can animate alone.
    static func isolate(_ node: SCNNode) {
        var copies: [ObjectIdentifier: SCNMaterial] = [:]
        node.enumerateHierarchy { n, _ in
            guard let g = n.geometry, g.materials.contains(where: hasRobotModifier) else { return }
            g.materials = g.materials.map { m in
                guard hasRobotModifier(m) else { return m }
                if let c = copies[ObjectIdentifier(m)] { return c }
                let c = m.copy() as! SCNMaterial
                copies[ObjectIdentifier(m)] = c
                return c
            }
        }
    }

    /// Hologram look for a highlight overlay material (High/Ultra).
    static func hologram(_ m: SCNMaterial) {
        guard RenderQuality.live.shaderEffects else { return }
        m.shaderModifiers = [.surface: hologramSurface]
    }

    /// A procedural HDR environment for image-based lighting: a dim war-room / space-station interior (dark
    /// bulkheads, rows of ceiling light strips well above 1.0, coloured status strips at the horizon and a deep-space
    /// window band) so metallic robots have something to reflect. Equirectangular, float RGBA, extended linear sRGB.
    static func environmentMap(accent: NSColor = NSColor(red: 0.2, green: 0.9, blue: 1, alpha: 1),
                               warm: NSColor = NSColor(red: 1, green: 0.6, blue: 0.25, alpha: 1)) -> CGImage? {
        let w = 1024, h = 512
        guard let cs = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 32, bytesPerRow: w * 16, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue
                                    | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(colorSpace: cs, components: [r, g, b, 1]) ?? .black }
        func rgb(_ c: NSColor, _ k: CGFloat) -> CGColor {
            let d = c.usingColorSpace(.deviceRGB) ?? c
            return col(d.redComponent * k, d.greenComponent * k, d.blueComponent * k)
        }
        // CG's origin is bottom-left: y = 0 is the floor, y = h the ceiling.
        if let grad = CGGradient(colorsSpace: cs, colors: [col(0.010, 0.010, 0.016), col(0.035, 0.04, 0.06), col(0.02, 0.022, 0.035),
                                                           col(0.05, 0.055, 0.08)] as CFArray, locations: [0, 0.45, 0.6, 1]) {
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: h), options: [])
        }
        for i in 0..<16 {   // bulkhead ribs
            ctx.setFillColor(col(0.008, 0.008, 0.012))
            ctx.fill(CGRect(x: i * w / 16, y: 0, width: 6, height: h))
        }
        ctx.setFillColor(col(0.004, 0.004, 0.012))   // deep-space window band
        ctx.fill(CGRect(x: 0, y: Int(Double(h) * 0.56), width: w, height: Int(Double(h) * 0.08)))
        var seed: UInt64 = 0x5EED
        for _ in 0..<160 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let x = CGFloat(seed >> 40 & 1023), y = CGFloat(Double(h) * 0.56) + CGFloat(seed >> 20 & 0x3F) * CGFloat(h) * 0.08 / 64
            ctx.setFillColor(col(2, 2, 2.2))
            ctx.fill(CGRect(x: x, y: y, width: 1.5, height: 1.5))
        }
        ctx.setFillColor(rgb(accent, 3))   // status strips at the horizon
        ctx.fill(CGRect(x: 0, y: Int(Double(h) * 0.5), width: w, height: 3))
        for i in stride(from: 0, to: w, by: 128) {
            ctx.setFillColor(rgb(warm, 4))
            ctx.fill(CGRect(x: i + 40, y: Int(Double(h) * 0.47), width: 46, height: 4))
        }
        for row in 0..<3 {   // ceiling light panels: the bright highlights in the chrome
            for i in 0..<6 {
                ctx.setFillColor(col(9, 9, 8.5))
                ctx.fill(CGRect(x: i * w / 6 + 30 + row * 40, y: h - 40 - row * 46, width: 90, height: 12))
            }
        }
        ctx.setFillColor(col(14, 13.5, 12.5))   // the big soft key panel overhead
        ctx.fill(CGRect(x: w / 2 - 110, y: h - 18, width: 220, height: 18))
        return ctx.makeImage()
    }

    private static func robotMaterials(_ node: SCNNode) -> [SCNMaterial] {
        var seen = Set<ObjectIdentifier>(), out: [SCNMaterial] = []
        node.enumerateHierarchy { n, _ in
            for m in n.geometry?.materials ?? [] where hasRobotModifier(m) && seen.insert(ObjectIdentifier(m)).inserted { out.append(m) }
        }
        return out
    }

    /// Sets the attacker's energy glow (0 = off).
    static func setEnergy(_ node: SCNNode, _ x: Double) {
        for m in robotMaterials(node) { m.setValue(x, forKey: "energy") }
    }

    /// Burns the robot away over `duration`. Falls back to a fade where shader effects are off.
    static func dissolve(_ node: SCNNode, duration: Double) -> SCNAction {
        let mats = robotMaterials(node)
        guard !mats.isEmpty else { return .fadeOut(duration: duration) }
        return .customAction(duration: duration) { _, t in
            let x = Double(t) / max(0.0001, duration)
            for m in mats { m.setValue(min(1, x * 1.05), forKey: "dissolve") }
        }
    }

    static func resetRobot(_ node: SCNNode) {
        for m in robotMaterials(node) { m.setValue(0.0, forKey: "energy"); m.setValue(0.0, forKey: "dissolve") }
    }

    /// Wet decal material: PBR, glossy, with the thin-film sheen.
    static func decal(_ color: NSColor, rough: CGFloat = 0.12) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.metalness.contents = 0.2
        m.roughness.contents = rough
        m.writesToDepthBuffer = false
        if RenderQuality.live.shaderEffects { m.shaderModifiers = [.surface: decalSurface] }
        return m
    }
}

/// The full-screen Metal pass. One instance per view; BattleStage drives its uniforms.
final class PostFX: @unchecked Sendable {
    let technique: SCNTechnique?
    weak var renderer: (AnyObject & SCNSceneRenderer)?
    private var shock = SCNVector4(0, 0, 0, 0)       // uv x, uv y, radius, strength
    private var heat = SCNVector4(0, 0, 0, 0)        // uv x, uv y, radius, strength
    private var look = SCNVector4(0, 0, 0, 0)        // time, scanlines, vignette pulse, unused

    init(scanlines: Bool) {
        let dict: [String: Any] = [
            "passes": ["gtnw_post": [
                "draw": "DRAW_QUAD",
                "metalVertexShader": "gtnw_post_vertex",
                "metalFragmentShader": "gtnw_post_fragment",
                "inputs": ["colorSampler": "COLOR", "shock": "shock", "heat": "heat", "look": "look"],
                "outputs": ["color": "COLOR"],
            ] as [String: Any]],
            "sequence": ["gtnw_post"],
            "symbols": ["shock": ["type": "vec4"], "heat": ["type": "vec4"], "look": ["type": "vec4"]],
        ]
        technique = SCNTechnique(dictionary: dict)
        look.y = scanlines ? 1 : 0
        push()
    }

    private func push() {
        technique?.setObject(NSValue(scnVector4: shock), forKeyedSubscript: "shock" as NSString)
        technique?.setObject(NSValue(scnVector4: heat), forKeyedSubscript: "heat" as NSString)
        technique?.setObject(NSValue(scnVector4: look), forKeyedSubscript: "look" as NSString)
    }

    /// Viewport size for renderers that aren't views (offscreen SCNRenderer).
    var viewport = CGSize(width: 1280, height: 800)

    private func uv(_ world: SCNVector3) -> (CGFloat, CGFloat)? {
        guard let r = renderer else { return nil }
        let p = r.projectPoint(world)
        // SCNView projects in view points with y up; SCNRenderer in the viewport, y up as well.
        let size = (r as? SCNView)?.bounds.size ?? viewport
        guard size.width > 0, size.height > 0, p.z > 0, p.z < 1 else { return nil }
        return (p.x / size.width, p.y / size.height)
    }

    /// Starts a shockwave ring at a world point. `driver` runs the expansion.
    func shockwave(at world: SCNVector3, on driver: SCNNode, duration: Double = 0.6, strength: CGFloat = 0.035) {
        guard technique != nil else { return }
        DispatchQueue.main.async { [self] in
            guard let (x, y) = uv(world) else { return }
            driver.runAction(.customAction(duration: duration) { [self] _, t in
                let k = t / CGFloat(max(0.0001, duration))
                shock = SCNVector4(x, y, 0.02 + 0.55 * k, strength * (1 - k))
                look.x += 0.016
                push()
            }, forKey: "postfx-shock")
        }
    }

    /// Heat shimmer around a fire for `duration` seconds.
    func shimmer(at world: SCNVector3, on driver: SCNNode, duration: Double, strength: CGFloat = 0.006) {
        guard technique != nil else { return }
        DispatchQueue.main.async { [self] in
            guard let (x, y) = uv(world) else { return }
            driver.runAction(.customAction(duration: duration) { [self] _, t in
                let fade = min(1, min(t * 4, (CGFloat(duration) - t) * 2))
                heat = SCNVector4(x, y - 0.06, 0.16, strength * max(0, fade))
                look.x += 0.016
                push()
            }, forKey: "postfx-heat")
        }
    }

    func reset() {
        shock = SCNVector4(0, 0, 0, 0)
        heat = SCNVector4(0, 0, 0, 0)
        push()
    }
}
