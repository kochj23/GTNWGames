//
//  BattleStageTests.swift
//  GTNW Chess — the shared battle stage: every gore variant runs to completion and scars the board, Tame (carnage 0)
//  leaves no marks, quick strikes resolve fast, board-game battle plans stay inside each game's attack pool, and the
//  offscreen frame time stays under budget.
//

import XCTest
import SceneKit
import Metal
@testable import GTNWChess

@MainActor
final class BattleStageTests: XCTestCase {
    private struct Rig {
        let scene = SCNScene()
        let scars = SCNNode()
        let cam = SCNNode()
        var stage: BattleStage!
        var r: SCNRenderer!
    }

    private func rig() throws -> Rig {
        guard let dev = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal device") }
        var g = Rig()
        g.cam.camera = SCNCamera()
        g.cam.position = SCNVector3(0, 6, 8)
        g.cam.look(at: SCNVector3Zero)
        g.scene.rootNode.addChildNode(g.cam)
        g.scene.rootNode.addChildNode(g.scars)
        g.stage = BattleStage(scene: g.scene, shakeNodes: [g.scars], scars: g.scars, playSound: { _ in })
        g.r = SCNRenderer(device: dev, options: nil)
        g.r.scene = g.scene
        g.r.pointOfView = g.cam
        g.r.isPlaying = true
        return g
    }

    private func fighters(_ g: Rig, _ plan: BattlePlan) -> (BattleStage.Fighter, BattleStage.Fighter, SCNVector3) {
        let a = PieceFactory.make(plan.attacker, .white), v = PieceFactory.make(plan.victim, .black)
        a.position = SCNVector3(0, 0, 2); v.position = SCNVector3(0, 0, -1)
        g.scene.rootNode.addChildNode(a); g.scene.rootNode.addChildNode(v)
        return (.init(node: a, kind: plan.attacker, palette: .solar, yaw: .pi),
                .init(node: v, kind: plan.victim, palette: .void, yaw: 0), v.position)
    }

    private func runToEnd(_ g: Rig, _ plan: BattlePlan, carnage: Int, quick: Bool = false) async -> (done: Int, secs: Double) {
        let (a, v, p) = fighters(g, plan)
        var prefs = AnimationPrefs(); prefs.speed = 3; prefs.carnage = carnage; prefs.cinematicCamera = false
        var done = 0
        if quick { g.stage.quickStrike(plan, attacker: a, victim: v, victimAt: p, fate: .destroyed, prefs: prefs) { done += 1 } }
        else { g.stage.run(plan, attacker: a, victim: v, victimAt: p, prefs: prefs) { done += 1 } }
        let start = CACurrentMediaTime()
        _ = await waitUntil(20) {
            g.r.render(atTime: CACurrentMediaTime() - start + 0.001)
            return done > 0
        }
        // Gore marks land on a short delay after completion; let them.
        let t = CACurrentMediaTime()
        _ = await waitUntil(1.2) { g.r.render(atTime: CACurrentMediaTime() - start); return CACurrentMediaTime() - t > 1 }
        return (done, CACurrentMediaTime() - start)
    }

    func testEveryGoreVariantCompletesOnceAndScarsTheBoard() async throws {
        XCTAssertGreaterThanOrEqual(GoreStyle.allCases.count, 6)
        for (i, gore) in GoreStyle.allCases.enumerated() {
            let g = try rig()
            var plan = BattlePlan.make(attacker: PieceKind.allCases[i % 6], victim: PieceKind.allCases[(i + 2) % 6])
            plan.gore = gore
            let r = await runToEnd(g, plan, carnage: 2)
            XCTAssertEqual(r.done, 1, "\(gore) completes exactly once")
            XCTAssertGreaterThan(g.scars.childNodes.count, 0, "\(gore) leaves scorch/oil/hydraulic marks")
            XCTAssertFalse(g.stage.isActive)
        }
    }

    func testTameCarnageIsClean() async throws {
        for gore in GoreStyle.allCases {
            let g = try rig()
            var plan = BattlePlan.make(attacker: .queen, victim: .knight)
            plan.gore = gore
            let r = await runToEnd(g, plan, carnage: 0)
            XCTAssertEqual(r.done, 1)
            XCTAssertEqual(g.scars.childNodes.count, 0, "carnage 0 leaves no marks (\(gore))")
        }
    }

