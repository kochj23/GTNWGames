#!/usr/bin/env python3
"""
make_intro.py — renders the GTNW Games opening video: an ORIGINAL homage to the
green-phosphor "LOGON:" terminal of WarGames (1983).

Everything is generated here: picture (numpy/PIL/scipy, macOS system font Menlo),
sound (numpy synthesis: CRT hum/degauss, DTMF, Bell-103-style carriers, line
noise, key clicks, teletype ticks), and the computer voice (macOS `say`,
processed in numpy).  No footage, frames, audio or music from anywhere else.

Usage
  make_intro.py                      # full render: 4K master + 1080p app mp4 + poster + json
  make_intro.py --draft              # quick 540p preview into the scratch dir
  make_intro.py --stills 5,20,40     # PNG stills (1080p) at given seconds
  make_intro.py --audio-only         # just render/measure the soundtrack

Author: Jordan Koch (kochj23)
"""
import argparse, json, math, os, shutil, subprocess, sys, tempfile, wave
from multiprocessing import get_context

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage, signal

FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
APP_DIR = os.path.join(REPO, "GTNWChess", "Resources", "Intro")
MASTER_DIRS = ["/Volumes/Data/xcode/binaries/GTNWGames-media", "/Volumes/NAS/binaries/GTNWGames-media"]
FONT = "/System/Library/Fonts/Menlo.ttc"

FPS = 30
SR = 48000
COLS, ROWS = 58, 26          # terminal grid
LPR = 11                     # scan lines per text row
NLINES = 300                 # visible raster lines on the tube
TOP_LINES = (NLINES - ROWS * LPR) // 2
PHOS = np.array([0.20, 1.00, 0.40], np.float32)   # P1-ish #33FF66

# ----------------------------------------------------------------------------
# Script (dialogue).  Only the iconic short lines + the film's game list are
# quoted; every other line is original.
# ----------------------------------------------------------------------------
FILM_GAMES = [
    ("FALKEN'S MAZE", True), ("BLACK JACK", False), ("GIN RUMMY", False),
    ("HEARTS", False), ("BRIDGE", False), ("CHECKERS", False), ("CHESS", False),
    ("POKER", False), ("FIGHTER COMBAT", True), ("GUERRILLA ENGAGEMENT", True),
    ("DESERT WARFARE", True), ("AIR-TO-GROUND ACTIONS", True),
    ("THEATERWIDE TACTICAL WARFARE", True),
    ("THEATERWIDE BIOTOXIC AND CHEMICAL WARFARE", True),
    ("GLOBAL THERMONUCLEAR WAR", False),
]
MORE_GAMES = ["GO", "BACKGAMMON", "BATTLESHIP", "REVERSI", "HEX", "GOMOKU", "MANCALA",
              "NINE MEN'S MORRIS", "DOTS AND BOXES", "CONNECT FOUR", "CHINESE CHECKERS",
              "GLOBAL CONQUEST", "TIC-TAC-TOE"]
# original exchange (computer, user, computer)
EXCHANGE = [
    ("wopr", ["YOUR LAST SESSION WAS NEVER CLOSED.", "I KEPT THE PIECES WHERE YOU LEFT THEM."]),
    ("user", "WHOSE MOVE IS IT?"),
    ("wopr", ["YOURS. THE CLOCK IS STILL RUNNING."]),
]


class Builder:
    """Builds a time-stamped op list for the terminal + a cue list for audio."""

    def __init__(self, seed=1983):
        self.t = 0.0
        self.ops = []      # (t, kind, arg)
        self.cues = []     # (t, kind, arg)
        self.rng = np.random.default_rng(seed)
        self.marks = {}

    def wait(self, s):
        self.t += s

    def op(self, kind, arg=None):
        self.ops.append((self.t, kind, arg))

    def out(self, text, cps=30.0, newline=True):
        """Computer output at teletype pace, a tick per character."""
        dt = 1.0 / cps
        i = 0
        while i < len(text):
            ch = text[i]
            if ch == " " and i + 1 < len(text) and text[i + 1] == " ":
                # runs of padding spaces: fast tab-like skip
                while i < len(text) and text[i] == " ":
                    self.op("ch", " ")
                    self.t += 0.004
                    i += 1
                self.cues.append((self.t, "tick", 0.5))
                continue
            self.op("ch", ch)
            self.cues.append((self.t, "tick", 0.55 if ch == " " else 1.0))
            self.t += dt
            i += 1
        if newline:
            self.nl(cr=True)

    def nl(self, cr=False):
        self.op("nl")
        if cr:
            self.cues.append((self.t, "cr", 1.0))
            self.t += 0.12

    def type(self, text, typo=None, enter=True):
        """Human typing with jitter. typo=(index, wrong_char) => wrong key, pause, backspace."""
        for i, ch in enumerate(text):
            if typo and i == typo[0]:
                self._key(typo[1])
                self.t += 0.42 + self.rng.uniform(0, 0.12)      # "...wait"
                self.op("bs")
                self.cues.append((self.t, "key", "bs"))
                self.t += 0.24
            self._key(ch)
        if enter:
            self.t += 0.32 + self.rng.uniform(0, 0.1)
            self.cues.append((self.t, "key", "enter"))
            self.nl()
            self.t += 0.10

    def _key(self, ch):
        self.op("ch", ch)
        self.cues.append((self.t, "key", "space" if ch == " " else "key"))
        base = 0.15 if ch != " " else 0.12
        self.t += base + abs(self.rng.normal(0, 0.05))


