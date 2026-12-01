//
//  WOPRCLI.swift
//  GTNW Chess — `--wopr`: one headless turn for playing Nova over Slack / Signal (nova_wopr_games.py on the Studio).
//
//  stdin:  {"game":"checkers"|…|"chess", "players":2, "seed":"123", "history":[…], "level":0…3, "human":0,
//           "move":"text or #N or null", "render":"/path/board.png or null"}
//          history = move indices for board games, UCI strings for chess.
//  stdout: {"ok":true, "history":[…], "played":[{"seat":1,"text":"…"}], "over":false, "winner":null|seat,
//           "status":"…", "legal":["…"], "turn":seat, "scores":[…], "error":"…"}
//  The human's move (if any) is played first, then every AI seat moves until it's the human's turn or the game ends.
//  Stateless: the caller keeps history + seed (in PG) and sends them back each turn.
//

import AppKit
import Foundation

enum WOPRCLI {
    struct Request: Decodable {
        var game: String
        var players: Int?
        var seed: String?
        var history: [JSONValue]?
        var level: Int?
        var human: Int?
        var move: String?
        var render: String?
    }

    /// Ints (board games) or strings (chess UCI) in one history array.
    enum JSONValue: Decodable {
        case int(Int), string(String)
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let i = try? c.decode(Int.self) { self = .int(i) } else { self = .string(try c.decode(String.self)) }
        }
        var int: Int? { if case .int(let i) = self { return i }; return nil }
        var string: String? { if case .string(let s) = self { return s }; return nil }
    }

    static func run() -> Never {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        var out: [String: Any]
        do {
            let req = try JSONDecoder().decode(Request.self, from: input)
            out = req.game == "chess" ? try chessTurn(req) : try boardTurn(req)
            out["ok"] = true
        } catch {
            out = ["ok": false, "error": "\(error)"]
        }
        let data = (try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])) ?? Data("{\"ok\":false}".utf8)
        FileHandle.standardOutput.write(data + Data("\n".utf8))
        exit(0)
    }

    struct Failure: Error, CustomStringConvertible { var description: String }

    /// Lowercased, spaces/dashes/arrows/x normalised, so "C3 - D4", "c3-d4" and "c3d4" all match.
    static func norm(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Picks a legal move from free text: "#N" (1-based, as listed), exact text, or a unique match on the last word.
    static func resolve(_ raw: String, in texts: [String]) throws -> Int {
        let t = raw.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#"), let n = Int(t.dropFirst()), (1...texts.count).contains(n) { return n - 1 }
        let want = norm(t)
        guard !want.isEmpty else { throw Failure(description: "empty move") }
        let exact = texts.indices.filter { norm(texts[$0]) == want }
        if exact.count == 1 { return exact[0] }
        let tail = texts.indices.filter { norm(texts[$0].split(separator: " ").last.map(String.init) ?? "") == want }
        if tail.count == 1 { return tail[0] }
        let contains = texts.indices.filter { norm(texts[$0]).contains(want) }
        if contains.count == 1 { return contains[0] }
        throw Failure(description: contains.count > 1 ? "\"\(t)\" matches \(contains.count) moves — use #N from the list"
                                                       : "\"\(t)\" isn't a legal move")
    }

    // MARK: Board games

    static func boardTurn(_ r: Request) throws -> [String: Any] {
        guard let kind = BoardGameKind(rawValue: r.game) else { throw Failure(description: "unknown game \(r.game)") }
        let players = kind.playerOptions.contains(r.players ?? 2) ? (r.players ?? 2) : kind.playerOptions[0]
        let seed = UInt64(r.seed ?? "0") ?? 0
        let hist = (r.history ?? []).compactMap(\.int)
        guard var g = AnyBoardGame.replay(kind, players: players, seed: seed, hist) else { throw Failure(description: "history doesn't replay") }
        let human = min(max(0, r.human ?? 0), players - 1)
        let level = min(max(0, r.level ?? 1), 3)
        let names = ArcadeTheme.seatNames(players)
        var played: [[String: Any]] = []
        if let m = r.move, !m.isEmpty {
            guard !g.isOver else { throw Failure(description: "the game is over") }
            guard g.current == human else { throw Failure(description: "it isn't your turn") }
            let shapes = g.shapes()
            let i = try resolve(m, in: shapes.map(\.text))
            played.append(["seat": human, "name": names[human], "text": shapes[i].text, "capture": shapes[i].isCapture])
            g.play(index: i)
        }
        var guardN = 0
        while !g.isOver && g.current != human && guardN < 400, let i = g.aiIndex(level: level) {
            let s = g.shapes()[i]
            played.append(["seat": g.current, "name": names[g.current], "text": s.text, "capture": s.isCapture])
            g.play(index: i); guardN += 1
        }
        if let path = r.render { try render(g, viewer: human, names: names).write(to: URL(fileURLWithPath: path)) }
        let status: String = {
            if g.isOver { return g.winner.map { "\(names[$0]) WINS" } ?? ArcadeTheme.drawLine() }
            return "\(names[g.current]) TO MOVE" + (g.statusNote.map { " · \($0.uppercased())" } ?? "")
        }()
        return ["game": kind.rawValue, "title": kind.title, "history": g.history, "seed": String(seed), "played": played,
                "over": g.isOver, "winner": g.winner.map { $0 as Any } ?? NSNull(), "turn": g.current, "status": status,
                "legal": g.isOver ? [] : g.shapes().map(\.text), "scores": (0..<players).map { g.score(of: $0) },
                "scoreNoun": kind.scoreNoun, "names": names]
    }

    // MARK: Chess (Stockfish)

    static func chessTurn(_ r: Request) throws -> [String: Any] {
        var g = Game()
        for u in (r.history ?? []).compactMap(\.string) { _ = try g.play(uci: u) }
        let human: Side = (r.human ?? 0) == 0 ? .white : .black
        let level: EngineLevel = [.scout, .captain, .admiral, .nova][min(max(0, r.level ?? 1), 3)]
        let names = ["WHITE (BLUE FORCE)", "BLACK (RED FORCE)"]
        var played: [[String: Any]] = []
        if let m = r.move, !m.isEmpty {
            guard !g.isOver else { throw Failure(description: "the game is over") }
            guard g.position.sideToMove == human else { throw Failure(description: "it isn't your turn") }
            let legal = g.position.legalMoves()
            let sans = legal.map { g.position.san($0, legal: legal) }
            let pm: PlayedMove
            if let uci = try? g.play(uci: m.lowercased()) { pm = uci } else { pm = try g.play(legal[resolve(m, in: sans)]) }
            played.append(["seat": human.rawValue, "name": names[human.rawValue], "text": pm.san, "capture": pm.captured != nil])
        }
        if !g.isOver && g.position.sideToMove != human {
            guard let url = UCIEngine.locate() else { throw Failure(description: "Stockfish is missing") }
            let box = EngineBox(), done = DispatchSemaphore(value: 0)
            let fen = Position.startFEN, moves = g.uciMoves
            Task.detached {
                let e = UCIEngine(url: url, timeout: 20)
                box.move = try? await e.bestMove(fen: fen, moves: moves, level: level)
                await e.shutdown()
                done.signal()
            }
            guard done.wait(timeout: .now() + 30) == .success, let u = box.move else { throw Failure(description: "engine timed out") }
            let pm = try g.play(uci: u)
            played.append(["seat": pm.side.rawValue, "name": names[pm.side.rawValue], "text": pm.san, "capture": pm.captured != nil])
        }
        if let path = r.render { try renderChess(g.position, flipped: human == .black).write(to: URL(fileURLWithPath: path)) }
        let legal = g.isOver ? [] : { let l = g.position.legalMoves(); return l.map { g.position.san($0, legal: l) } }()
        let status: String = {
            guard let res = g.result else { return "\(names[g.position.sideToMove.rawValue]) TO MOVE" }
            return res.winner.map { "\(names[$0.rawValue]) WINS (\(res.termination))" } ?? "DRAW (\(res.termination))"
        }()
        return ["game": "chess", "title": "Chess", "history": g.uciMoves, "played": played, "over": g.isOver,
                "winner": g.result?.winner.map { $0.rawValue as Any } ?? NSNull(), "turn": g.position.sideToMove.rawValue,
                "status": status, "legal": legal, "names": names]
    }

    private final class EngineBox: @unchecked Sendable { var move: String? }

    // MARK: 2D renders (Slack images): the same GTNW look as the 3D board, top-down

    static let px: CGFloat = 1000

    private static func png(_ draw: (CGContext) -> Void) throws -> Data {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { throw Failure(description: "no bitmap") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let cg = ctx.cgContext
        cg.translateBy(x: 0, y: px); cg.scaleBy(x: 1, y: -1)   // y down, like the board's point() space
        cg.setFillColor(ArcadeTheme.table.cgColor); cg.fill(CGRect(x: 0, y: 0, width: px, height: px))
        draw(cg)
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { throw Failure(description: "png encode") }
        return data
    }

    private static func text(_ s: String, at p: CGPoint, size: CGFloat, color: NSColor, bold: Bool = true) {
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular),
                                                    .foregroundColor: color]
        let str = NSAttributedString(string: s, attributes: attrs)
        let sz = str.size()
        NSGraphicsContext.saveGraphicsState()
        let flip = NSAffineTransform(); flip.translateX(by: p.x, yBy: p.y); flip.scaleX(by: 1, yBy: -1); flip.concat()
        str.draw(at: CGPoint(x: -sz.width / 2, y: -sz.height / 2))
        NSGraphicsContext.restoreGraphicsState()
    }

    static func render(_ g: AnyBoardGame, viewer: Int?, names: [String]) throws -> Data {
        let pts = g.layout.cells.map { g.point($0) }
        let minX = pts.map(\.x).min()! - 0.9, maxX = pts.map(\.x).max()! + 0.9
        let minY = pts.map(\.y).min()! - 0.9, maxY = pts.map(\.y).max()! + 0.9
        let unit = (px - 60) / CGFloat(max(maxX - minX, maxY - minY))
        let ox = (px - CGFloat(maxX - minX) * unit) / 2, oy = (px - CGFloat(maxY - minY) * unit) / 2
        func at(_ c: Cell) -> CGPoint { let p = g.point(c); return CGPoint(x: ox + CGFloat(p.x - minX) * unit, y: oy + CGFloat(p.y - minY) * unit) }
        let cyan = ArcadeTheme.neonCyan
        return try png { cg in
            cg.setStrokeColor(cyan.withAlphaComponent(0.55).cgColor); cg.setLineWidth(max(2, unit * 0.05))
            for (a, b) in g.lines { cg.move(to: at(a)); cg.addLine(to: at(b)) }
            cg.strokePath()
            for c in g.layout.cells {
                let p = at(c), r = unit * 0.45
                switch g.cellStyle(c) {
                case .tile(let dark):
                    cg.setFillColor((dark ? ArcadeTheme.boardDark : ArcadeTheme.boardLight).cgColor)
                    cg.fill(CGRect(x: p.x - unit / 2 + 1, y: p.y - unit / 2 + 1, width: unit - 2, height: unit - 2))
                    cg.setStrokeColor(cyan.withAlphaComponent(0.5).cgColor); cg.setLineWidth(1)
                    cg.stroke(CGRect(x: p.x - unit / 2, y: p.y - unit / 2, width: unit, height: unit))
                case .hole, .pit, .node:
                    cg.setFillColor(ArcadeTheme.hole.cgColor); cg.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                    cg.setStrokeColor(cyan.withAlphaComponent(0.7).cgColor); cg.setLineWidth(2)
                    cg.strokeEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                case .point:
                    cg.setFillColor(cyan.cgColor); cg.fillEllipse(in: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
                case .hex:
                    let hr = unit * 0.577
                    cg.beginPath()
                    for k in 0..<6 {
                        let a = CGFloat.pi / 3 * CGFloat(k) + .pi / 6
                        let q = CGPoint(x: p.x + hr * cos(a), y: p.y + hr * sin(a))
                        if k == 0 { cg.move(to: q) } else { cg.addLine(to: q) }
                    }
                    cg.closePath()
                    cg.setFillColor(ArcadeTheme.boardLight.cgColor); cg.setStrokeColor(cyan.withAlphaComponent(0.6).cgColor); cg.setLineWidth(2)
                    cg.drawPath(using: .fillStroke)
                case .slot(let h):
                    cg.setFillColor(cyan.withAlphaComponent(0.15).cgColor)
                    cg.fill(h ? CGRect(x: p.x - unit * 0.75, y: p.y - 3, width: unit * 1.5, height: 6) : CGRect(x: p.x - 3, y: p.y - unit * 0.75, width: 6, height: unit * 1.5))
                case .box, .blank: break
                case .triangle(let up):
                    cg.beginPath()
                    cg.move(to: CGPoint(x: p.x - unit * 0.45, y: p.y + (up ? 1 : -1) * unit * 0.45))
                    cg.addLine(to: CGPoint(x: p.x + unit * 0.45, y: p.y + (up ? 1 : -1) * unit * 0.45))
                    cg.addLine(to: CGPoint(x: p.x, y: p.y - (up ? 1 : -1) * unit * 2.1))
                    cg.closePath()
                    cg.setFillColor(ArcadeTheme.boardLight.cgColor); cg.fillPath()
                }
                if let owner = g.occupant(c, viewer: viewer) {
                    let col = ArcadeTheme.seatColor(owner)
                    cg.setFillColor(col.cgColor)
                    switch g.cellStyle(c) {
                    case .slot(let h):
                        cg.fill(h ? CGRect(x: p.x - unit * 0.8, y: p.y - 5, width: unit * 1.6, height: 10) : CGRect(x: p.x - 5, y: p.y - unit * 0.8, width: 10, height: unit * 1.6))
                    case .box:
                        cg.setFillColor(col.withAlphaComponent(0.6).cgColor)
                        cg.fill(CGRect(x: p.x - unit * 0.7, y: p.y - unit * 0.7, width: unit * 1.4, height: unit * 1.4))
                    default:
                        let pr = unit * 0.38
                        if g.pieceStyle == .block { cg.fill(CGRect(x: p.x - pr, y: p.y - pr, width: 2 * pr, height: 2 * pr)) }
                        else { cg.fillEllipse(in: CGRect(x: p.x - pr, y: p.y - pr, width: 2 * pr, height: 2 * pr)) }
                        let n = g.stack(c)
                        if n > 1 && g.marker(c) == nil { text("\(n)", at: p, size: unit * 0.38, color: .black) }
                    }
                }
                // Chips nobody owns yet (the poker pot): a gold stack.
                if g.occupant(c, viewer: viewer) == nil, g.stack(c) > 0, g.card(c, viewer: viewer) == nil {
                    let pr = unit * 0.38
                    cg.setFillColor(ArcadeTheme.terminalAmber.cgColor)
                    cg.fillEllipse(in: CGRect(x: p.x - pr, y: p.y - pr, width: 2 * pr, height: 2 * pr))
                }
                // Playing cards: a face (rank + suit, red for ♥♦) or a GTNW-blue back for "??".
                if let card = g.card(c, viewer: viewer) {
                    let w = unit * 0.78, h = unit * 1.08
                    let r = CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h)
                    let path = CGPath(roundedRect: r, cornerWidth: unit * 0.08, cornerHeight: unit * 0.08, transform: nil)
                    cg.addPath(path)
                    if card == "??" {
                        cg.setFillColor(NSColor(red: 0.05, green: 0.16, blue: 0.38, alpha: 1).cgColor); cg.fillPath()
                        cg.addPath(path); cg.setStrokeColor(cyan.cgColor); cg.setLineWidth(2); cg.strokePath()
                        text("W", at: p, size: unit * 0.4, color: cyan)
                    } else {
                        cg.setFillColor(NSColor(white: 0.96, alpha: 1).cgColor); cg.fillPath()
                        let red = card.contains("♥") || card.contains("♦")
                        text(card, at: p, size: unit * (card.count > 2 ? 0.3 : 0.36),
                             color: red ? NSColor(red: 0.8, green: 0.05, blue: 0.1, alpha: 1) : .black)
                    }
                }
                if let m = g.marker(c) {
                    let hit = m == "X", onPiece = g.occupant(c, viewer: viewer) != nil
                    let onCard = g.card(c, viewer: viewer) != nil   // a count on a card pile goes under it
                    text(m == "K" ? "♛" : m, at: onCard ? CGPoint(x: p.x, y: p.y + unit * 0.72) : p, size: unit * (hit ? 0.6 : (onCard ? 0.28 : 0.4)),
                         color: hit ? ArcadeTheme.terminalRed : (onPiece ? .black : ArcadeTheme.terminalAmber))
                }
            }
            // Captions last, so the next row's tiles can't cover them.
            for c in g.layout.cells {
                if let l = g.label(c) { let p = at(c); text(l, at: CGPoint(x: p.x, y: p.y + unit * 0.62), size: max(10, unit * 0.2), color: cyan, bold: false) }
            }
            // 8x8 boards (checkers, Reversi): a-h / 8-1 like the move notation (row 0 = rank 8).
            if g.layout.cols == 8 && g.layout.rows == 8 {
                for i in 0..<8 {
                    let f = at(Cell(i, 7)), r = at(Cell(0, i))
                    text(String(UnicodeScalar(UInt8(97 + i))), at: CGPoint(x: f.x, y: f.y + unit * 0.68), size: unit * 0.22, color: cyan)
                    text("\(8 - i)", at: CGPoint(x: r.x - unit * 0.68, y: r.y), size: unit * 0.22, color: cyan)
                }
            }
            let header = "\(g.name.uppercased()) · " + (g.isOver ? (g.winner.map { "\(names[$0]) WINS" } ?? "DRAW") : "\(names[g.current]) TO MOVE")
            text(header, at: CGPoint(x: px / 2, y: 22), size: 24, color: ArcadeTheme.terminalAmber)
        }
    }

    static func renderChess(_ pos: Position, flipped: Bool) throws -> Data {
        let unit = (px - 80) / 8, o: CGFloat = 40
        let glyph: [PieceKind: String] = [.king: "♚", .queen: "♛", .rook: "♜", .bishop: "♝", .knight: "♞", .pawn: "♟"]
        return try png { cg in
            for r in 0..<8 { for f in 0..<8 {
                let s = Sq.make(f, r)
                let x = o + CGFloat(flipped ? 7 - f : f) * unit, y = o + CGFloat(flipped ? r : 7 - r) * unit
                cg.setFillColor((Sq.isDark(s) ? ArcadeTheme.boardDark : ArcadeTheme.boardLight).cgColor)
                cg.fill(CGRect(x: x, y: y, width: unit, height: unit))
                if let p = pos.piece(at: s) {
                    text(glyph[p.kind]!, at: CGPoint(x: x + unit / 2, y: y + unit / 2), size: unit * 0.78,
                         color: p.side == .white ? ArcadeTheme.neonCyan : ArcadeTheme.terminalRed)
                }
            }}
            for i in 0..<8 {
                let file = String(UnicodeScalar(UInt8(97 + (flipped ? 7 - i : i)))), rank = String(flipped ? i + 1 : 8 - i)
                text(file, at: CGPoint(x: o + (CGFloat(i) + 0.5) * unit, y: px - 20), size: 20, color: ArcadeTheme.neonCyan)
                text(rank, at: CGPoint(x: 20, y: o + (CGFloat(i) + 0.5) * unit), size: 20, color: ArcadeTheme.neonCyan)
            }
            cg.setStrokeColor(ArcadeTheme.neonCyan.cgColor); cg.setLineWidth(3); cg.stroke(CGRect(x: o, y: o, width: unit * 8, height: unit * 8))
        }
    }
}
