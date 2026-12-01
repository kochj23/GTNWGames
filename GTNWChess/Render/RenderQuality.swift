//
//  RenderQuality.swift
//  GTNW Chess — Settings › Graphics › Quality (Standard / High / Ultra): the one switch that maps to every Metal
//  feature both 3D views use (MSAA, frame rate, SSAO, exposure adaptation, colour grading, battle motion blur and
//  depth of field, shader modifiers, the post-process technique, soft-shadow samples and particle budgets).
//  Ultra is the default on Apple silicon.
//

import AppKit
import Metal
@preconcurrency import SceneKit

enum RenderQuality: Int, CaseIterable, Sendable, Identifiable {
    case standard, high, ultra
    var id: Int { rawValue }

    static let key = "gfx.quality"

    static var appleSilicon: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }

    static var defaultLevel: RenderQuality { appleSilicon ? .ultra : .high }

    /// The saved choice (Settings), else Ultra on Apple silicon.
    static var current: RenderQuality {
        if let v = UserDefaults.standard.object(forKey: key) as? Int, let q = RenderQuality(rawValue: v) { return q }
        return defaultLevel
    }

    var title: String { ["Standard", "High", "Ultra"][rawValue] }
    var detail: String {
        switch self {
        case .standard: return "60 fps, 2× MSAA, hard-edged shadows, no post-processing. For older or hot Macs."
        case .high: return "Display refresh rate (120 Hz on ProMotion), 4× MSAA, ambient occlusion, soft shadows, shader effects, battle motion blur."
        case .ultra: return "Everything in High plus depth of field on the battle camera, heat shimmer and shockwave distortion, denser particles and softer shadows."
        }
    }

    var antialiasing: SCNAntialiasingMode { self == .standard ? .multisampling2X : .multisampling4X }
    /// Screen-space ambient occlusion intensity (0 = off).
    var ambientOcclusion: CGFloat { [0, 0.55, 0.9][rawValue] }
    var motionBlur: CGFloat { [0, 0.12, 0.2][rawValue] }
    var depthOfField: Bool { self == .ultra }
    var shaderEffects: Bool { self != .standard }
    /// The full-screen Metal pass (shockwaves, heat shimmer, arcade scanlines).
    var postProcess: Bool { self == .ultra }
    var shadowSamples: Int { [1, 8, 16][rawValue] }
    var exposureAdaptation: Bool { self != .standard }

    /// Particle budget: quality × a GPU factor (Apple-family GPUs get the full count).
    var particleScale: CGFloat { [0.45, 0.8, 1.0][rawValue] * Self.gpuFactor }

    static let gpuFactor: CGFloat = {
        guard let d = MTLCreateSystemDefaultDevice() else { return 0.5 }
        if d.supportsFamily(.apple7) { return 1 }          // M1 and later
        return d.isLowPower ? 0.5 : 0.75
    }()

    /// Cached for the hot paths (particle bursts).
    nonisolated(unsafe) static var live: RenderQuality = current

    /// The frame rate to ask for: the screen's maximum (120 on ProMotion) at High/Ultra, else 60.
    func framesPerSecond(_ screen: NSScreen?) -> Int {
        guard self != .standard else { return 60 }
        return max(60, screen?.maximumFramesPerSecond ?? 60)
    }

    /// View-level settings. Call on create and whenever the quality or window screen changes.
    @MainActor
    func configure(_ view: SCNView) {
        Self.live = self
        view.antialiasingMode = antialiasing
        view.preferredFramesPerSecond = framesPerSecond(view.window?.screen ?? NSScreen.main)
        view.isJitteringEnabled = false
        view.rendersContinuously = true
    }

    /// Camera post-processing for calm play. `arcade` adds the WOPR grade (cooler, punchier).
    func configure(_ cam: SCNCamera, arcade: Bool) {
        cam.wantsHDR = true
        cam.screenSpaceAmbientOcclusionIntensity = ambientOcclusion
        cam.screenSpaceAmbientOcclusionRadius = 0.35
        cam.screenSpaceAmbientOcclusionNormalThreshold = 0.3
        cam.screenSpaceAmbientOcclusionDepthThreshold = 0.2
        cam.wantsExposureAdaptation = exposureAdaptation
        cam.exposureAdaptationBrighteningSpeedFactor = 0.6
        cam.exposureAdaptationDarkeningSpeedFactor = 0.6
        cam.minimumExposure = -0.6
        cam.maximumExposure = 0.6
        cam.motionBlurIntensity = 0
        cam.wantsDepthOfField = false
        if self != .standard {
            cam.vignettingIntensity = arcade ? 0.55 : 0.45
            cam.vignettingPower = 1.2
            cam.saturation = arcade ? 1.12 : 1.05
            cam.contrast = arcade ? 0.12 : 0.06
            cam.colorFringeStrength = arcade ? 0.35 : 0
            cam.colorFringeIntensity = 0.6
        }
    }

    /// Shadow quality for a scene's key light.
    func configure(shadow l: SCNLight) {
        l.castsShadow = true
        l.shadowMode = .deferred
        l.shadowSampleCount = shadowSamples
        l.shadowRadius = self == .standard ? 1 : (self == .ultra ? 4 : 3)
        l.shadowMapSize = self == .ultra ? CGSize(width: 4096, height: 4096) : CGSize(width: 2048, height: 2048)
    }
}