def build_timeline():
    b = Builder()
    m = b.marks
    m["power_on"] = 0.9
    b.t = 2.5
    m["modem_start"] = b.t
    b.t = 11.2                       # modem audio occupies 2.5..~11
    m["logon"] = b.t
    b.out("LOGON:  ", cps=30, newline=False)
    b.wait(1.5)                      # cursor blinks; Falken thinks
    m["type_joshua"] = b.t
    b.type("JOSHUA", typo=(3, "J"))
    b.wait(0.9)
    b.nl()
    m["greetings"] = b.t
    b.out("GREETINGS PROFESSOR FALKEN.")
    b.nl()
    b.wait(0.7)
    for who, txt in EXCHANGE:
        if who == "wopr":
            for line in txt:
                b.out(line)
            b.nl()
            b.wait(1.1)
        else:
            b.type(txt)
            b.nl()
            b.wait(0.6)
    b.wait(0.6)
    m["type_list"] = b.t
    b.type("LIST GAMES")
    b.wait(0.5)
    b.op("clear")
    b.cues.append((b.t, "cr", 1.3))
    b.wait(0.35)
    m["listGames"] = b.t
    for name, soon in FILM_GAMES:
        b.out(name.ljust(43) + "(COMING SOON)" if soon else name, cps=36)
    b.nl()
    b.out("-" * 40, cps=60)
    b.out("MORE GAMES:", cps=36)
    for r in range(0, len(MORE_GAMES), 3):
        row = "".join(g.ljust(19) for g in MORE_GAMES[r:r + 3]).rstrip()
        b.out(row, cps=36)
    m["listEnd"] = b.t
    b.wait(2.6)
    b.nl()
    m["shallWePlay"] = b.t
    b.out("SHALL WE PLAY A GAME?", cps=24)
    m["shallWePlayEnd"] = b.t
    b.wait(4.2)                      # voice + cursor blinking
    m["fade"] = b.t
    b.wait(1.4)
    b.op("clear")
    m["title"] = b.t
    b.wait(5.0)
    m["power_off"] = b.t
    b.wait(1.4)
    m["duration"] = round(b.t, 3)
    return b


# ----------------------------------------------------------------------------
# Terminal replay
# ----------------------------------------------------------------------------
def state_at(ops, t):
    lines = [[]]
    top = 0
    last = -10.0
    for (ot, kind, arg) in ops:
        if ot > t:
            break
        last = ot
        if kind == "ch":
            lines[-1].append((arg, ot))
        elif kind == "nl":
            lines.append([])
        elif kind == "bs":
            if lines[-1]:
                lines[-1].pop()
        elif kind == "clear":
            lines.append([])
            top = len(lines) - 1
        top = max(top, len(lines) - ROWS)
    return lines[top:top + ROWS], (len(lines) - 1 - top, len(lines[-1])), last


# ----------------------------------------------------------------------------
# Renderer
# ----------------------------------------------------------------------------
def smoothstep(a, b, x):
    x = min(max((x - a) / (b - a), 0.0), 1.0)
    return x * x * (3 - 2 * x)


