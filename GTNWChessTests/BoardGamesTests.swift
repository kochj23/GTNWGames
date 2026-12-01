//
//  BoardGamesTests.swift
//  GTNW Chess — the Board Games window: engines (via the app module), the controller (clicks, AI turns, undo,
//  LAN validation, recording, Nova validation) and the theme helpers. Hermetic: NovaAI refuses every request
//  under XCTest, so commentary falls back to the scripted lines.
//

import XCTest
@testable import GTNWChess

final class BoardGameEngineTests: XCTestCase {
    func testEveryKindStartsAndPlaysByIndex() {
        for kind in BoardGameKind.allCases {
            for n in kind.playerOptions {
                var g = kind.make(players: n)
                XCTAssertEqual(g.playerCount, n, kind.title)
                XCTAssertFalse(g.shapes().isEmpty, "\(kind.title) has opening moves")
                XCTAssertFalse(g.play(index: 99_999), "out-of-range index rejected")
                XCTAssertTrue(g.play(index: 0))
                XCTAssertEqual(g.history, [0])
            }
        }
    }

    func testReplayReproducesPosition() {
        var g = BoardGameKind.chineseCheckers.make(players: 3)
        for _ in 0..<30 { _ = g.play(index: Int.random(in: 0..<g.shapes().count)) }
        let r = AnyBoardGame.replay(.chineseCheckers, players: 3, g.history)!
        XCTAssertEqual(r.current, g.current)
        XCTAssertTrue(r.layout.cells.allSatisfy { r.occupant($0) == g.occupant($0) })
        XCTAssertNil(AnyBoardGame.replay(.checkers, players: 2, [0, 99_999]), "illegal index in a replay is refused")
    }

    func testChineseCheckersStarAndSeating() {
        let g = ChineseCheckers(players: 6)
        XCTAssertEqual(g.layout.cells.count, 121)
        XCTAssertEqual((0..<6).map { g.pieces(of: $0) }, Array(repeating: 10, count: 6))
        XCTAssertEqual(Set((0..<6).map { g.target(of: $0) }).count, 6)
    }

    func testSeededGamesReplayIdenticallyAndSeedsDiffer() {
        for kind in [BoardGameKind.backgammon, .battleship, .conquest] {
            var g = kind.make(players: 2, seed: 99)
            for _ in 0..<40 where !g.isOver { g.play(index: 0) }
            let r = AnyBoardGame.replay(kind, players: 2, seed: 99, g.history)!
            XCTAssertTrue(r.layout.cells.allSatisfy { r.occupant($0) == g.occupant($0) && r.stack($0) == g.stack($0) }, kind.title)
            XCTAssertEqual(r.statusNote, g.statusNote, kind.title)
        }
        let a = BoardGameKind.battleship.make(seed: 1), b = BoardGameKind.battleship.make(seed: 2)
        XCTAssertFalse(a.layout.cells.allSatisfy { a.occupant($0) == b.occupant($0) }, "different seeds, different fleets")
    }

    func testBattleshipHidesTheEnemyFleet() {
        let g = BoardGameKind.battleship.make(seed: 5)
        let all = g.layout.cells.filter { g.occupant($0) != nil }.count
        let mine = g.layout.cells.filter { g.occupant($0, viewer: 0) != nil }.count
        XCTAssertEqual(all, 34)
        XCTAssertEqual(mine, 17, "seat 0 sees only its own 17 ship squares")
    }

    func testWOPRResolvesFreeTextMoves() throws {
        let texts = ["c3-d4", "c3-b4", "column 4", "fire C7", "pass"]
        XCTAssertEqual(try WOPRCLI.resolve("C3 - D4", in: texts), 0)
        XCTAssertEqual(try WOPRCLI.resolve("#2", in: texts), 1)
        XCTAssertEqual(try WOPRCLI.resolve("4", in: texts), 2)
        XCTAssertEqual(try WOPRCLI.resolve("c7", in: texts), 3)
        XCTAssertThrowsError(try WOPRCLI.resolve("c3", in: texts), "ambiguous")
        XCTAssertThrowsError(try WOPRCLI.resolve("z9", in: texts))
    }

