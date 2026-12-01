//
//  WOPRTerminalTests.swift
//  GTNW Games
//
//  The launch terminal: the catalogue follows the film's list, typed commands resolve, COMING SOON never launches,
//  GLOBAL THERMONUCLEAR WAR asks once, and zero-player tic-tac-toe reaches the film's conclusion.
//

import XCTest
@testable import GTNWChess

@MainActor
final class WOPRTerminalTests: XCTestCase {
    private func terminal() -> (WOPRTerminal, () -> [WOPRTerminal.Launch]) {
        let t = WOPRTerminal(playIntro: false, charDelay: 0.0005)
        var launched: [WOPRTerminal.Launch] = []
        t.launch = { launched.append($0) }
        return (t, { launched })
    }

    func testCatalogueFollowsTheFilm() {
        XCTAssertEqual(WOPRCatalog.classic.count, 15)
        XCTAssertEqual(WOPRCatalog.classic.first?.title, "FALKEN'S MAZE")
        XCTAssertEqual(WOPRCatalog.classic.last?.title, "GLOBAL THERMONUCLEAR WAR")
        // Every playable entry resolves to a real game; the unknown ones stay COMING SOON.
        let soon = WOPRCatalog.all.filter { $0.action == .comingSoon }.map(\.title)
        XCTAssertEqual(soon.count, 7)
        for g in WOPRCatalog.all where g.action != .comingSoon {
            if case .board(let raw) = g.action { XCTAssertNotNil(BoardGameKind(rawValue: raw), "\(g.title) has no engine") }
        }
        // Every board game is somewhere in the list.
        let listed = Set(WOPRCatalog.all.compactMap(\.kind))
        XCTAssertEqual(listed, Set(BoardGameKind.allCases))
    }

    func testTypedNamesResolve() {
        XCTAssertEqual(WOPRCatalog.find("chess")?.action, .chess)
        XCTAssertEqual(WOPRCatalog.find("Blackjack")?.title, "BLACK JACK")
        XCTAssertEqual(WOPRCatalog.find("tic-tac-toe")?.title, "TIC-TAC-TOE")
        XCTAssertEqual(WOPRCatalog.find("falken's maze")?.action, .comingSoon)
        XCTAssertNil(WOPRCatalog.find("theaterwide"), "ambiguous: two THEATERWIDE entries")
        XCTAssertNil(WOPRCatalog.find("zork"))
    }

    func testLaunchesAndComingSoon() {
        let (t, launched) = terminal()
        t.run("play chess")
        t.run("checkers")
        t.run("falken's maze")
        XCTAssertEqual(launched(), [.chess, .board(.checkers)])
    }

    func testGlobalThermonuclearWarAsksOnce() {
        let (t, launched) = terminal()
        t.run("global thermonuclear war")
        XCTAssertEqual(launched(), [], "first ask: wouldn't you prefer chess?")
        t.run("global thermonuclear war")
        XCTAssertEqual(launched(), [.gtnw])
    }

    func testArrowsAndReturnLaunchTheHighlightedGame() {
        let (t, launched) = terminal()
        XCTAssertEqual(WOPRCatalog.all[t.selection].title, "CHESS", "the film offers chess")
        t.move(-1)   // CHECKERS
        t.submit()
        XCTAssertEqual(launched(), [.board(.checkers)])
        t.selection = 0; t.move(-1)
        XCTAssertEqual(t.selection, WOPRCatalog.all.count - 1, "wraps")
    }

    func testZeroPlayerTicTacToeEndsTheFilmsWay() {
        let (t, _) = terminal()
        t.run("tic-tac-toe 0 players")
        t.flush()
        XCTAssertTrue(t.lines.contains("THE ONLY WINNING MOVE IS NOT TO PLAY."))
        XCTAssertEqual(t.lines.filter { $0.hasSuffix("WINNER: NONE") }.count, 9, "perfect play draws from every opening")
        XCTAssertTrue(TicTacToe.allDraws())
    }

    func testTeletypePrintsEverythingQueued() {
        let (t, _) = terminal()
        t.run("help games")
        let done = expectation(description: "typed out")
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { timer in
            MainActor.assumeIsolated { if !t.typing { timer.invalidate(); done.fulfill() } }
        }
        wait(for: [done], timeout: 10)
        XCTAssertTrue(t.lines.contains { $0.hasPrefix("GAMES: MODELS AND SIMULATIONS") })
    }
}
