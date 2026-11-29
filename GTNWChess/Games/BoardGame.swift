//
//  BoardGame.swift
//  GTNW Chess — game-agnostic core for the multi-game expansion (checkers, Reversi, Connect Four, Chinese checkers).
//
//  Chess keeps its own specialised engine (Position/Game). NEW games implement BoardGame so they share one
//  renderer, AI harness, LAN layer, recorder and Nova commentary without the 8x8/two-side chess model.
//

import Foundation

/// 0-based player. Two-player games use 0 (Solar) and 1 (Void), matching chess's white/black faction skin.
public typealias PlayerIndex = Int

/// A board cell. Grid games use (col,row); irregular boards (Chinese checkers) still map to a (col,row) index.
public struct Cell: Hashable, Codable, Sendable {
    public var col: Int
    public var row: Int
    public init(_ col: Int, _ row: Int) { self.col = col; self.row = row }
}

/// Geometry a generic renderer can draw: logical size plus the concrete set of playable cells.
public struct BoardLayout: Sendable {
    public var cols: Int
    public var rows: Int
    public var cells: [Cell]
    public init(cols: Int, rows: Int, cells: [Cell]? = nil) {
        self.cols = cols
        self.rows = rows
        self.cells = cells ?? (0..<rows).flatMap { r in (0..<cols).map { Cell($0, r) } }
    }
}

/// A playable board game: enough for a generic UI to render it and drive turns, and for the AI to search it.
public protocol BoardGame: Sendable {
    associatedtype Move: Hashable & Sendable
    var playerCount: Int { get }
    var current: PlayerIndex { get }
    var isOver: Bool { get }
    /// Valid only when isOver; nil together with isOver means a draw.
    var winner: PlayerIndex? { get }
    var layout: BoardLayout { get }
    /// Occupant of a cell, or nil if empty.
    func occupant(_ cell: Cell) -> PlayerIndex?
    func legalMoves() -> [Move]
    /// Precondition: move is legal. Advances the game (and `current`) and may set isOver/winner.
    mutating func apply(_ move: Move)
}

/// A two-player zero-sum game that can be driven by the built-in alpha-beta AI.
public protocol HeuristicGame: BoardGame {
    /// Static evaluation from `player`'s perspective; larger is better for `player`. Need not handle terminals.
    func evaluate(for player: PlayerIndex) -> Double
}

/// Depth-limited negamax with alpha-beta pruning over any value-type HeuristicGame (two players).
public struct AlphaBetaAI<G: HeuristicGame> {
    public var maxDepth: Int
    public init(maxDepth: Int) { self.maxDepth = max(1, maxDepth) }

    private let win = 1_000_000.0

    /// Best move for the player to move, or nil if there are none.
    public func bestMove(_ game: G) -> G.Move? {
        var best: G.Move?
        var alpha = -Double.infinity
        let beta = Double.infinity
        var bestScore = -Double.infinity
        for m in game.legalMoves() {
            var child = game
            child.apply(m)
            let score = -negamax(child, depth: maxDepth - 1, alpha: -beta, beta: -alpha)
            if score > bestScore { bestScore = score; best = m }
            alpha = Swift.max(alpha, score)
        }
        return best
    }

    private func negamax(_ g: G, depth: Int, alpha: Double, beta: Double) -> Double {
        if g.isOver {
            if let w = g.winner {
                // Perspective is the player to move at this (terminal) node. +depth prefers quicker wins.
                return w == g.current ? win + Double(depth) : -(win + Double(depth))
            }
            return 0   // draw
        }
        if depth <= 0 { return g.evaluate(for: g.current) }
        var a = alpha
        var value = -Double.infinity
        for m in g.legalMoves() {
            var child = g
            child.apply(m)
            value = Swift.max(value, -negamax(child, depth: depth - 1, alpha: -beta, beta: -a))
            a = Swift.max(a, value)
            if a >= beta { break }
        }
        return value
    }
}