    func testEveryKindRendersA2DBoard() throws {
        for kind in BoardGameKind.allCases {
            let g = kind.make(players: kind.playerOptions[0], seed: 3)
            let png = try WOPRCLI.render(g, viewer: 0, names: ArcadeTheme.seatNames(g.playerCount))
            XCTAssertGreaterThan(png.count, 5_000, kind.title)
        }
    }

    func testParanoidAITakesAWinInConnectFour() {
        var g = ConnectFour()
        for c in [0, 6, 1, 6, 2, 6] { g.apply(c) }
        XCTAssertEqual(ParanoidAI<ConnectFour>(maxDepth: 4).bestMove(g), 3)
    }

    func testAIAnswersQuicklyAtNovaLevel() {
        for kind in BoardGameKind.allCases {
            var g = kind.make(players: 2)
            // Stop short of a finished game (Tic-Tac-Toe can end inside 8 moves).
            for _ in 0..<8 { var h = g; _ = h.play(index: 0); if h.isOver { break }; g = h }
            let t = Date()
            XCTAssertNotNil(g.aiIndex(level: 3), kind.title)
            XCTAssertLessThan(Date().timeIntervalSince(t), 8, "\(kind.title) Nova-level move time (debug build)")
        }
    }
}

@MainActor
final class ArcadeControllerTests: XCTestCase {
    private func make(_ outbox: PlayOutbox? = nil) -> ArcadeController {
        let c = ArcadeController(outbox: outbox, ai: AppAI.shared, playerName: "Tester")
        c.aiPacing = 0
        c.commentaryOn = false
        return c
    }

