# Changelog

## 2.0.1 (2026-12-01)

- **Fix:** a SceneKit particle crash in the board and card games (seen in Hearts). Removing a piece or card that still had live effects raced the renderer; removals now stop the effects and detach under the render lock.

## 2.0.0 (2026-11-30) — GTNW Games

- **Renamed to GTNW Games.** The app opens on a WOPR terminal instead of chess: an original homage intro video (logon, greetings, the game list), then typed commands (`LIST GAMES`, `PLAY <game>`, `HELP GAMES`, `JOSHUA`), arrow-key selection and teletype sound. The film's unknown games are listed as COMING SOON. `TIC TAC TOE 0` plays the zero-player ending. GLOBAL THERMONUCLEAR WAR opens GTNW.
- **Six more games (19 in all):** Tic-Tac-Toe, Black Jack, Poker (Texas Hold'em, 2–6), Hearts, Gin Rummy, Bridge. All are playable headless with `--wopr`, so Nova plays them over Slack and Signal too.
- **Robots and battles for every board game:** one battle stage shared with chess. Robots by rank, slides, hops, drops and beam-ins, Reversi flips, Mancala sowing, Battleship shells and burning hulls, 3D cards dealt from a deck.
- **More gore:** seven new kill styles (torn apart, head roll, oil geyser, burning wreck, meltdown, shrapnel storm, short circuit) and six new attacks (saw charge, missile swarm, railgun, flamethrower, harpoon yank, drone swarm) for chess and board games. Carnage 0 stays clean.
- **Metal:** generated HDR environment lighting, shader-modifier effects (glowing dissolve, energy pulse, hologram highlights, flame wobble, scanlines), a full-screen Metal pass (shockwave, heat shimmer), shared materials, shaders compiled up front, on-demand redraw at the screen's maximum frame rate, and a Quality setting.
- **Fixes:** launching with a flag value (`--board-game checkers`) no longer leaves the app with no window; card faces stay readable under bloom.
- Tests: 224 XCTests; the engine harness runs 79,413 checks.

## 1.4.0 (2026-11-30) — Nine more games, WOPR over Slack, ratings, the GTNW link

- **Nine more board games** in the Board Games window (13 in all):
  - **Gomoku** (15×15, five or more in a row)
  - **Hex** (11×11, coloured goal edges)
  - **Dots & Boxes** (5×5; Nova double-deals and plays long-chain parity)
  - **Nine Men's Morris** (mills, removal turns, flying)
  - **Mancala** (Kalah)
  - **Backgammon** (dice, bar, bearing off, must-use rules; no cube)
  - **Go 9×9** (area scoring, 7.5 komi, ko; Monte Carlo tree search AI)
  - **Battleship** (hidden fleets, a hunt/target and probability AI that never peeks)
  - **Global Conquest**, an original 2–4 player GTNW-flavoured territory wargame (20 sectors, 5 theatres, dice battles, theatre bonuses)
- Every game has AI at Easy / Medium / Hard / Nova. Dice, shot and deal randomness comes from a recorded seed, so undo, LAN and replay reproduce every roll.
- **Core:**
  - games describe their own board (tiles, holes, points and lines, hexes, edges and boxes, pits, points of a backgammon board, map nodes)
  - pieces can be stacked
  - captions, scores and status notes ("ROLL 6·3", "REMOVE AN ENEMY MAN")
  - hidden information per viewer
  - non-board actions (PASS, END ATTACKS) show as buttons
- **AI fix (all games):** on Hard and Nova, a root move the alpha-beta window had cut short could tie with the real best move and win the random tie-break. Only exactly-scored moves can tie now.
- **AI timing:** Reversi depths are now 1/3/4/5. Depth 6 had a 5–10 s tail in busy midgames.
- **`--wopr`:** one headless turn (JSON in/out, plus an optional 2D PNG of the board, chess included). Nova's gateway uses it so you can play Nova over Slack or Signal: `wopr play checkers hard`, `wopr c3-d4`, `wopr #3`.
- Play history keeps each game's seed, move history and scores, and Nova's game reviews describe board games as board games, not chess.
- Tests: 198 XCTests. The standalone harness (`swiftc -O GTNWChess/Games/*.swift tools/games-harness/*.swift`) runs 49,635 checks.

## 1.3.0 (2026-11-29) — Board Games (WOPR)

- **Games ▸ Board Games… (⇧⌘B)** opens a second window with **Checkers** (American, mandatory capture, multi-jumps,
  crowning), **Reversi**, **Connect Four** and **Chinese Checkers** (121-hole star, 2/3/4/6 players, chained hops,
  anti-spoiling win rule). Chess is unchanged.
- One game core (`Games/BoardGame.swift`): every game describes its moves as `MoveShape`s and is driven by move
  *index*, so the window, the AI, LAN play and replay share one path. `ParanoidAI` (alpha-beta, any player count)
  plays every seat at Easy / Medium / Hard / Nova; depths are sized so the slowest answer is about half a second.
- Each seat is Human or AI; undo goes back to your last turn; the move list is the keyboard and VoiceOver way to play.
- **Nova commentates** in GTNW's voice (one dry sentence, grounded in move/capture facts) and on request (Ask Nova).
- **Play history:** sessions go to the same outbox and `play.sessions` table as chess; events are `bg_*` with the
  variant in each event and in the summary.
- **LAN:** two-player games over the existing TLS-PSK link with a pairing code (`bgHello` / `bgWelcome` / `bgMove`).
  A chess host answers a board-game peer with a clear reject instead of hanging.
- **GTNW theme** (`Arcade/ArcadeTheme.swift`, values from the GTNW game): WOPR terminal greens and ambers, neon-cyan
  vector grid, BLUE FORCE vs RED FORCE (plus AMBER/GREEN/VIOLET/PINK), a live DEFCON chip, scanlines, monospaced
  uppercase, "A STRANGE GAME. THE ONLY WINNING MOVE IS NOT TO PLAY." on a draw.
- Tests: `BoardGamesTests.swift` (15 XCTest cases) plus the standalone engine harness
  (`swiftc -O GTNWChess/Games/*.swift tools/games-harness/main.swift`, 538 checks incl. AI timing).

## 1.2.0 (2026-11-19)

- **CI:** GitHub Actions builds and tests on `macos-15` for every push and pull request to `main`, with Stockfish
  from Homebrew so the engine integration tests run.
- **Saves are migrated, never thrown away.** The save format is now 2 (adds `writtenBy`, the app version that wrote
  it). Format 1 saves from 1.0 and 1.1 are migrated forward. A save from a newer build is refused, and a damaged save
  is rejected; either way the file is moved aside to `current-game.unreadable-<date>.json` and an alert says where.
  Before, any version mismatch was silently ignored and then overwritten by the next autosave. Note: 1.1.0 and
  earlier cannot read format 2 and will still overwrite it.
- **Hardened runtime on**, with no entitlements. Stockfish still runs as a subprocess. `--selftest` now also gets a
  legal move from the bundled Stockfish.
- **`tools/release.sh`:** archive, export and bundle checks (Stockfish SHA-256 against `scripts/stockfish.sha256`,
  licence files, no certificates, keys or credentials), ad hoc or `--notarize` (Developer ID + notarization, off by
  default), and a DMG copied to both binaries folders. `--dry-run` does all of it in a temp folder and copies
  nothing. Releases leave out the Nova Games CA certificates, and a build without them no longer offers the Nova Games
  sign-in.
- **Remappable keys (Settings › Keys)** for Hint, Undo Move, Flip Board, Toggle 2D / 3D, Reset Camera and Skip
  Battle. They are stored in UserDefaults through the existing preference registration, and the defaults are the
  1.1 keys. Duplicates and fixed menu shortcuts are refused, and Reset to Defaults restores the 1.1 keys.
- **Accessibility:** VoiceOver labels, values and hints for the 2D squares (selected, legal move, in check), player
  rows, the move list, the battle banner, promotion and the side-panel buttons. **Reduce motion** skips capture
  battles and the cinematic camera, and stops the board flip and banner slide from animating.
- **Logging:** one `os.Logger` per area (`Log.app/engine/store/lan/play/ai/audio`) for Stockfish retries and
  fallback, saves set aside, autosave and audio failures, and rejected model moves. `print` is kept only for the
  CLI's own output, and `--setup-credentials` errors now go to stderr.

## 1.1.0 (2026-11-12)

- **Watch: AI vs AI.** Each side is Nova's engine (8 levels) or a language model (backend + model from NovaAIKit's
  picker), so you can watch model vs model or engine vs model. Every side defaults to the engine. The spectator bar
  shows the matchup and has pause, pace and take over. Take over hands you the side to move, and the other side keeps
  its engine or model.