    func testQuickStrikeIsQuick() async throws {
        let g = try rig()
        let plan = BattlePlan.arcade(.checkers, attackerRank: 0, victimRank: 0, salt: 3)
        let r = await runToEnd(g, plan, carnage: 0, quick: true)
        XCTAssertEqual(r.done, 1)
        XCTAssertLessThan(r.secs, 3.5, "quick strikes keep multi-captures short")
    }

    func testSkipCompletesExactlyOnce() throws {
        let g = try rig()
        let plan = BattlePlan.arcade(.conquest, attackerRank: 3, victimRank: 1, salt: 1)
        let (a, v, p) = fighters(g, plan)
        var done = 0
        var activity: [Bool] = []
        g.stage.onActivity = { activity.append($0) }
        g.stage.run(plan, attacker: a, victim: v, victimAt: p, prefs: AnimationPrefs()) { done += 1 }
        XCTAssertTrue(g.stage.isActive)
        g.stage.skip(); g.stage.skip()
        XCTAssertEqual(done, 1)
        XCTAssertEqual(activity, [true, false], "renders continuously only while the battle runs")
        XCTAssertNil(v.node.parent, "the destroyed victim is gone")
    }

    func testArcadeBattlePlansForEveryGame() {
        for kind in BoardGameKind.allCases {
            let pool = Set(BattlePlan.arcadeAttacks(kind))
            XCTAssertFalse(pool.isEmpty, "\(kind)")
            var seen = Set<AttackStyle>()
            for salt in 0..<40 {
                let p = BattlePlan.arcade(kind, attackerRank: salt % 6, victimRank: (salt / 6) % 6, salt: salt)
                XCTAssertEqual(p, BattlePlan.arcade(kind, attackerRank: salt % 6, victimRank: (salt / 6) % 6, salt: salt), "deterministic")
                XCTAssertTrue(pool.contains(p.attack) || p.attack == AttackStyle.of(PieceKind.allCases[salt % 6]), "\(kind) \(p.attack)")
                XCTAssertGreaterThan(p.total, 1)
                seen.insert(p.attack)
            }
            XCTAssertGreaterThan(seen.count, 1, "\(kind) varies its attacks")
        }
        let new: Set<AttackStyle> = [.sawCharge, .missileSwarm, .railgun, .flamethrower, .harpoonYank, .droneSwarm]
        XCTAssertEqual(new.subtracting(BoardGameKind.allCases.flatMap { BattlePlan.arcadeAttacks($0) }), [], "every new attack is used")
    }

    func testChessPlansUnchangedAndGoreVaries() {
        var sigs = Set<String>(), gores = Set<GoreStyle>()
        for a in PieceKind.allCases { for v in PieceKind.allCases {
            let p = BattlePlan.make(attacker: a, victim: v)
            sigs.insert(p.signature); gores.insert(p.gore)
        } }
        XCTAssertEqual(sigs.count, 36)
        XCTAssertEqual(gores.count, GoreStyle.allCases.count, "every gore variant appears in chess")
    }

    /// Offscreen frame time of the chess board at the current quality (the window's own numbers come from the Metal HUD).
    func testFrameTimeBudget() throws {
        guard let dev = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal device") }
        let s = BoardScene()
        s.playSound = { _ in }
        s.sync(Position.start)
        let r = SCNRenderer(device: dev, options: nil)
        r.scene = s.scene; r.pointOfView = s.cameraNode
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1280, height: 800, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]; desc.storageMode = .private
        guard let tex = dev.makeTexture(descriptor: desc), let q = dev.makeCommandQueue() else { throw XCTSkip("no texture") }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = tex; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        func frame(_ t: Double) {
            let cb = q.makeCommandBuffer()!
            r.render(atTime: t, viewport: CGRect(x: 0, y: 0, width: 1280, height: 800), commandBuffer: cb, passDescriptor: pass)
            cb.commit(); cb.waitUntilCompleted()
        }
        for i in 0..<10 { frame(Double(i) / 60) }   // warm up (shader compiles)
        let n = 60, start = CACurrentMediaTime()
        for i in 0..<n { frame(Double(i + 10) / 60) }
        let ms = (CACurrentMediaTime() - start) * 1000 / Double(n)
        XCTContext.runActivity(named: "chess idle frame \(String(format: "%.2f", ms)) ms (1280×800, \(RenderQuality.live.title))") { _ in }
        XCTAssertLessThan(ms, 1000.0 / 30, "comfortably real-time")
    }
}