    private func waitForHumanTurn(_ c: ArcadeController, timeout: TimeInterval = 20) {
        let deadline = Date().addingTimeInterval(timeout)
        while (c.thinking || (!c.canHumanMove && !c.game.isOver)) && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    func testClickToSelectThenMoveAndAIReplies() {
        let c = make()
        c.newGame(.checkers, players: 2, seats: [.human, .ai(level: 0)])
        XCTAssertTrue(c.canHumanMove)
        let mv = c.shapes.first { $0.path.count == 2 }!
        c.click(mv.path[0])
        XCTAssertEqual(c.selected, mv.path[0])
        XCTAssertTrue(c.targetCells.contains(mv.path[1]))
        c.click(mv.path[1])
        XCTAssertEqual(c.game.history.count, 1)
        waitForHumanTurn(c)
        XCTAssertEqual(c.game.history.count, 2, "the AI answered")
        XCTAssertTrue(c.canHumanMove)
    }

    func testPlacementClickAnywhereInColumn() {
        let c = make()
        c.newGame(.connectFour, players: 2, seats: [.human, .human])
        c.click(Cell(3, 0))                     // top of column 3: the disc still drops to the bottom
        XCTAssertEqual(c.game.occupant(Cell(3, 5)), 0)
        XCTAssertEqual(c.lastMove?.text, "column 4")
    }

    func testUndoReturnsToTheHumansTurn() {
        let c = make()
        c.newGame(.reversi, players: 2, seats: [.human, .ai(level: 0)])
        c.playListed(0)
        waitForHumanTurn(c)
        XCTAssertEqual(c.game.history.count, 2)
        c.undo()
        XCTAssertEqual(c.game.history.count, 0)
        XCTAssertTrue(c.canHumanMove)
    }

    func testAllAITableRunsToTheEnd() {
        let c = make()
        c.newGame(.connectFour, players: 2, seats: [.ai(level: 1), .ai(level: 0)])
        let deadline = Date().addingTimeInterval(60)
        while !c.game.isOver && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertTrue(c.game.isOver)
        XCTAssertFalse(c.canUndo, "no human seat: nothing to take back to")
    }

    func testLANMoveValidation() {
        let c = make()
        c.newGame(.checkers, players: 2, seats: [.human, .remote])
        c.handleLAN(.bgMove(ply: 0, index: 0))
        XCTAssertEqual(c.game.history.count, 0, "a peer can't move on the local human's turn")
        c.playListed(0)
        c.handleLAN(.bgMove(ply: 5, index: 0))
        XCTAssertEqual(c.game.history.count, 1, "wrong ply refused")
        c.handleLAN(.bgMove(ply: 1, index: 9_999))
        XCTAssertEqual(c.game.history.count, 1, "out-of-range index refused")
        c.handleLAN(.bgMove(ply: 1, index: 0))
        XCTAssertEqual(c.game.history.count, 2, "a valid peer move plays")
        XCTAssertFalse(c.canUndo, "no takebacks in LAN games")
    }

    func testLANCodecRoundTripsBoardGameMessages() throws {
        for m: LANMessage in [.bgHello(proto: 1, name: "A", kind: "checkers"),
                              .bgWelcome(kind: "reversi", players: 2, hostSeat: 1, hostName: "H", moves: [3, 1, 4]),
                              .bgMove(ply: 7, index: 2)] {
            var buf = try LANCodec.encode(m)
            XCTAssertEqual(try LANCodec.decode(&buf), [m])
        }
    }

    func testRecordingWritesStartMovesAndEnd() {
        let box = PlayOutbox(fileURL: nil, sink: nil)
        let c = make(box)
        c.newGame(.connectFour, players: 2, seats: [.human, .human])
        for col in [0, 6, 1, 6, 2, 6, 3] { c.playListed(c.shapes.firstIndex { $0.text == "column \(col + 1)" }!) }
        XCTAssertTrue(c.game.isOver)
        XCTAssertEqual(c.game.winner, 0)
        guard case .start = box.pending.first, case .end(_, _, let end) = box.pending.last else { return XCTFail("start…end") }
        XCTAssertEqual(end.outcome, "win")
        XCTAssertEqual(end.actions, 7)
        let summary = try? JSONSerialization.jsonObject(with: end.summary) as? [String: Any]
        XCTAssertEqual(summary?["variant"] as? String, "connectFour")
        XCTAssertEqual(summary?["winner"] as? String, "BLUE FORCE")
    }

    func testNovaValidatorKeepsHerOnTopic() {
        let names = ArcadeTheme.seatNames(2)
        XCTAssertNoThrow(try ArcadeController.validate("RED FORCE just traded a king for a lecture.", names: names, game: "Checkers"))
        XCTAssertThrowsError(try ArcadeController.validate("Sorry, something went wrong, try again later.", names: names, game: "Checkers"))
        XCTAssertThrowsError(try ArcadeController.validate("The weather in Burbank is lovely.", names: names, game: "Checkers"))
    }

    func testFactsCarryCaptureCountsSoNovaCantInventThem() {
        let c = make()
        c.newGame(.checkers, players: 2, seats: [.human, .human])
        XCTAssertTrue(c.facts().contains("7 legal moves, 0 of them captures"))
    }

    func testNonBoardActionsBecomeButtons() {
        let c = make()
        c.newGame(.go, players: 2, seats: [.human, .human])
        XCTAssertEqual(c.actions.map(\.text), ["pass"])
        c.playListed(c.actions[0].index)
        XCTAssertEqual(c.game.history.count, 1)
        XCTAssertNil(c.selected)
    }

    func testOpeningDefconIsCalmForEveryGame() {
        let c = make()
        for kind in BoardGameKind.allCases {
            c.newGame(kind, players: 2, seats: [.human, .human])
            XCTAssertGreaterThanOrEqual(c.defcon, 2, "\(kind.title) shouldn't open at DEFCON 1")
        }
    }

    func testThemeNamesAndDefcon() {
        XCTAssertEqual(ArcadeTheme.seatNames(2), ["BLUE FORCE", "RED FORCE"])
        XCTAssertEqual(ArcadeTheme.seatNames(6).count, 6)
        XCTAssertEqual(ArcadeTheme.defcon(evaluation: 0, scale: 10, over: false, won: nil), 3)
        XCTAssertEqual(ArcadeTheme.defcon(evaluation: 9, scale: 10, over: false, won: nil), 5)
        XCTAssertEqual(ArcadeTheme.defcon(evaluation: -9, scale: 10, over: false, won: nil), 1)
        XCTAssertEqual(ArcadeTheme.defcon(evaluation: -9, scale: 10, over: true, won: true), 5)
        let c = make()
        c.newGame(.chineseCheckers, players: 4, seats: ArcadeController.defaultSeats(players: 4))
        XCTAssertTrue((1...5).contains(c.defcon))
    }
}