- **Model moves:** the model gets the FEN, the legal moves (SAN) and the recent moves. Its reply is checked by one
  validator. An invalid reply is re-asked up to 2 times with the error, and after that Nova's engine plays the move.
- **Recording:** watch games are recorded as `AI vs AI` with `spectator`, `matchup` (kind `model` with backend, model
  and label) and `fallbacks`. Each model answer is a `model_reply` event (side, backend, model, excerpt, latency,
  valid, fallback).
- **NovaAIKit 1.1.0:** adds the Anthropic, Gemini, xAI, Mistral, DeepSeek and Meta Llama API backends,
  per-request overrides, and the **Allow Nova** switch in Settings › AI so the app can run with no Nova dependency.
- **Ideas adopted from id Software's released source (no code copied):**
  - A seeded gameplay RNG (SplitMix64) kept apart from the cosmetic RNG, with the seed recorded per game.
  - The record as the source of truth for model replies.
  - One validator for every move driver.
  - A per-level personality table as bundled JSON, feeding the built-in engine and the prompts.
  - A chat gate (event + probability + cooldown + situation) for banter and the auto coach.
- **Tests:** new unit, security, performance, retry, integration, functional and UI-state tests for all of the above.

## 1.0.1

- Carnage dial for capture battles.

## 1.0.0

- First release: animated-battle chess for macOS.