class Renderer:
    def __init__(self, height):
        self.H = height
        self.W = height * 16 // 9
        self.Hs = int(round(height * 0.80)) // 4 * 4
        self.Ws = int(round(self.Hs * 4 / 3)) // 4 * 4
        self.ox = (self.W - self.Ws) // 2
        self.oy = (self.H - self.Hs) // 2
        b = build_timeline()
        self.ops, self.marks = b.ops, b.marks
        self.dur = self.marks["duration"]
        self.nframes = int(round(self.dur * FPS))
        self._glyphs()
        self._beam_matrix()
        self._barrel()
        self._bezel()

    # --- text ---------------------------------------------------------------
    def _glyphs(self):
        margin_x = self.Ws * 0.075
        self.cw = (self.Ws - 2 * margin_x) / COLS
        self.xs = [int(round(margin_x + c * self.cw)) for c in range(COLS + 1)]
        line_h = self.Hs / NLINES
        cell_h = LPR * line_h
        fs = self.cw / 0.602 * 0.98
        font = ImageFont.truetype(FONT, int(round(fs)), index=1)   # Menlo Bold: chunkier strokes
        gw = int(math.ceil(self.cw)) + 4
        self.gw = gw
        self.atlas = {}
        chars = set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:.,?'-()!/ ")
        for ch in chars:
            im = Image.new("L", (gw * 4, int(round(cell_h * 4))), 0)
            d = ImageDraw.Draw(im)
            f4 = ImageFont.truetype(FONT, int(round(fs * 4)), index=1)
            d.text((8, cell_h * 4 * 0.80), ch, font=f4, fill=255, anchor="ls")
            im = im.resize((gw, LPR), Image.BOX)
            self.atlas[ch] = np.asarray(im, np.float32) / 255.0
        # big title glyph strip
        tf = ImageFont.truetype(FONT, int(round(fs * 4 * 3.6)), index=1)
        txt = "GTNW GAMES"
        bbox = tf.getbbox(txt, anchor="ls")
        tw, th = bbox[2] - bbox[0] + 40, int(cell_h * 4 * 3.6)
        im = Image.new("L", (tw, th), 0)
        ImageDraw.Draw(im).text((20 - bbox[0], th * 0.82), txt, font=tf, fill=255, anchor="ls")
        im = im.resize((tw // 4, int(round(LPR * 3.6))), Image.BOX)
        self.title = np.asarray(im, np.float32) / 255.0

    def compose(self, t, cursor=True):
        S = np.zeros((NLINES, self.Ws), np.float32)
        m = self.marks
        if t < m["power_on"] + 1.2:
            return S
        gain = 1.0 - smoothstep(m["fade"], m["fade"] + 1.3, t)
        if gain > 0:
            vis, (cr, cc), last = state_at(self.ops, t)
            for r, line in enumerate(vis):
                y0 = TOP_LINES + r * LPR
                for c, (ch, born) in enumerate(line[:COLS]):
                    if ch == " ":
                        continue
                    g = self.atlas.get(ch)
                    if g is None:
                        continue
                    age = t - born
                    inten = gain * (0.92 + 0.75 * math.exp(-age / 0.07))
                    x0 = self.xs[c] - 2
                    sl = S[y0:y0 + LPR, x0:x0 + self.gw]
                    np.maximum(sl, g * inten, out=sl)
            # cursor (block)
            idle = t - last
            on = idle < 0.45 or ((idle - 0.45) % 1.0) < 0.55
            if cursor and on and cc < COLS and cr < ROWS and t < m["fade"] + 0.4:
                y0 = TOP_LINES + cr * LPR
                S[y0 + 1:y0 + LPR - 1, self.xs[cc]:self.xs[cc + 1] - 1] = np.maximum(
                    S[y0 + 1:y0 + LPR - 1, self.xs[cc]:self.xs[cc + 1] - 1], 0.85 * gain)
        # title
        tg = smoothstep(m["title"], m["title"] + 1.4, t)
        if tg > 0:
            T = self.title
            th, tw = T.shape
            y0 = (NLINES - th) // 2
            x0 = (self.Ws - tw) // 2
            S[y0:y0 + th, x0:x0 + tw] = np.maximum(S[y0:y0 + th, x0:x0 + tw], T * tg * 1.05)
        return S

    # --- scan lines -----------------------------------------------------------
    def _beam_matrix(self):
        y = (np.arange(self.Hs) + 0.5) / self.Hs * NLINES - 0.5
        n = np.arange(NLINES)
        d = y[:, None] - n[None, :]
        sigma = 0.34
        M = np.exp(-0.5 * (d / sigma) ** 2)
        M /= M.sum(axis=0, keepdims=True)          # energy per line preserved
        M *= self.Hs / NLINES
        M[np.abs(d) > 2.5] = 0
        self.M = M.astype(np.float32)

    # --- geometry -------------------------------------------------------------
    def _barrel(self):
        Hs, Ws = self.Hs, self.Ws
        v, u = np.mgrid[0:Hs, 0:Ws].astype(np.float32)
        u = (u + 0.5) / Ws * 2 - 1
        v = (v + 0.5) / Hs * 2 - 1
        r2 = (u * 1.0) ** 2 + (v * 0.75 * 4 / 3) ** 2 * 0.75
        k = 0.055
        su, sv = u * (1 + k * r2), v * (1 + k * r2 * 1.05)
        self.sx = ((su + 1) / 2 * Ws - 0.5).astype(np.float32)
        self.sy = ((sv + 1) / 2 * Hs - 0.5).astype(np.float32)
        # rounded-rect tube mask (in source coords) + vignette
        def rrect(x, y, rx, ry, rad):
            qx = np.abs(x) - rx + rad
            qy = np.abs(y) - ry + rad
            return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - rad
        sd = rrect(su, sv, 1.0, 1.0, 0.12)
        edge = 3.0 / Hs * 2
        mask = np.clip(-sd / edge, 0, 1)
        vig = np.clip(1 - 0.30 * (su ** 2 + sv ** 2) ** 1.4, 0, 1)
        self.gmask = (mask * vig).astype(np.float32)
        # glass reflection (static, subtle)
        refl = np.exp(-(((u + 0.45) / 0.55) ** 2 + ((v + 0.55) / 0.30) ** 2)) * 0.020
        self.refl = (refl * mask).astype(np.float32)
        self.tube = mask.astype(np.float32)

    def _bezel(self):
        H, W = self.H, self.W
        yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
        cx, cy = W / 2, H / 2
        def sd_rr(px, py, hw, hh, rad):
            qx = np.abs(px - cx) - hw + rad
            qy = np.abs(py - cy) - hh + rad
            return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - rad
        hw, hh = self.Ws / 2, self.Hs / 2
        s = H / 1080.0
        outer = sd_rr(xx, yy, hw + 92 * s, hh + 70 * s, 70 * s)
        inner = sd_rr(xx, yy, hw + 22 * s, hh + 20 * s, 48 * s)
        room = 0.010 + 0.012 * np.exp(-(((xx - cx) / (W * 0.55)) ** 2 + ((yy - cy) / (H * 0.6)) ** 2))
        img = np.repeat(room[..., None], 3, axis=2) * np.array([0.9, 1.0, 0.95], np.float32)
        plastic = np.clip(-outer / (2.5 * s), 0, 1)
        grad = 0.060 + 0.022 * (1 - yy / H)
        pl = np.stack([grad * 1.00, grad * 0.98, grad * 0.94], -1)
        # soft top-edge highlight on the bezel rim
        rim = np.exp(-((outer + 6 * s) / (5 * s)) ** 2) * 0.03 * (1 - yy / H)
        pl += rim[..., None]
        img = img * (1 - plastic[..., None]) + pl * plastic[..., None]
        # recessed bevel from inner opening to tube
        bev = np.clip(-inner / (2.0 * s), 0, 1)
        shade = 0.018 + 0.020 * ((yy - cy) / hh).clip(-1, 1) * 0.5 + 0.012
        img = img * (1 - bev[..., None]) + np.stack([shade, shade, shade * 0.97], -1) * bev[..., None]
        # spill mask: bevel lit by tube glow
        dist = np.clip(-inner, 0, None)
        self.spill = (bev * np.exp(-dist / (60 * s)) * 0.35).astype(np.float32)
        self.bezel = np.clip(img, 0, 1).astype(np.float32)
        # outer drop shadow inside room
        self.bezel *= (1 - 0.6 * np.exp(-np.clip(outer, 0, None) / (40 * s)) * (outer > 0))[..., None]

    # --- frame ----------------------------------------------------------------
    def frame(self, i, t=None):
        t = i / FPS if t is None else t
        m = self.marks
        # phosphor persistence: max over decayed history
        S = self.compose(t)
        if t > m["power_on"] + 1.2:
            for k in range(1, 6):
                Sk = self.compose(t - k / FPS, cursor=False) * (0.52 ** k)
                np.maximum(S, Sk, out=S)
        core = self.M @ S                            # Hs x Ws, with scan lines
        # power-on raster (white line -> raster -> bloom)
        p = t - m["power_on"]
        Hs, Ws = self.Hs, self.Ws
        floor = 0.0
        if p >= 0:
            floor = 0.028
            yy = np.abs(np.linspace(-1, 1, Hs, dtype=np.float32))[:, None]
            xx = np.abs(np.linspace(-1, 1, Ws, dtype=np.float32))[None, :]
            if p < 1.6:
                wx = min(1.0, 0.02 + p / 0.12)
                wy = 0.012 if p < 0.12 else min(1.0, 0.012 + (p - 0.12) / 0.22)
                a = (3.0 if p < 0.12 else 2.2 * math.exp(-(p - 0.12) / 0.38) + 0.03)
                ry = np.clip((wy - yy) / 0.01 + 0.5, 0, 1)
                rx = np.clip((wx - xx) / 0.02 + 0.5, 0, 1)
                core = core + (self.M @ np.ones((NLINES, 1), np.float32)) * 0 + (ry * rx * a).astype(np.float32)
                floor *= smoothstep(0.1, 0.5, p)
        # power-off collapse
        q = t - m["power_off"]
        if q >= 0:
            sy = max(1.0 - q / 0.30, 0.006)
            sx = 1.0 if q < 0.30 else max(1.0 - (q - 0.30) / 0.25, 0.004)
            ys = ((np.arange(Hs) - Hs / 2) / sy + Hs / 2).astype(np.int32)
            xs = ((np.arange(Ws) - Ws / 2) / sx + Ws / 2).astype(np.int32)
            okY = (ys >= 0) & (ys < Hs)
            okX = (xs >= 0) & (xs < Ws)
            c2 = np.zeros_like(core)
            c2[np.ix_(okY, okX)] = core[np.ix_(ys[okY], xs[okX])]
            yy = np.abs(np.linspace(-1, 1, Hs, dtype=np.float32))[:, None]
            xx = np.abs(np.linspace(-1, 1, Ws, dtype=np.float32))[None, :]
            line = np.clip((sy - yy) / 0.008 + 0.5, 0, 1) * np.clip((sx - xx) / 0.01 + 0.5, 0, 1)
            boost = 2.8 * smoothstep(0.25, 0.02, sy)
            core = c2 * min(1 / sy, 2.5) + line * boost
            core *= math.exp(-max(q - 0.55, 0) / 0.18)
            floor = 0.028 * max(0.0, 1 - q / 0.3)
        # glow / bloom (computed at reduced resolution)
        f = max(1, Hs // 270)
        small = core[: Hs // f * f, : Ws // f * f].reshape(Hs // f, f, Ws // f, f).mean(axis=(1, 3))
        g1 = ndimage.gaussian_filter(small, 1.6)
        g2 = ndimage.gaussian_filter(small, 7.0)
        glow = 0.55 * g1 + 0.45 * g2
        glow = ndimage.zoom(glow, f, order=1)
        gfull = np.zeros_like(core)
        gfull[: glow.shape[0], : glow.shape[1]] = glow[:Hs, :Ws]
        rng = np.random.default_rng(i + 7)
        flick = 1.0 + 0.018 * math.sin(t * 2 * math.pi * 7.3) + rng.normal(0, 0.008)
        # slow rolling hum bar
        bar = 1.0 + 0.025 * np.exp(-(((np.arange(Hs) / Hs - ((t * 0.11) % 1.3 - 0.15)) / 0.08) ** 2))[:, None]
        Y = (core * 0.95 + gfull * 1.10 + floor) * flick * bar
        # barrel distortion (bilinear)
        Yd = ndimage.map_coordinates(Y, [self.sy, self.sx], order=1, mode="constant", cval=0.0).astype(np.float32)
        Yd *= self.gmask
        # colourise
        tone = 1.0 - np.exp(-1.5 * Yd)
        hot = np.clip((Yd - 1.0) * 0.35, 0, 0.6)
        rgb = tone[..., None] * PHOS + hot[..., None] * np.array([0.75, 0.25, 0.6], np.float32)
        rgb += (self.refl * (0.3 + 0.7 * min(1.0, p if p > 0 else 0)))[..., None]
        rgb += (self.tube * 0.006)[..., None] * np.array([0.6, 1.0, 0.8], np.float32)
        out = self.bezel.copy()
        roomfade = smoothstep(0.0, 0.8, t) * (1 - smoothstep(m["power_off"] + 0.6, m["duration"] - 0.1, t))
        out *= roomfade
        mean_lum = float(Yd.mean())
        out += self.spill[..., None] * (mean_lum * 1.4) * PHOS
        out[self.oy:self.oy + Hs, self.ox:self.ox + Ws] = (
            out[self.oy:self.oy + Hs, self.ox:self.ox + Ws] * (1 - self.tube[..., None]) + rgb * (0.35 + 0.65 * roomfade if t < 1 else 1.0))
        out = np.clip(out, 0, 1)
        # gentle dither against banding in near-black
        out += rng.uniform(-0.5, 0.5, size=(self.H, 1, 1)).astype(np.float32) / 255.0 * 0
        return (out * 255.0 + 0.5).astype(np.uint8)


_R = None


def _init(h):
    global _R
    os.environ["OMP_NUM_THREADS"] = "1"
    _R = Renderer(h)


def _render(i):
    return _R.frame(i).tobytes()


# ----------------------------------------------------------------------------
# Audio
# ----------------------------------------------------------------------------
def _bp(x, lo, hi, order=4):
    sos = signal.butter(order, [lo, hi], btype="band", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def _lp(x, f, order=4):
    return signal.sosfilt(signal.butter(order, f, btype="low", fs=SR, output="sos"), x)


def _hp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, f, btype="high", fs=SR, output="sos"), x)


def _room_ir(length=0.45, seed=3, decay=0.12):
    rng = np.random.default_rng(seed)
    n = int(length * SR)
    t = np.arange(n) / SR
    ir = rng.normal(0, 1, n) * np.exp(-t / decay)
    ir = _lp(ir, 5000)
    ir[: int(0.012 * SR)] = 0
    return ir / np.sqrt((ir ** 2).sum())


def _add(buf, t, x, gain=1.0):
    s = int(t * SR)
    if s >= len(buf):
        return
    e = min(len(buf), s + len(x))
    buf[s:e] += x[: e - s] * gain


def synth_audio(b, voice_wav):
    m = b.marks
    dur = m["duration"]
    n = int(dur * SR) + SR
    rng = np.random.default_rng(42)
    tt = np.arange(n) / SR
    dry = np.zeros(n)
    phone = np.zeros(n)          # through-the-coupler sounds (band-limited later)

    def env(a, d, length):
        k = int(length * SR)
        x = np.arange(k) / SR
        return np.minimum(1, x / max(a, 1e-4)) * np.exp(-x / d)

    def tone(freqs, length, amp=0.3):
        k = int(length * SR)
        x = np.arange(k) / SR
        y = sum(np.sin(2 * np.pi * f * x) for f in freqs) / len(freqs)
        ramp = np.minimum(1, np.minimum(x, x[::-1]) / 0.006)
        return y * ramp * amp

    # --- room hum + CRT (whole piece, after power on)
    on = (tt >= m["power_on"]) & (tt < m["power_off"] + 0.4)
    hum = (0.5 * np.sin(2 * np.pi * 60 * tt) + 0.3 * np.sin(2 * np.pi * 120 * tt) + 0.15 * np.sin(2 * np.pi * 180 * tt))
    hiss = _bp(rng.normal(0, 1, n), 800, 9000) * 0.25
    amb = (hum * 0.010 + hiss * 0.004) * on
    amb = signal.sosfilt(signal.butter(1, 30, "high", fs=SR, output="sos"), amb)
    dry += amb
    # power switch thunk + degauss buzz
    k = int(0.06 * SR)
    thunk = np.sin(2 * np.pi * 90 * np.arange(k) / SR) * np.exp(-np.arange(k) / SR / 0.015)
    click = _bp(rng.normal(0, 1, int(0.01 * SR)), 1500, 6000) * np.exp(-np.arange(int(0.01 * SR)) / SR / 0.002)
    _add(dry, m["power_on"] - 0.02, thunk, 0.35)
    _add(dry, m["power_on"] - 0.02, click, 0.25)
    L = 1.3
    x = np.arange(int(L * SR)) / SR
    deg = np.tanh(3 * np.sin(2 * np.pi * 60 * x)) + 0.4 * np.sin(2 * np.pi * 120 * x + 0.5)
    deg = _lp(deg, 1800) * np.exp(-x / 0.35) * np.minimum(1, x / 0.02)
    _add(dry, m["power_on"], deg, 0.20)
    # power-on high whine sweep (faint)
    x = np.arange(int(1.8 * SR)) / SR
    wh = np.sin(2 * np.pi * (9000 * x + 1500 * x * x)) * np.exp(-x / 0.6) * np.minimum(1, x / 0.3)
    _add(dry, m["power_on"] + 0.1, wh, 0.004)

    # --- modem / acoustic coupler
    t0 = m["modem_start"]
    offhook = _bp(rng.normal(0, 1, int(0.03 * SR)), 300, 3000) * env(0.001, 0.006, 0.03)
    _add(phone, t0, offhook, 0.6)
    _add(phone, t0 + 0.15, tone([350, 440], 1.15, 0.35))
    digits = "8185550142"
    dtmf = {"1": (697, 1209), "2": (697, 1336), "3": (697, 1477), "4": (770, 1209), "5": (770, 1336),
            "6": (770, 1477), "7": (852, 1209), "8": (852, 1336), "9": (852, 1477), "0": (941, 1336)}
    td = t0 + 1.45
    for d in digits:
        _add(phone, td, tone(dtmf[d], 0.085, 0.42))
        td += 0.145
    td += 0.55
    _add(phone, td, tone([440, 480], 1.25, 0.28))            # one ringback
    td += 1.25 + 0.45
    # answer modem: 2225 Hz mark, then originate 1270 joins, then data
    ans = tone([2225], 3.2, 0.32)
    x = np.arange(len(ans)) / SR
    ans *= np.where(x > 2.7, np.exp(-(x - 2.7) / 0.25), 1.0)
    _add(phone, td, ans)
    td2 = td + 1.15
    org = tone([1270], 2.05, 0.26)
    x = np.arange(len(org)) / SR
    org *= np.where(x > 1.6, np.exp(-(x - 1.6) / 0.25), 1.0)
    _add(phone, td2, org)
    # FSK data chatter at 300 baud on both carriers
    td3 = td + 1.6
    nb = int(1.1 * 300)
    bits = rng.integers(0, 2, nb)
    spb = SR // 300
    f_inst = np.repeat(np.where(bits, 1070, 1270), spb).astype(float)
    ph = np.cumsum(2 * np.pi * f_inst / SR)
    fsk = np.sin(ph) * np.minimum(1, np.arange(len(ph)) / (0.02 * SR))
    fsk *= np.exp(-np.maximum(np.arange(len(ph)) / SR - 0.8, 0) / 0.2)
    _add(phone, td3, fsk, 0.22)
    bits = rng.integers(0, 2, nb)
    f_inst = np.repeat(np.where(bits, 2025, 2225), spb).astype(float)
    fsk2 = np.sin(np.cumsum(2 * np.pi * f_inst / SR)) * np.exp(-np.maximum(np.arange(len(f_inst)) / SR - 0.8, 0) / 0.2)
    _add(phone, td3 + 0.05, fsk2, 0.18)
    # line-noise bursts (crackle/hiss) across the handshake
    for bt, bl in [(td + 0.55, 0.12), (td + 1.35, 0.20), (td3 + 0.35, 0.10), (td3 + 0.8, 0.28)]:
        nz = rng.normal(0, 1, int(bl * SR))
        nz *= np.minimum(1, np.minimum(np.arange(len(nz)), np.arange(len(nz))[::-1]) / (0.01 * SR))
        _add(phone, bt, nz, 0.20)
    m["modem_connect"] = td3 + 1.0
    # coupler path: telephone band, a touch of saturation, a small speaker
    phone = _bp(phone, 300, 3400, order=3)
    phone = np.tanh(phone * 1.6) / 1.6
    phone = _bp(phone, 350, 3600, order=2)
    dry += phone * 0.14

    # --- key clicks + teletype ticks
    def keyclick(kind):
        L = int(0.09 * SR)
        x = np.arange(L) / SR
        pitch = rng.uniform(0.9, 1.12)
        n1 = _bp(rng.normal(0, 1, L), 1800 * pitch, 6500) * np.exp(-x / 0.0035)
        th = np.sin(2 * np.pi * 210 * pitch * x) * np.exp(-x / 0.018) * 0.55
        rs = np.sin(2 * np.pi * 1350 * pitch * x) * np.exp(-x / 0.012) * 0.25
        y = n1 * 0.9 + th + rs
        if kind in ("enter", "space"):
            y = y * 1.15 + np.sin(2 * np.pi * 140 * x) * np.exp(-x / 0.03) * 0.5
        rel = int(rng.uniform(0.07, 0.085) * SR)
        out = np.zeros(int(0.2 * SR))
        out[:L] += y
        out[rel:rel + L] += y * 0.35
        return out

    def tick(level):
        L = int(0.03 * SR)
        x = np.arange(L) / SR
        y = _bp(rng.normal(0, 1, L), 2500, 9000) * np.exp(-x / 0.0015) * 0.8
        y += np.sin(2 * np.pi * rng.uniform(1700, 1900) * x) * np.exp(-x / 0.006) * 0.35
        y += np.sin(2 * np.pi * 480 * x) * np.exp(-x / 0.008) * 0.25
        return y * level

    for (t, kind, arg) in b.cues:
        if kind == "key":
            _add(dry, t, keyclick(arg), 0.42 if arg != "bs" else 0.38)
        elif kind == "tick":
            _add(dry, t, tick(arg), 0.13)
        elif kind == "cr":
            L = int(0.08 * SR)
            x = np.arange(L) / SR
            y = np.sin(2 * np.pi * 300 * x) * np.exp(-x / 0.02) + _bp(rng.normal(0, 1, L), 1500, 5000) * np.exp(-x / 0.004)
            _add(dry, t, y, 0.10 * arg)

    # --- computer voice
    v = voice_wav
    _add(dry, m["shallWePlay"] + 0.25, v, 1.0)
    m["voice_start"] = m["shallWePlay"] + 0.25
    m["voice_len"] = len(v) / SR

    # --- title drone swell (original synth pad) + power-off zap
    tl = m["power_off"] - m["title"] + 0.9
    x = np.arange(int(tl * SR)) / SR
    pad = sum(np.sin(2 * np.pi * f * x + p) * a for f, p, a in
              [(55.0, 0, 0.5), (55.3, 1, 0.4), (82.4, 2, 0.3), (110.2, 0.5, 0.18), (164.8, 1.4, 0.08)])
    pad = _lp(pad, 900) * np.minimum(1, x / 1.6) * np.minimum(1, (x[::-1]) / 0.8)
    _add(dry, m["title"] - 0.2, pad, 0.10)
    x = np.arange(int(0.6 * SR)) / SR
    zap = np.sin(2 * np.pi * np.cumsum(2200 * np.exp(-x / 0.08) + 40) / SR) * np.exp(-x / 0.18)
    _add(dry, m["power_off"], zap, 0.06)
    _add(dry, m["power_off"], thunk, 0.25)

    # light room on everything
    ir = _room_ir()
    wet = signal.fftconvolve(dry, ir)[: len(dry)]
    mix = dry + wet * 0.10
    mix = mix[: int(dur * SR)]
    fade = np.minimum(1, (len(mix) - np.arange(len(mix))) / (0.3 * SR))
    return mix * fade


def make_voice(tmp):
    aiff = os.path.join(tmp, "voice.aiff")
    wav = os.path.join(tmp, "voice.wav")
    subprocess.run(["say", "-v", "Fred", "-r", "128", "-o", aiff, "Shall we play a game?"], check=True)
    subprocess.run([FFMPEG, "-y", "-loglevel", "error", "-i", aiff, "-ar", str(SR), "-ac", "1", wav], check=True)
    v = read_wav(wav)
    x = np.arange(len(v)) / SR
    v = _hp(v, 180, 3)
    v = _lp(v, 3800, 6)
    # ring-mod / AM buzz
    v = v * (0.72 + 0.28 * np.sin(2 * np.pi * 62 * x)) + 0.12 * v * np.sin(2 * np.pi * 410 * x)
    # bitcrush: sample-and-hold at 11.025 kHz + 6-bit quantise (mixed)
    hold = np.repeat(v[:: SR // 11025 if SR // 11025 else 1], SR // 11025)[: len(v)]
    hold = np.pad(hold, (0, len(v) - len(hold)))
    q = np.round(hold / (np.abs(hold).max() + 1e-9) * 32) / 32 * (np.abs(hold).max())
    v = 0.65 * v + 0.35 * q
    v = _lp(v, 4200, 4)
    v = np.concatenate([v, np.zeros(int(0.8 * SR))])
    ir = _room_ir(0.6, seed=11, decay=0.16)
    v = v + signal.fftconvolve(v, ir)[: len(v)] * 0.22
    return v / (np.abs(v).max() + 1e-9) * 0.55


def read_wav(p):
    with wave.open(p) as w:
        a = np.frombuffer(w.readframes(w.getnframes()), np.int16).astype(np.float64) / 32768
        if w.getnchannels() == 2:
            a = a.reshape(-1, 2).mean(1)
    return a


def write_wav(p, x):
    x = np.clip(x, -1, 1)
    st = np.stack([x, x], 1)
    with wave.open(p, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((st * 32767).astype(np.int16).tobytes())


def loudness(p):
    r = subprocess.run([FFMPEG, "-nostats", "-i", p, "-af", "ebur128=peak=true", "-f", "null", "-"],
                       capture_output=True, text=True)
    txt = r.stderr[r.stderr.rfind("Summary:"):]
    I = float(txt.split("I:")[1].split("LUFS")[0])
    tp = float(txt.split("Peak:")[1].split("dBFS")[0])
    lra = float(txt.split("LRA:")[1].split("LU")[0])
    return I, tp, lra


def build_audio(tmp, b, target=-16.0):
    v = make_voice(tmp)
    mix = synth_audio(b, v)
    raw = os.path.join(tmp, "mix_raw.wav")
    mix = mix / (np.abs(mix).max() + 1e-9) * 0.5
    write_wav(raw, mix)
    I, tp, _ = loudness(raw)
    out = os.path.join(tmp, "mix.wav")
    g = target - I
    subprocess.run([FFMPEG, "-y", "-loglevel", "error", "-i", raw, "-af",
                    f"volume={g:.2f}dB,alimiter=limit=0.79:attack=2:release=40:level=false",
                    "-ar", str(SR), out], check=True)
    for _ in range(2):   # limiter shaves a little; correct the gain once or twice
        I2, tp2, lra = loudness(out)
        if abs(I2 - target) < 0.3:
            break
        g += target - I2
        subprocess.run([FFMPEG, "-y", "-loglevel", "error", "-i", raw, "-af",
                        f"volume={g:.2f}dB,alimiter=limit=0.79:attack=2:release=40:level=false",
                        "-ar", str(SR), out], check=True)
    return out, loudness(out)


# ----------------------------------------------------------------------------
# Video
# ----------------------------------------------------------------------------
def encode(height, outputs, audio, procs, limit_frames=None):
    """outputs: list of (path, ffmpeg_video_args, vf_or_None)."""
    R = Renderer(height)
    n = R.nframes if limit_frames is None else min(limit_frames, R.nframes)
    encs = []
    for path, vargs, vf in outputs:
        cmd = [FFMPEG, "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
               "-s", f"{R.W}x{R.H}", "-r", str(FPS), "-i", "-", "-i", audio]
        if vf:
            cmd += ["-vf", vf]
        cmd += vargs + ["-map", "0:v", "-map", "1:a", "-shortest", "-movflags", "+faststart", path]
        encs.append(subprocess.Popen(cmd, stdin=subprocess.PIPE))
    ctx = get_context("spawn")
    with ctx.Pool(procs, initializer=_init, initargs=(height,)) as pool:
        for k, fr in enumerate(pool.imap(_render, range(n), chunksize=2)):
            for e in encs:
                e.stdin.write(fr)
            if k % 150 == 0:
                print(f"  frame {k}/{n}", flush=True)
    for e in encs:
        e.stdin.close()
        e.wait()
    return R


def stills(height, times, outdir):
    R = Renderer(height)
    paths = []
    for t in times:
        img = R.frame(int(t * FPS), t=t)
        p = os.path.join(outdir, f"still_{t:06.2f}.png")
        Image.fromarray(img).save(p)
        paths.append(p)
    return paths


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--draft", action="store_true", help="540p preview to --scratch")
    ap.add_argument("--stills", help="comma separated seconds; 1080p PNGs to --scratch")
    ap.add_argument("--audio-only", action="store_true")
    ap.add_argument("--height", type=int, default=2160, help="master height (default 4K)")
    ap.add_argument("--scratch", default=os.path.join(tempfile.gettempdir(), "gtnw-intro"))
    ap.add_argument("--procs", type=int, default=max(1, (os.cpu_count() or 4) - 4))
    a = ap.parse_args()
    os.makedirs(a.scratch, exist_ok=True)
    b = build_timeline()

    if a.stills:
        for p in stills(1080, [float(x) for x in a.stills.split(",")], a.scratch):
            print(p)
        return

    audio, (I, tp, lra) = build_audio(a.scratch, b)
    print(f"audio: {audio}  I={I} LUFS  TP={tp} dBFS  LRA={lra}")
    if a.audio_only:
        return

    if a.draft:
        out = os.path.join(a.scratch, "draft_540.mp4")
        encode(540, [(out, ["-c:v", "libx264", "-preset", "veryfast", "-crf", "22", "-pix_fmt", "yuv420p",
                            "-c:a", "aac", "-b:a", "160k"], None)], audio, a.procs)
        print(out)
        return

    os.makedirs(APP_DIR, exist_ok=True)
    os.makedirs(MASTER_DIRS[0], exist_ok=True)
    master = os.path.join(MASTER_DIRS[0], "wopr-intro-4k.mp4")
    app = os.path.join(APP_DIR, "wopr-intro.mp4")
    outs = [
        (master, ["-c:v", "libx264", "-preset", "slow", "-crf", "15", "-pix_fmt", "yuv420p",
                  "-profile:v", "high", "-level", "5.1", "-tag:v", "avc1",
                  "-c:a", "aac", "-b:a", "320k", "-ar", "48000"], None),
        (app, ["-c:v", "libx264", "-preset", "slow", "-crf", "21", "-maxrate", "3000k", "-bufsize", "6000k",
               "-pix_fmt", "yuv420p", "-profile:v", "high", "-tag:v", "avc1",
               "-c:a", "aac", "-b:a", "160k", "-ar", "48000"], "scale=1920:1080:flags=lanczos"),
    ]
    R = encode(a.height, outs, audio, a.procs)
    # poster: the "SHALL WE PLAY A GAME?" frame (1080p, cursor on)
    R1 = Renderer(1080)
    mk = R1.marks
    tpost = mk["shallWePlayEnd"] + 0.20
    Image.fromarray(R1.frame(int(tpost * FPS), t=tpost)).save(os.path.join(APP_DIR, "wopr-intro-poster.png"))
    timing = {
        "duration": round(mk["duration"], 2),
        "logon": round(mk["logon"], 2),
        "greetings": round(mk["greetings"], 2),
        "listGamesTyped": round(mk["type_list"], 2),
        "listGames": round(mk["listGames"], 2),
        "listComplete": round(mk["listEnd"], 2),
        "shallWePlay": round(mk["shallWePlay"], 2),
        "title": round(mk["title"], 2),
    }
    with open(os.path.join(APP_DIR, "wopr-intro.json"), "w") as f:
        json.dump(timing, f, indent=2)
    if os.path.isdir("/Volumes/NAS/binaries"):
        os.makedirs(MASTER_DIRS[1], exist_ok=True)
        shutil.copy2(master, os.path.join(MASTER_DIRS[1], "wopr-intro-4k.mp4"))
    print(json.dumps(timing))
    print(f"loudness: I={I} LUFS TP={tp} dBTP LRA={lra}")


if __name__ == "__main__":
    main()
