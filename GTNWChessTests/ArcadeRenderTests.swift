//
//  ArcadeRenderTests.swift
//  GTNW Chess — the 3D board-game table: move diffs → animation plans for every game (slides, hops, drops, sowing,
//  shells, conversions, condensed multi-captures), card plans, and the controller's input lock while a move animates.
//

import XCTest
@testable import GTNWChess

@MainActor
final class ArcadeRenderTests: XCTestCase {
    private func dist(_ g: AnyBoardGame) -> (Cell, Cell) -> Double {
        { a, b in let p = g.point(a), q = g.point(b); return hypot(p.x - q.x, p.y - q.y) }
    }

    /// Plays `moves` moves (captures first, otherwise a fixed spread of indices) and returns every move's plan.
    private func playout(_ kind: BoardGameKind, players: Int = 2, moves: Int = 80, capturesFirst: Bool = true)
        -> [(shape: MoveShape, before: ArcadeSnapshot, after: ArcadeSnapshot, plan: ArcadeAnimPlan)] {
        guard var g = AnyBoardGame.replay(kind, players: players, seed: 7, []) else { XCTFail("\(kind)"); return [] }
        var out: [(MoveShape, ArcadeSnapshot, ArcadeSnapshot, ArcadeAnimPlan)] = []
        for i in 0..<moves where !g.isOver {
            let shapes = g.shapes()
            guard !shapes.isEmpty else { break }
            let idx = (capturesFirst ? shapes.firstIndex { $0.isCapture } : nil) ?? (i * 7 + 3) % shapes.count
            let before = ArcadeSnapshot.of(g, viewer: nil), seat = g.current
            guard g.play(index: idx) else { break }
            let after = ArcadeSnapshot.of(g, viewer: nil)
            out.append((shapes[idx], before, after,
                        ArcadeAnimPlan.make(kind: kind, before: before, after: after, shape: shapes[idx], seat: seat, distance: dist(g))))
        }
        return out
    }

    func testEveryGameProducesSanePlans() {
        for kind in BoardGameKind.allCases {
            let players = kind == .chineseCheckers ? 6 : 2
            let run = playout(kind, players: players)
            XCTAssertFalse(run.isEmpty, "\(kind) plays")
            for (shape, before, after, plan) in run {
                XCTAssertLessThanOrEqual(plan.fullFightCount, 1, "\(kind): one full battle per move at most")
                if plan.fights.count > 1 { XCTAssertNotEqual(plan.battle, .full, "\(kind): multi-captures are condensed") }
                for f in plan.fights {
                    XCTAssertNotEqual(f.attackerOwner, f.victimOwner, "\(kind) \(shape.text): no friendly fire")
                    XCTAssertNotNil(before.pieces[f.victim], "\(kind): the victim existed")
                    XCTAssertTrue(f.kills || f.converts || kind == .conquest, "\(kind)")
                }
                _ = ArcadeCardPlan.make(before: before, after: after, mover: before.current)
                XCTAssertLessThan(plan.travelTime, 6, "\(kind): moves stay short")
            }
        }
    }

    func testCheckersCaptureHopsOverItsVictim() throws {
        let run = playout(.checkers)
        let cap = try XCTUnwrap(run.first { $0.shape.isCapture }, "a capture happens")
        guard case .hops(let path) = cap.plan.motion else { return XCTFail("\(cap.plan.motion)") }
        XCTAssertEqual(path, cap.shape.path)
        XCTAssertEqual(cap.plan.fights.count, path.count - 1, "one fight per hop of a multi-jump")
        for f in cap.plan.fights {
            XCTAssertTrue(f.kills)
            XCTAssertNil(cap.after.pieces[f.victim], "the jumped robot is gone")
            XCTAssertNotNil(f.beforeHop)
        }
        XCTAssertNotEqual(cap.plan.battle, .none)
        // A plain step slides.
        let step = try XCTUnwrap(run.first { !$0.shape.isCapture })
        XCTAssertEqual(step.plan.motion, .slide(step.shape.path))
        XCTAssertTrue(step.plan.fights.isEmpty)
    }

    func testConnectFourDropsToTheBottom() throws {
        let first = try XCTUnwrap(playout(.connectFour, moves: 1).first)
        guard case .drop(let col, let to) = first.plan.motion else { return XCTFail("\(first.plan.motion)") }
        XCTAssertEqual(col, to.col)
        XCTAssertEqual(to.row, 5, "the robot falls to the bottom row")
    }

    func testReversiFlipsAreConversionBattles() throws {
        let first = try XCTUnwrap(playout(.reversi, moves: 1).first)
        guard case .place = first.plan.motion else { return XCTFail("\(first.plan.motion)") }
        XCTAssertFalse(first.plan.fights.isEmpty)
        XCTAssertTrue(first.plan.fights.allSatisfy(\.converts), "flipped robots switch sides (the full battle's victim is rebuilt in the new colours)")
        XCTAssertEqual(first.plan.fullFightCount, 1)
    }

