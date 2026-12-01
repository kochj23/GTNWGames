# GTNW Games

*Formerly GTNW Chess.*

[![Build & Test](https://github.com/kochj23/GTNWGames/actions/workflows/build.yml/badge.svg)](https://github.com/kochj23/GTNWGames/actions/workflows/build.yml)
![Version](https://img.shields.io/badge/version-2.0.1-blue)
![Platform](https://img.shields.io/badge/macOS-14%2B-lightgrey)
![Arch](https://img.shields.io/badge/arch-arm64-lightgrey)
![Swift](https://img.shields.io/badge/Swift-5.9%20mode-orange)
![AI](https://img.shields.io/badge/AI-NovaAIKit%201.1-purple)
![Engine](https://img.shields.io/badge/engine-Stockfish%2019-green)

**SHALL WE PLAY A GAME?** GTNW Games opens on a green-screen WOPR terminal. You log on, type `LIST GAMES`, and pick
one of 19 playable games: chess, checkers, poker, black jack, bridge, hearts, Go, Global Conquest and more. Every game
is played by robot fleets on a 3D table, and every capture is a battle. The unknown games from the film's list stay
**COMING SOON**. See [The WOPR terminal](#the-wopr-terminal) and [Board and card games](#board-and-card-games).

The chess game at its heart has animated battles. Two robot fleets, the gold **Solar** fleet (white) and
the violet **Void** fleet (black), play on a 3D board. Every capture is a short battle with its own choreography for
that attacker and victim. Nova, the house AI, is your opponent, your coach and the commentator. Stockfish picks every
move she plays, and the language model only explains and narrates.

Inspired by the classic animated-chess games of the late '80s.

![The 3D board](docs/screenshots/board-3d.png)

| | |
|---|---|
| Version | **2.0.0** |
| Requires | macOS 14 or later, Apple silicon (arm64) |
| Built with | Swift (5.9 language mode), SwiftUI, AppKit, SceneKit, AVAudioEngine, Network.framework, CryptoKit, Security; one package: [NovaAIKit](https://github.com/kochj23/NovaAIKit) 1.1.0 |
| Engine | Stockfish 19 (GPLv3), bundled as a separate executable; see [Licences](#licences) |
| Author | Jordan Koch ([kochj23](https://github.com/kochj23)) |

<!-- watch-it-play:start -->
## Watch it play itself

AI versus AI, narrated by Nova (an AI voice). The chess pair below has two local language models playing each other; every board and card game highlight underneath is the game's own built-in WOPR engine (Medium) playing every seat, no language model. All narration is written from the game's own record of what happened.

**[GTNW Games — WOPR intro (4K)](https://www.youtube.com/watch?v=Ti-elkKGEqg)**

<a href="https://www.youtube.com/watch?v=Ti-elkKGEqg"><img src="https://img.youtube.com/vi/Ti-elkKGEqg/hqdefault.jpg" width="640" alt="GTNW Games — WOPR intro (4K)"></a>

| **Highlights:** [Two AIs played 58 moves. Nobody won.](https://www.youtube.com/watch?v=XUNhPHtedwU) | **Full game:** [Two AIs played chess for 58 moves. Nobody won.](https://www.youtube.com/watch?v=N3bsanvzhMQ) |
|---|---|
| <a href="https://www.youtube.com/watch?v=XUNhPHtedwU"><img src="https://img.youtube.com/vi/XUNhPHtedwU/hqdefault.jpg" width="360" alt="Two AIs played 58 moves. Nobody won."></a> | <a href="https://www.youtube.com/watch?v=N3bsanvzhMQ"><img src="https://img.youtube.com/vi/N3bsanvzhMQ/hqdefault.jpg" width="360" alt="Two AIs played chess for 58 moves. Nobody won."></a> |

### Board and card games (highlights)

Every seat is the game's own engine (the WOPR, Medium); Nova narrates what happened.

| **Blackjack:** [The house won 3 games of blackjack. Then this.](https://www.youtube.com/watch?v=nQjzUJLicZM) | **Poker:** [Four AIs sat down at a poker table. One left with 3,142.](https://www.youtube.com/watch?v=MfLWcmoomh4) | **Hearts:** [Four AIs played Hearts for 613 moves. No winner.](https://www.youtube.com/watch?v=qNrIjx2sDdY) |
|---|---|---|
| <a href="https://www.youtube.com/watch?v=nQjzUJLicZM"><img src="https://img.youtube.com/vi/nQjzUJLicZM/hqdefault.jpg" width="260" alt="The house won 3 games of blackjack. Then this."></a> | <a href="https://www.youtube.com/watch?v=MfLWcmoomh4"><img src="https://img.youtube.com/vi/MfLWcmoomh4/hqdefault.jpg" width="260" alt="Four AIs sat down at a poker table. One left with 3,142."></a> | <a href="https://www.youtube.com/watch?v=qNrIjx2sDdY"><img src="https://img.youtube.com/vi/qNrIjx2sDdY/hqdefault.jpg" width="260" alt="Four AIs played Hearts for 613 moves. No winner."></a> |
| **Gin Rummy:** [Two AIs, 363 moves, one winner: 200 to 96](https://www.youtube.com/watch?v=7EyiZPkJbn4) | **Bridge:** [Four robots played Bridge. One side scored 430.](https://www.youtube.com/watch?v=MCubDyToujs) | **Checkers:** [Two AIs played checkers for 445 moves. One survived.](https://www.youtube.com/watch?v=-Vg5nDoTBnI) |
| <a href="https://www.youtube.com/watch?v=7EyiZPkJbn4"><img src="https://img.youtube.com/vi/7EyiZPkJbn4/hqdefault.jpg" width="260" alt="Gin Rummy: Two AIs, 363 moves, one winner: 200 to 96"></a> | <a href="https://www.youtube.com/watch?v=MCubDyToujs"><img src="https://img.youtube.com/vi/MCubDyToujs/hqdefault.jpg" width="260" alt="Four robots played Bridge. One side scored 430."></a> | <a href="https://www.youtube.com/watch?v=-Vg5nDoTBnI"><img src="https://img.youtube.com/vi/-Vg5nDoTBnI/hqdefault.jpg" width="260" alt="Two AIs played checkers for 445 moves. One survived."></a> |
| **Global Conquest:** [Three AIs fought for 1500 moves. Nobody won.](https://www.youtube.com/watch?v=GQL2g-nS388) | **Battleship:** [Two AIs fought 123 moves. One ship decided it.](https://www.youtube.com/watch?v=0hW75YLunrA) | **Go:** [Two AIs played Go for 108 moves. One point decided it.](https://www.youtube.com/watch?v=hYHw2HUetAI) |
| <a href="https://www.youtube.com/watch?v=GQL2g-nS388"><img src="https://img.youtube.com/vi/GQL2g-nS388/hqdefault.jpg" width="260" alt="Global Conquest: Three AIs fought for 1500 moves. Nobody won."></a> | <a href="https://www.youtube.com/watch?v=0hW75YLunrA"><img src="https://img.youtube.com/vi/0hW75YLunrA/hqdefault.jpg" width="260" alt="Battleship: Two AIs fought 123 moves. One ship decided it."></a> | <a href="https://www.youtube.com/watch?v=hYHw2HUetAI"><img src="https://img.youtube.com/vi/hYHw2HUetAI/hqdefault.jpg" width="260" alt="Two AIs played Go for 108 moves. One point decided it."></a> |
| **Reversi:** [Three AI games. Red Force won all of them.](https://www.youtube.com/watch?v=jWPrcZ-9Rjg) | **Connect Four:** [Same AI on both sides. Blue still won 4 of 5.](https://www.youtube.com/watch?v=9Viq9jpr8sE) | **Chinese Checkers:** [Two AIs. 145 moves. One star. Who gets home first?](https://www.youtube.com/watch?v=8bwtk6oDaqc) |
| <a href="https://www.youtube.com/watch?v=jWPrcZ-9Rjg"><img src="https://img.youtube.com/vi/jWPrcZ-9Rjg/hqdefault.jpg" width="260" alt="Reversi: Three AI games. Red Force won all of them."></a> | <a href="https://www.youtube.com/watch?v=9Viq9jpr8sE"><img src="https://img.youtube.com/vi/9Viq9jpr8sE/hqdefault.jpg" width="260" alt="Connect Four: Same AI on both sides. Blue still won 4 of 5."></a> | <a href="https://www.youtube.com/watch?v=8bwtk6oDaqc"><img src="https://img.youtube.com/vi/8bwtk6oDaqc/hqdefault.jpg" width="260" alt="Chinese Checkers: Two AIs. 145 moves. One star. Who gets home first?"></a> |
| **Gomoku:** [Same AI, three games, three different endings](https://www.youtube.com/watch?v=d_TRieeZ1Q4) | **Hex:** [65 moves of AI Hex. Won by a single stone.](https://www.youtube.com/watch?v=EMUIhg2tE68) | **Dots & Boxes:** [Dots and Boxes: Red Force won all 3 games. Blue Force led once.](https://www.youtube.com/watch?v=3Jqp4CdY4Iw) |
| <a href="https://www.youtube.com/watch?v=d_TRieeZ1Q4"><img src="https://img.youtube.com/vi/d_TRieeZ1Q4/hqdefault.jpg" width="260" alt="Gomoku: Same AI, three games, three different endings"></a> | <a href="https://www.youtube.com/watch?v=EMUIhg2tE68"><img src="https://img.youtube.com/vi/EMUIhg2tE68/hqdefault.jpg" width="260" alt="65 moves of AI Hex. Won by a single stone."></a> | <a href="https://www.youtube.com/watch?v=3Jqp4CdY4Iw"><img src="https://img.youtube.com/vi/3Jqp4CdY4Iw/hqdefault.jpg" width="260" alt="Dots and Boxes: Red Force won all 3 games. Blue Force led once."></a> |
| **Nine Men's Morris:** [146 moves, nine men, and a very polite stalemate](https://www.youtube.com/watch?v=nxFqzAbI4g8) | **Mancala:** [Two AIs, 3 games, 47 moves. One always wins.](https://www.youtube.com/watch?v=shvtSp0RTiQ) | **Backgammon:** [Two AIs played 135 moves. One scored zero.](https://www.youtube.com/watch?v=ll5vz5zKPvY) |
| <a href="https://www.youtube.com/watch?v=nxFqzAbI4g8"><img src="https://img.youtube.com/vi/nxFqzAbI4g8/hqdefault.jpg" width="260" alt="Nine Men's Morris: 146 moves, nine men, and a very polite stalemate"></a> | <a href="https://www.youtube.com/watch?v=shvtSp0RTiQ"><img src="https://img.youtube.com/vi/shvtSp0RTiQ/hqdefault.jpg" width="260" alt="Mancala: Two AIs, 3 games, 47 moves. One always wins."></a> | <a href="https://www.youtube.com/watch?v=ll5vz5zKPvY"><img src="https://img.youtube.com/vi/ll5vz5zKPvY/hqdefault.jpg" width="260" alt="Backgammon: Two AIs played 135 moves. One scored zero."></a> |
| **Tic-Tac-Toe:** [Blue won 4, Red won 2, and 4 games were draws](https://www.youtube.com/watch?v=pnxcb1AwYL4) |
| <a href="https://www.youtube.com/watch?v=pnxcb1AwYL4"><img src="https://img.youtube.com/vi/pnxcb1AwYL4/hqdefault.jpg" width="260" alt="Tic-Tac-Toe: Blue won 4, Red won 2, and 4 games were draws"></a> |

<!-- watch-it-play:end -->

## Contents

[The WOPR terminal](#the-wopr-terminal) · [Board and card games](#board-and-card-games) · [Features](#features) · [Screenshots](#screenshots) · [The cast](#the-cast) · [Install](#install) ·
[Playing](#playing) · [Watch: AI vs AI](#watch-ai-vs-ai) · [LAN play](#lan-play) · [Play history and Nova's reviews](#play-history-and-novas-reviews) ·
[AI](#ai) · [Architecture](#architecture) · [Build](#build) · [Tests](#tests) · [Licences](#licences)

## The WOPR terminal

![The WOPR terminal](docs/screenshots/wopr-terminal.png)

The app starts with an intro video, an original homage to the film's logon scene (no film footage or audio), then
drops you at the terminal. Type, or use the arrow keys and Return:

| Command | What it does |
|---|---|
| `LIST GAMES` | The film's 15 games in order, then 13 more. Unknown ones are marked COMING SOON |
| `PLAY <game>` or just the name | Opens it: `CHESS`, `POKER`, `TIC-TAC-TOE`, `GLOBAL THERMONUCLEAR WAR` |
| `HELP GAMES`, `HELP` | What is on offer |
| `JOSHUA` / `LOGON` | Replays the intro |
| `TIC TAC TOE 0` | Zero players. Watch the machine learn something |

`GLOBAL THERMONUCLEAR WAR` asks whether you would prefer a good game of chess first, then opens
[GTNW](https://github.com/kochj23/GTNW) if it is installed. **Games ▸ WOPR Terminal** (⌘0) brings the terminal back;
**Games ▸ Chess** (⌥⌘C) and **Games ▸ Board Games…** (⇧⌘B) go straight to a game. Pass `--skip-intro` to start at
the prompt.

## Features

- **Rules engine written in Swift.** It handles castling, en passant, promotion (with a picker), check, checkmate,
  stalemate, the 50-move rule, threefold repetition and insufficient material. Perft results match the standard
  reference counts for the start position, Kiwipete and positions 3 to 6.
- **FEN and PGN import and export.** The parser handles comments, variations, `;` line comments and NAGs, with size
  and ply limits. Imported games open in study mode.
- **A 3D board in SceneKit.** It renders on Retina with HDR bloom and soft shadows. You can orbit and zoom the camera,
  flip the board, and switch to a flat 2D board (⌥⌘D).
- **36 capture battles, one for each attacker → victim pair.** Each battle has an attack style, the victim's reaction,
  a defeat style and the winner's flourish, and the camera swings in for it. You can skip a battle with a click, Space
  or Esc. Speed runs from 0.5× to 3×, and *Skip animations* turns battles off altogether.
- **Carnage dial** (Settings › Animation: Tame, Brutal, Maximum; Maximum by default). At the kill the board shakes, a
  hit flash goes off, the loser sprays hydraulic fluid and oil and has parts torn off, and a scorch mark stays where it
  died for the rest of the game. A fresh board starts clean.
- **Procedural sound.** Every effect is synthesised at runtime with AVAudioEngine; no audio samples ship.
- **Modes:** play Nova at 8 levels (Cadet to Supernova), hot-seat on one Mac, LAN play between two Macs, or
  **Watch** an AI-vs-AI game: Nova's engine or any language model on each side (model vs model, engine vs model).
  The current game saves itself and resumes at the next launch. All state stays inside the app's container.
  Saves from older versions are migrated forward. A save from a newer version of GTNW Chess, or one that is damaged,
  is never deleted: it is moved aside to `current-game.unreadable-<date>.json` in the same folder, the app tells you
  where it went, and a new game starts.
- **Learning tools:**
  - Legal-move dots and highlighting of pieces under attack.
  - Hints (⌘H) and takebacks (⌘Z).
  - Coach notes on the last move and the threats in the position.
  - A recap at the end of the game with accuracy and the turning point.
- **Chess clock.** The presets range from 3+0 to 30+0. A side that runs out loses on time.
- **Native Mac chrome:**
  - Menus for New Game, Open/Save PGN, Undo, Flip Board, 2D/3D and Full Screen.
  - A Settings window with Graphics, Animation, Sound, Coach, Nova Games, AI and About tabs.
  - Window restoration and an original app icon.

## Screenshots

| | |
|---|---|
| ![Battle: Solar Vaulter vs Void Eclipse](docs/screenshots/battle-1.png) | ![Battle: Solar Oracle vs Void Vaulter](docs/screenshots/battle-2.png) |
| ![Battle: Solar Drone vs Void Drone](docs/screenshots/battle-3.png) | ![Nova coaching through the LAN Ollama](docs/screenshots/coach.png) |
| ![Built-in fallback when AI is off](docs/screenshots/ai-fallback.png) | ![2D study board](docs/screenshots/board-2d.png) |

## The cast

| Piece | Solar (white) | Void (black) | Attack | Defeat |
|---|---|---|---|---|
| Pawn | Drone | Drone | spark ram | pops into sparks |
| Knight | Vaulter | Vaulter | spring-heeled vault slam | launched on its spring |
| Bishop | Oracle | Oracle | prism beam | prism shatters |
| Rook | Bastion | Bastion | cannon salvo | blocks collapse |
| Queen | Corona | Eclipse | satellite strike | stardust spiral |
| King | Regent | Regent | gravity crush | crown falls (checkmate finale) |

The victim's reaction and the attacker's flourish change with the pair, so no two of the 36 battles play the same way.
A test checks that all 36 are distinct.

## Install

### What you need

- A Mac with **Apple Silicon** (M1 or later). The app is arm64 only.
- **macOS 14 Sonoma** or later.
- About 110 MB of disk space. Stockfish is bundled, so there is nothing else to install.
- Optional: a local AI server ([Ollama](https://ollama.com), LM Studio/MLX, Open WebUI) or an OpenRouter/OpenAI API
  key if you want Nova to talk. Without one, the coach and banter use scripted lines and everything else works.

### Step by step

1. **Download** `GTNWChess-v<version>-build<N>.dmg` from the
   [latest release](https://github.com/kochj23/GTNWGames/releases/latest).
2. **Open the DMG** and drag **GTNW Chess** onto the **Applications** shortcut next to it. Eject the DMG.
3. **First launch.** The app is signed ad hoc, not notarized with an Apple Developer ID, so Gatekeeper blocks a
   double-click the first time. Either:
   - right-click (or Control-click) **GTNW Chess** in Applications, choose **Open**, then click **Open** again; or
   - on macOS 15 and later, if there is no Open button: try to open the app once, then go to **System Settings ›
     Privacy & Security**, scroll down to *"GTNW Chess" was blocked*, click **Open Anyway** and confirm.

   You only do this once. If you would rather not trust a prebuilt binary, [build it yourself](#build): it takes a
   couple of minutes.
4. **Local Network prompt.** The first time you open *LAN play*, macOS asks whether GTNW Chess may find devices on
   your local network. Allow it if you want to play another Mac over Wi-Fi; deny it and everything else still works.
5. **Optional: AI.** Settings › AI. Leave the backend on **Auto** to use the first local server that answers, or pick
   one and paste an API key. Keys go into the Keychain (see below), never into preferences files.
6. **Optional: play history.** Settings › Nova Games. This only applies to the author's home network. Everyone else
   can ignore it: games still save locally and can be exported as PGN.

### Updating and removing

- **Update:** quit the app, drag the new version over the old one in Applications, and do the right-click › Open step
  again (a new ad hoc build counts as a new app to Gatekeeper). Saved games and settings carry over.
- **Uninstall:** delete the app, then optionally remove
  `~/Library/Application Support/GTNW Chess`, `~/Library/Preferences/com.jkoch.gtnwchess.plist`,
  `~/Library/Caches/com.jkoch.gtnwchess`, and any Keychain items listed below (Keychain Access › search "gtnwchess" or
  "nova-games").

### Why GTNW Chess may ask for Keychain access

At some point macOS may show *"GTNW Chess wants to use your confidential information stored in … in your keychain."*
That is expected, and it is worth explaining exactly why, because a chess game asking for your keychain should make
you suspicious.

**What it stores.** The app keeps every secret it has in the macOS login Keychain, and nothing else there:

| Keychain service | Account | What it is | When it is created |
|---|---|---|---|
| `com.jkoch.gtnwchess.<backend>` (e.g. `.openrouter`, `.openai`) | the backend | An AI API key you pasted into Settings › AI | Only if you enter a key |
| `com.jkoch.gtnwchess.gamessite` | your Nova Games username | Your Nova Games site password | Only if you sign in to Nova Games |
| `nova-games-pg` | `gtnwchess_mac` | Database password for the author's own Macs on his home LAN | Only via `--setup-credentials` on those Macs |

If you never enter an API key and never sign in to Nova Games, the app never writes to your Keychain and you will
never see the prompt.

**Why the Keychain and not a settings file.**
1. **It is encrypted at rest.** Preferences (`.plist`) and app-support files are plain text that any process running
   as you, any backup, and any sync tool can read. Keychain items are encrypted and locked with your login.
2. **Access is per app.** Each item records which app created it. Another program cannot quietly read your OpenRouter
   key; macOS asks you first. That is the same prompt you are seeing, working in your favour.
3. **Secrets stay out of logs, crash reports and exported games.** The app never writes a password or key to
   `UserDefaults`, files, logs or error messages. The Keychain is the only place they exist, so a PGN export or a
   screenshot of Settings cannot leak one.
4. **Uninstalling or resetting is clean and visible.** You can see, inspect and delete every item in Keychain Access,
   and *Sign out* in the app deletes the stored password straight away.
5. **It is the platform's standard.** Apple's guidance is to store credentials in the Keychain. Rolling our own
   encryption, or hiding keys in the app bundle, would be less safe, not more.

**Why macOS asks again after an update.** Keychain items remember the exact code signature of the app that created
them. GTNW Chess is signed ad hoc, so every new build has a new signature, and macOS cannot tell that 1.0.1 is the same
app as 1.0.0. It asks you to confirm. Click **Always Allow** to let the new version read the items the old one stored.
**Deny** is safe too: the app keeps working, and it just asks you to sign in or paste the key again.

**What it never does.** The app only reads the items in the table above, by exact service name. It does not list,
read or touch your other passwords, Safari logins, Wi-Fi keys or certificates, and it never sends a secret anywhere
except to the service it belongs to: an AI key to that AI provider, the Nova Games password to the Nova Games site
over pinned TLS. It is all in [`Play/Credentials.swift`](GTNWChess/Play/Credentials.swift) and NovaAIKit if you want
to check.

**For the author's LAN Macs only:**
`"/Applications/GTNW Chess.app/Contents/MacOS/GTNW Chess" --setup-credentials` fetches the play-history database
password from the Games server over SSH (key auth, never prompts, value never printed) and stores it as
`nova-games-pg` / `gtnwchess_mac`. Other Macs sign in to Nova Games from the app instead.

## Playing

| Action | How |
|---|---|
| Move | Click a piece, then a target. Legal targets show as dots. |
| Orbit / zoom | Drag / scroll on the 3D board. ⌘0 resets the camera. |
| Skip a battle | Click, Space or Esc |
| Hint / takeback | ⌘H / ⌘Z (no takebacks in LAN games) |
| Flip board, 2D/3D, full screen | ⌥⌘F, ⌥⌘D, ⌃⌘F |
| Offer a draw, resign | **Game** menu |

**Settings › Keys** remaps the gameplay shortcuts: Hint, Undo Move, Flip Board, Toggle 2D / 3D, Reset Camera and Skip
Battle. Click a shortcut and press the new keys. Use Esc, or a key with ⌘ or ⌃. A shortcut that another command
already uses is refused, and that includes the fixed File and window shortcuts (⌘N, ⌘O, ⌘S, ⇧⌘H, ⇧⌘J, ⇧⌘C, ⌃⌘F).
**Reset to Defaults** restores the keys above. They are stored in UserDefaults as `keys.<command>`.

**Accessibility.** Every square on the 2D board is a VoiceOver button that reads its square and piece, and whether
it is selected, a legal move or in check. Each player row reads as one sentence: side, name, whether it is that
side's move, captures and clock. Moves, the battle banner, promotion choices and the side-panel buttons have
spoken labels or hints. With **Reduce motion** on (System Settings › Accessibility › Display), captures skip the
battle and the cinematic camera, the captured piece just fades, the board flips without animating, and the battle
banner fades instead of sliding.

Nova accepts a draw only after move 10 and only when her own evaluation is no better than +0.3.

## Watch: AI vs AI

**Game › New Game… › Watch AI vs AI.** Each side is either **Nova engine** (one of the 8 levels) or a **language
model** picked with NovaAIKit's backend + model picker. Every side defaults to the engine.

- **Spectator bar:** a SPECTATING badge with the matchup (for example `qwen3:8b vs Nova (Captain)`), Pause/Resume,
  a pace control (Blitz, Normal, Savour) and **Take over**. The player rows show each side's model name with a chip
  icon.
- **Take over** gives you the side to move. The other side keeps whatever it was, engine or model. The AI-vs-AI
  session ends there as `taken_over`, and a normal session in your name starts from that position.
- **Auto-next:** a new game starts 10 seconds after each one ends, unless you pause.
- **Recording:** watch games are recorded as player `AI vs AI` with `summary.spectator = true`, so they never count
  toward anyone's stats. Nova's journal writes an "AI vs AI" entry that names the models.

### Model vs model

A model side gets the position (FEN), the full list of legal moves in SAN and the last 12 moves. It answers with one
move.

```mermaid
flowchart TD
    T[Model side to move] --> Q["ModelPlayer asks backend + model<br/>(FEN, legal moves, recent moves)"]
    Q --> V{"MoveValidator<br/>(one validator for every driver)"}
    V -->|legal| C["commit(move)<br/>same path as clicks, engine, LAN"]
    V -->|"invalid or error (ask 1-2)"| R[Re-ask with the error]
    R --> Q
    V -->|"invalid on ask 3"| F["Nova engine plays this move<br/>fallbacks[side] += 1"]
    F --> C
    Q -.->|every reply| E[("model_reply event<br/>side, backend, model, excerpt,<br/>latency_ms, valid, fallback")]
```

- **Validation:** the reply is accepted only if it holds a legal move (SAN such as `Nf3` or `O-O`, or UCI such as
  `g1f3`). Prose around the move is fine. Up to 2 re-asks quote the error back to the model. After the third failed
  answer, Nova's engine plays that move at the side's fallback level.
- **Recording:** every reply is a `model_reply` event, so replays and journals read the record and never call a model
  again. `summary.matchup.sides[]` has `kind: "model"` with `backend`, `model` and `label`, and `summary.fallbacks`
  counts engine fallbacks per model side.
- **Never blocks:** model calls run asynchronously. The board, the animations and the pace delay carry on as normal.

### Providers

The model picker offers every backend NovaAIKit 1.1 knows. Local and LAN backends are Ollama (the fleet hosts by
default), MLX, TinyLLM, TinyChat and Open WebUI. The cloud backends are OpenRouter, OpenAI, Anthropic (Claude), Google
Gemini, xAI (Grok), Mistral, DeepSeek and Meta Llama API. Nova Gateway is also offered when Nova is allowed. Cloud
backends need an API key in Settings › AI. The key stays in the Keychain, goes only over https, and never appears in
events, summaries or logs. Local models are the default because they cost nothing.

### No Nova

Settings › AI › **Allow Nova** turns off every Nova dependency (the Nova Gateway backend), so you can run GTNW Chess
with no Nova at all. Requests that need Nova then fail with "Nova is turned off", and the model pickers stop offering
it. With AI off altogether, the coach, banter and recaps use the built-in script, and every Watch side plays as Nova's
engine.

## Board and card games

The board-games window, skinned like GTNW's command centre, holds 18 games besides chess. Every one of them uses the
same robots, attacks and battles as chess: pieces are robots chosen by rank (a crowned checker is a Regent), moves
slide, hop, drop or beam in, and every capture is a battle (a full one, or quick strikes when one move takes many).
Gore runs from clean at Carnage 0 to torn-apart, oil-geysering wrecks that scar the board. Card games are dealt from a
3D deck onto a felt table with a robot at every seat.

![Poker at the WOPR table](docs/screenshots/poker.png)

| Game | Players | Notes |
|---|---|---|
| Checkers | 2 | American rules: captures are mandatory, multi-jumps chain, the far row crowns a king |
| Reversi | 2 | Outflank to flip; passes are automatic; most discs wins |
| Connect Four | 2 | Click anywhere in a column to drop |
| Chinese Checkers | 2, 3, 4 or 6 | Step or chain hops; fill the opposite point (one of yours inside counts, so squatters can't block you) |
| Gomoku | 2 | 15×15, five or more in a row |
| Hex | 2 | BLUE joins top–bottom, RED joins left–right; never a draw |
| Dots & Boxes | 2 | Close a box to claim it and move again |
| Nine Men's Morris | 2 | Place, slide, fly at three; a mill removes an enemy man |
| Mancala | 2 | Kalah: sow, land in your store to go again, capture from an empty pit |
| Backgammon | 2 | Dice rolled for you each turn; no doubling cube |
| Go 9×9 | 2 | Area scoring, 7.5 komi; PASS is a button |
| Battleship | 2 | Your fleet on the left, theirs hidden on the right |
| Global Conquest | 2, 3 or 4 | Reinforce, attack with dice, fortify; hold a whole theatre for bonus armies |
| Tic-Tac-Toe | 2 | The game the WOPR learned from |
| Black Jack | 1 vs the house | Hit, stand, double; the dealer robot stands on 17 |
| Poker | 2–6 | Texas Hold'em, rising blinds; last player with chips wins |
| Hearts | 4 | Pass three, avoid hearts and the Q♠, or shoot the moon |
| Gin Rummy | 2 | Draw, discard, knock or go gin; first to 100 |
| Bridge | 4 | Contract bridge, you and North against East and West; Nova bids and plays the other three |

To play:
- **Seats:** set each force's commander to Human, or AI at Easy / Medium / Hard / Nova.
- **Moving:** click a piece then its destination (or a single cell for placement games), or pick from the Moves list. That list is also the keyboard and VoiceOver path.
- **Nova:** she adds a dry one-liner on big moves and at the end. **Ask Nova** gets her read of the position.
- **DEFCON chip:** tracks how your side is doing.
- **LAN:** two-player games can be played Mac to Mac with **Host** / **Join** and the 6-digit pairing code, over the same encrypted link chess uses.
- **Recording:** games are saved to play history like chess games, with the seed and the move list, so every game can be replayed.
- **Launching into a game:** start with `--board-game go` (add `--players 3` for a multi-player game) and the window opens on it.
- **Graphics:** Settings › Graphics › Quality (Standard / High / Ultra) sets frame rate, anti-aliasing, ambient occlusion, motion blur, depth of field and the Metal post pass for both windows.

### Playing Nova from Slack or Signal

`GTNW Games --wopr` plays one turn headless: JSON on stdin (game, seed, history, level, your move), JSON on stdout (the moves played, the status, the legal moves) plus an optional PNG of the board.

Nova's gateway answers any message starting with `wopr` through it, with no LLM in between:
- `wopr play chess hard`
- `wopr play conquest 3 nova`
- `wopr e4`
- `wopr #3` (the 3rd move in the list)
- `wopr moves`, `wopr board`, `wopr resign`

On Slack the board image is posted into the thread.

### Ratings and the GTNW link

Nova rates every human game, from this app and from Slack, per player per game (Elo). The AI levels are fixed marks: Easy 800, Medium 1100, Hard 1400, Nova 1700.
- **Where to see them:** a **WOPR Standings** table on Grafana's Home page, and a weekly standings post.
- **GTNW link:** your last 30 days of results are published to the Games DB, where a running **GTNW** campaign picks them up. A win calms the Joint Chiefs (DEFCON relief); a loss gives the press something to ask about.

## LAN play

One Mac hosts the game (File › Host LAN Game…) and shows a 6-digit pairing code. The other Mac finds it over Bonjour
(`_gtnwchess._tcp`), or connects by address, and enters the code.

- **Transport:** TLS 1.2 with a pre-shared key, `TLS_PSK_WITH_AES_128_GCM_SHA256`. The key is
  HKDF-SHA256(code, salt `gtnwchess-lan-v1`), so a wrong code never completes the handshake. Messages are
  length-prefixed JSON frames of at most 64 KB.
- **Refereeing:** each Mac checks every incoming move against its own rules engine. Wrong ply, wrong turn, illegal
  moves, and moves after the game ended are all rejected, and the two Macs resync from the host's state.
- **Reconnect:** a guest that drops reconnects with exponential backoff and resumes the same game. The game also
  survives quitting and relaunching on either Mac.
- **In-game:** an optional clock, draw offers, resignation, and flag-fall (called by the flagged side's own Mac).
- **Players:** each player's display name defaults to their macOS first name, and each Mac coaches only its own player.

## Play history and Nova's reviews

Every finished game is written to the shared Nova Games play history as game `gtnwchess`. Each **game is one
session**: in a LAN game only the host writes it, and the guest writes nothing. Writing never blocks play, because
each write goes to a local queue in the app container first and is sent from there.

```mermaid
flowchart LR
    G[GameController] -->|every ply, draw offer, resign, takeback| R[PlayRecorder]
    G -->|game over| A[Stockfish analysis<br/>accuracy, blunders, decisive moment]
    A --> R
    R --> O[(PlayOutbox<br/>play-outbox.json<br/>in app container)]
    O -->|login keychain has gtnwchess_mac| PG[(Games DB<br/>Postgres, TLS verify-full<br/>RLS: own rows, no DELETE)]
    O -->|signed-in site user| API[games-saves HTTPS API<br/>Origin + CSRF, pinned root CA]
    API --> PG
    PG --> REP[nova_game_report.py<br/>Nova's column + weekly Rivalry report]
    PG --> HUB[nova_minion_hub /games<br/>Nova Cluster dashboard]
```

- **Session data:**
  - Players, result, termination, opening (ECO), move count and duration.
  - Captures by piece type, checks, a material graph, and the PGN.
  - The game's gameplay RNG `seed`. In Watch games, also `spectator`, `matchup` and `fallbacks`.
  - Stockfish analysis: accuracy, average centipawn loss, blunders, mistakes and inaccuracies, the biggest swing, and
    the decisive moment.
- **Events:**
  - One `ply` event per move, plus `takeback`, `draw_offer` and `resign`.
  - In Watch games with a model side, a `model_reply` event for each answer the model gave.
  - A `move` event per move with SAN, UCI, the evaluation before and after, the classification and the clock.
  - A final `game_over`.
- **Classification:** each move is classified by the drop in win percentage, Lichess-style: best, good, inaccuracy
  (10 or more), mistake (20 or more), blunder (30 or more).
- **Privacy:** Jordan's own games are written as player `default`, and an opponent's display name appears only in the
  summary. The *Name me in Nova's reviews* toggle (Settings › Nova Games) is **off** by default and is stored on the
  player's Nova Games account. While it is off, Nova's columns call that player "the challenger".
- **Signing in on other Macs:** a Mac without the database role signs in to Nova Games on the first run. The password
  is kept only in that Mac's Keychain (`com.jkoch.gtnwchess.gamessite`). Until the player signs in, results wait in
  the queue.

## AI

All AI goes through [NovaAIKit](https://github.com/kochj23/NovaAIKit) 1.1.0. NovaAIKit provides:

- AI on/off, and backend, model and URL pickers.
- A status indicator.
- Automatic failover between Ollama endpoints.
- Keys stored only in the Keychain (`com.jkoch.gtnwchess.*`) and sent only over https.
- A built-in scripted fallback for every feature.
- Per-request backend and model overrides, which Watch's model sides use, and the **Allow Nova** switch.

```mermaid
flowchart TD
    E[Stockfish 19 via UCI<br/>retry once, then built-in engine] -->|decides every move| B[Board]
    B --> F[CoachFacts<br/>last move, threats, mate threats, legal moves]
    F --> P[Nova persona prompt]
    P --> N{NovaAIKit<br/>Auto: LAN Ollama nova-core8 → nova-core3<br/>or chosen backend}
    N -->|reply| V{ChessMentionValidator<br/>every SAN, square and<br/>'piece on square' claim<br/>checked against the position}
    V -->|valid| UI[Coach / battle banter / recap]
    V -->|invented move or false claim| S[Scripted text]
    N -->|off, offline, error| S
    S --> UI
```

The language model writes the coach notes, the battle banter between pieces, and the end-of-game recap, which roasts
the moves and never the people. Stockfish picks every move Nova plays. The game checks every move or square the model
mentions against the real position and falls back to the scripted line if anything doesn't match. The default
backend is the LAN fleet's Ollama, and the app ships no keys.

Banter and the automatic coach go through a **chat gate**: event + probability + cooldown + situation. A queen
capture, a check or a threat on the board always gets the model. Ordinary events get it at the level's chat rate,
and only after the level's cooldown. Gated-out events use the scripted line and cost nothing. The rates, cooldowns
and Nova's voice at each level come from a per-level **personality table**, bundled as JSON. The same table sets the
built-in engine's noise and aggression.

## Architecture

```mermaid
flowchart TB
    subgraph UI[SwiftUI + AppKit]
      CV[ContentView / SidePanel / Sheets]
      SV[SettingsView + NovaAISettingsView]
      B3["Board3DView: SCNView"] & B2[Board2DView]
    end
    GC["GameController<br/>@MainActor"] --> CV
    CV --> GC
    GC --> CH[Chess: Position, Game, SAN, FEN, PGN, Openings]
    GC --> EN["EngineService<br/>UCIEngine (Stockfish) + FallbackEngine"]
    GC --> BS[BoardScene<br/>PieceFactory, BattlePlan, Effects]
    GC --> AU[SoundPlayer + Synth]
    GC --> AI[NovaNarrator → NovaAIKit]
    GC --> LAN[LANSession<br/>Bonjour + TLS-PSK]
    GC --> REC[PlayRecorder → PlayOutbox → PGPlaySink / SitePlaySink]
    GC --> ST[GameStore<br/>current-game.json]
    B3 --> BS
```

The capture-animation pipeline:

```mermaid
sequenceDiagram
    participant U as Player / engine / LAN peer
    participant G as GameController
    participant R as Rules (Game)
    participant S as BoardScene
    participant A as NovaNarrator
    U->>G: commit(move)
    G->>R: play(move) (legal or rejected)
    R-->>G: PlayedMove (captured kind, check, SAN)
    G->>G: record ply, autosave, banner "Solar Corona vs Void Bastion"
    G->>A: battle banter (AI or script)
    G->>S: animate(PlayedMove, before, after, prefs)
    S->>S: BattlePlan.make(attacker, victim)
    Note over S: approach → reaction → strike → defeat → flourish<br/>timeline node drives phases, ×speed, cinematic camera
    Note over S: at defeat: carnageImpact() — flash, shake, fluid spray,<br/>torn-off parts, persistent scorch (×carnage)
    alt Skip (click / Space / Esc) or 2D board
        S->>S: endBattle(): final state now
    end
    S-->>G: completion (exactly once)
    G->>G: highlights, coach, Nova's reply or game over
```

### Design notes (ideas adopted from id Software's released source; no code copied)

| Idea | Source | In GTNW Chess |
|---|---|---|
| Gameplay RNG kept apart from cosmetic RNG, seed recorded | Doom `P_Random` / `M_Random` | `SplitMix64`, seeded per game. It drives the random side and the built-in engine's noise, and the seed is saved in the summary. Battle effects and chatter use system random. Stockfish's own skill randomness is internal to Stockfish. |
| The record is the source of truth | Quake III `Com_InitJournaling` | Each model reply, with its latency and any fallback, is an event, and replays and journals never call a model again |
| One command type and one validator for every driver | Quake III `BotInputToUserCommand` | Clicks, Stockfish, LAN peers and models all go through `commit` → `Game.play`. Model text goes through `MoveValidator` first, and a fallback just swaps the source to the engine. |
| Personality as data with a default block | Quake III `chars.h` / `BotLoadCachedCharacter` | `Personality` table per level, bundled JSON |
| Gated chatter | Quake III `BotChat_*` | `ChatGate` for banter and the auto coach |

## Build

You need Xcode 16 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and Stockfish for the bundle step
(`brew install stockfish`, or run `scripts/fetch-stockfish.sh`).

```sh
xcodegen generate
xcodebuild -project GTNWChess.xcodeproj -scheme GTNWChess -configuration Release -derivedDataPath ./dd build
```

The post-build script `scripts/bundle-stockfish.sh` copies the engine to `Contents/MacOS/stockfish`. Its licence, the
authors list and the source offer go to `Contents/Resources/Stockfish/`. Release builds compile with zero warnings.

The app is signed with the **hardened runtime** and needs no entitlements: Stockfish runs as a separate,
separately signed process, so nothing is loaded into the app. `"GTNW Chess.app/Contents/MacOS/GTNW Chess" --selftest`
checks the rules engine and asks the bundled Stockfish for a move. It exits 0 when both work. Xcode leaves the
hardened runtime off for the Debug test host, so an integration test re-signs a copy of the app with it and runs
`--selftest`.

### Logs

Diagnostics go to the unified log, with one `Logger` per area (`app`, `engine`, `store`, `lan`, `play`, `ai`,
`audio`) under the subsystem `com.jkoch.gtnwchess`:

```sh
log stream --predicate 'subsystem == "com.jkoch.gtnwchess"' --level info
```

They cover Stockfish retries and fallback, saves that are set aside, autosave failures, LAN and play-history
problems, and model moves that are rejected. Model reply text is never logged in readable form. `print` is used
only for the CLI's own output (`--selftest`, `--setup-credentials`).

### Release

```sh
tools/release.sh --dry-run    # archive, export, check, sign ad hoc and build the DMG in a temp folder; copies nothing
tools/release.sh              # the same, then copies the DMG to /Volumes/Data/xcode/binaries and /Volumes/NAS/binaries
tools/release.sh --notarize   # Developer ID signing + notarization + stapling (off by default)
```

The script archives the Release build and checks the bundle before it signs anything. Stockfish must be present,
arm64 and Stockfish 19, and its SHA-256 must match `scripts/stockfish.sha256`. Its GPL files must be there too. The
bundle must not contain any certificate, key or credential file, PEM block or known API-key prefix. The two Nova Games
CA certificates are left out of the release, so a released build has no Nova Games play history and does not offer
the sign-in. After signing (hardened runtime) it runs `--selftest`, builds the DMG, mounts it and checks it again.
`--notarize` reads `DEVELOPER_ID` (default: the first Developer ID Application identity in your keychain) and
`NOTARY_PROFILE`, a `notarytool store-credentials` profile, so the credentials stay in the Keychain. The script
never publishes a GitHub release.

## Tests

```sh
xcodebuild -project GTNWChess.xcodeproj -scheme GTNWChess -derivedDataPath ./dd test
```

GitHub Actions (`.github/workflows/build.yml`) builds and runs the whole suite on every push and pull request to
`main`, on a GitHub-hosted `macos-15` runner. It installs Stockfish with Homebrew, so the bundle step copies it in and
the Stockfish integration tests run. Tests that need Postgres 17 or a Metal device skip themselves when those are
missing.

The suites cover all seven categories:

| Category | What it covers |
|---|---|
| Unit | One logger per area and `print` only in the CLI (source scan), Reduce Motion turns off battles and the cinematic camera, remappable keys (defaults equal the 1.1 keys, round trip through UserDefaults, duplicates and fixed shortcuts rejected, invalid keys rejected, reset), model-move validator (SAN, UCI, prose, illegal, empty), model player info, prompts, matchup/fallbacks summary, old-save decoding, save-format migration (format 1 → current), newer save formats refused, SplitMix64, seed recording, personality table, chat gate, Perft (6 positions), FEN, SAN, castling, en passant, promotion, every draw rule, PGN, openings, win%/accuracy/classification, UCI parsing, battle plans, cast, coach facts, AI validator, clocks, recorder payloads, LAN codec, referee, consent form |
| Security | Keychain naming, no key over http, no shipped keys, UCI/FEN/PGN injection and size limits, LAN frame limits, PSK per code, referee rejects out-of-turn, illegal and stale moves, site sign-in validation, Origin/CSRF, consent OFF never sends a name, a source scan for secrets and household names, bundled CAs, a build without the CAs offers no play history, oversized and foreign saves rejected before parsing, a cloud model side's key only in the https Authorization header and never in events, summaries or the feed, clipped reply excerpts |
| Performance | Perft budget, move generation throughput, PGN round trip, coach facts per move, engine response, synth, scene sync, summary size, move validator on long rambling replies |
| Retry | Backoff maths, outbox (transient kept, permanent dropped, order, persistence, cap), engine retry → fallback, illegal engine reply, AI retry and fallback, LAN reconnect giving up cleanly, model invalid-then-valid re-ask with the error, 3 invalid answers → engine fallback, backend down |
| Integration | Real Stockfish (skipped if absent), the bundled Stockfish launched from a copy of the app re-signed with the hardened runtime (`--selftest`), TLS-PSK LAN on loopback incl. wrong code and reconnect, play history against a throwaway TLS Postgres 17 with NovaGames `play.sql` (RLS, no DELETE, idempotent writes), a model-vs-model session through the outbox to a sink and to Postgres (matchup, fallbacks, `model_reply` events, contiguous seq) |
| Functional | Hot-seat and vs-Nova games to the end with history, takeback, draws, resignation, promotion, save/resume, an old save migrating and resuming, a newer or damaged save kept aside (byte for byte) with a notice, a capture under Reduce Motion plays with no battle or banner, the VoiceOver sentence for a player row, PGN study mode, engine vs engine, AI narration with fallback, two-controller LAN games (only the host writes), Watch engine vs model with recorded replies, fallback counting, take over against a model |
| Frame / UI state | A Reduce Motion capture resolving with no battle and no scars under the renderer, 32 piece nodes, node reuse, highlights, camera limits, battle start/skip-once/run-to-end under an offscreen renderer, non-blank offscreen frames, 2D/3D and flip state, Watch spectator state (model names, matchup, thinking line, pause) |

## Licences

- **GTNW Chess:** MIT ([LICENSE](LICENSE)).
- **Stockfish 19:** GNU GPL v3. It ships unmodified as a separate executable. The full licence and a written source
  offer are in the app (Settings › About and `Contents/Resources/Stockfish/`). The source is at
  <https://github.com/official-stockfish/Stockfish/tree/sf_19>.
- **Art, animation, sound and characters:** all original to this project and made procedurally at runtime.