    func testMancalaSowsOneSeedPerPit() throws {
        let first = try XCTUnwrap(playout(.mancala, moves: 1).first)
        guard case .sow(let from, let slots, _) = first.plan.motion else { return XCTFail("\(first.plan.motion)") }
        XCTAssertEqual(from, first.shape.path[0])
        XCTAssertEqual(slots.count, Int(first.before.markers[from] ?? "") ?? -1)
    }

    func testBattleshipFiresShells() {
        let run = playout(.battleship, moves: 60, capturesFirst: false)
        var hits = 0, misses = 0
        for m in run {
            guard case .shell(_, let t, let hit) = m.plan.motion else { return XCTFail("\(m.plan.motion)") }
            XCTAssertEqual(t, m.shape.path[0])
            if hit { hits += 1 } else { misses += 1 }
        }
        XCTAssertGreaterThan(misses, 0, "splashes")
        XCTAssertGreaterThan(hits, 0, "explosions")
    }

    func testConquestBattlesAreCondensed() {
        let run = playout(.conquest, moves: 120)
        let fights = run.filter { !$0.plan.fights.isEmpty }
        XCTAssertFalse(fights.isEmpty, "armies clash")
        for m in fights { XCTAssertLessThanOrEqual(m.plan.fullFightCount, 1) }
    }

    func testCardGamesDealAndSweep() {
        for (kind, players) in [(BoardGameKind.blackjack, 2), (.poker, 4)] {
            guard var g = AnyBoardGame.replay(kind, players: players, seed: 3, []) else { return XCTFail("\(kind)") }
            var dealt = 0
            for i in 0..<30 where !g.isOver {
                let shapes = g.shapes(); guard !shapes.isEmpty else { break }
                let before = ArcadeSnapshot.of(g, viewer: nil)
                guard g.play(index: i % shapes.count) else { break }
                let p = ArcadeCardPlan.make(before: before, after: ArcadeSnapshot.of(g, viewer: nil), mover: before.current)
                dealt += p.dealt.count + p.moved.count + p.flipped.count
            }
            XCTAssertGreaterThan(dealt, 0, "\(kind): cards move on the table")
        }
    }

    func testCardPlanBustSlumpsAndExplodes() {
        var a = ArcadeSnapshot(); a.cards[Cell(0, 0)] = "10♠"; a.cards[Cell(1, 0)] = "9♥"; a.current = 0; a.scores = [0, 0]
        var b = a; b.cards[Cell(2, 0)] = "K♦"; b.status = "BUST — house wins"
        let p = ArcadeCardPlan.make(before: a, after: b, mover: 0)
        XCTAssertEqual(p.dealt, [Cell(2, 0)])
        XCTAssertEqual(p.slump, [0])
        XCTAssertFalse(p.explode.isEmpty)
    }

    // MARK: - Input lock

    private func controller() -> ArcadeController {
        let c = ArcadeController(outbox: nil, ai: AppAI.shared, playerName: "Tester")
        c.aiPacing = 0
        c.commentaryOn = false
        c.animatesMoves = true
        return c
    }

    private func spin(_ secs: Double, until: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(secs)
        while Date() < end && !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    func testInputLocksUntilTheAnimationFinishesAndAIWaits() {
        let c = controller()
        c.newGame(.checkers, players: 2, seats: [.human, .ai(level: 0)])
        let mv = c.shapes.first { $0.path.count == 2 }!
        c.click(mv.path[0]); c.click(mv.path[1])
        XCTAssertEqual(c.game.history.count, 1)
        XCTAssertTrue(c.animating)
        XCTAssertFalse(c.canHumanMove, "no input while the move animates")
        XCTAssertFalse(c.canUndo)
        spin(2) { !c.thinking }
        XCTAssertEqual(c.game.history.count, 1, "the AI's answer waits for the animation")
        c.animationFinished()
        XCTAssertEqual(c.game.history.count, 2, "then the queued AI move plays")
        XCTAssertTrue(c.animating, "and animates in turn")
        c.animationFinished()
        XCTAssertFalse(c.animating)
        XCTAssertTrue(c.canHumanMove)
    }

    func testSkipAndWatchdogUnlock() {
        let c = controller()
        var skipped = 0
        c.onSkipAnimation = { skipped += 1; c.animationFinished() }
        c.newGame(.connectFour, players: 2, seats: [.human, .human])
        c.click(Cell(3, 0))
        XCTAssertTrue(c.animating)
        c.skipAnimation()
        XCTAssertEqual(skipped, 1)
        XCTAssertFalse(c.animating)
        c.animationWatchdog = 0.2
        c.click(Cell(4, 0))
        XCTAssertTrue(c.animating)
        spin(2) { !c.animating }
        XCTAssertFalse(c.animating, "the watchdog unlocks a board that never reported back")
    }

    func testNewGameClearsTheLock() {
        let c = controller()
        c.newGame(.connectFour, players: 2, seats: [.human, .human])
        c.click(Cell(3, 0))
        XCTAssertTrue(c.animating)
        c.newGame(.connectFour, players: 2, seats: [.human, .human])
        XCTAssertFalse(c.animating)
        XCTAssertTrue(c.canHumanMove)
    }
}
