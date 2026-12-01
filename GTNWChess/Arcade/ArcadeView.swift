//
//  ArcadeView.swift
//  GTNW Chess — the Board Games window, GTNW command-centre style: setup panel | board + DEFCON header | Nova ticker.
//

import SwiftUI

struct ArcadeView: View {
    @ObservedObject var c: ArcadeController
    @State private var kind: BoardGameKind = .checkers
    @State private var players = 2
    @State private var seats: [SeatControl] = ArcadeController.defaultSeats(players: 2)
    @State private var joinCode = ""
    @State private var joinAddress = ""
    @State private var lanError: String?

    var body: some View {
        HStack(spacing: 12) {
            setupPanel.frame(width: 260)
            VStack(spacing: 10) {
                header
                ArcadeBoardView(controller: c)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(ArcadeTheme.accent.opacity(0.35), lineWidth: 1))
                controls
            }
            feedPanel.frame(width: 300)
        }
        .padding(12)
        .background(ArcadeTheme.background.ignoresSafeArea())
        .overlay(ScanlineOverlay().opacity(0.25).ignoresSafeArea())
        .foregroundStyle(ArcadeTheme.text)
        .font(ArcadeTheme.body())
        .navigationTitle(ArcadeTheme.windowTitle)
        .preferredColorScheme(.dark)
        .onAppear {
            if c.feed.isEmpty { c.newGame(kind, players: players, seats: seats) }
            // QA / screenshots: `--arcade-watch` seats AI on every side so the table plays itself.
            if CommandLine.arguments.contains("--arcade-watch") {
                c.newGame(c.kind, players: c.players, seats: Array(repeating: .ai(level: 1), count: c.players))
            }
            kind = c.kind; players = c.players; seats = c.seats.map { $0 == .remote ? .human : $0 }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            Text(c.kind.title.uppercased()).font(ArcadeTheme.title(20)).foregroundStyle(ArcadeTheme.header)
                .neonGlow(ArcadeTheme.header, radius: 3)
            DefconChip(level: c.defcon)
            Spacer()
            Text(c.statusLine).font(ArcadeTheme.mono(13, .bold)).lineLimit(1)
                .accessibilityAddTraits(.updatesFrequently)
            if c.thinking { ProgressView().controlSize(.small).tint(ArcadeTheme.accent) }
        }
        .gtnwPanel()
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button("Undo") { c.undo() }.disabled(!c.canUndo).keyboardShortcut("z")
            Button("Ask Nova") { c.askNova() }.disabled(c.novaBusy)
            ForEach(c.actions, id: \.index) { a in
                Button(a.text) { c.playListed(a.index) }.buttonStyle(GTNWButtonStyle(color: ArcadeTheme.header, prominent: true))
            }
            Toggle("COMMENTARY", isOn: $c.commentaryOn).toggleStyle(.switch).font(ArcadeTheme.mono(11))
            Spacer()
            ForEach(0..<c.players, id: \.self) { p in
                HStack(spacing: 4) {
                    Circle().fill(Color(nsColor: ArcadeTheme.seatColor(p))).frame(width: 9, height: 9)
                    Text(c.players > 2 ? "\(c.game.score(of: p))" : "\(c.seatNames[p]) \(c.game.score(of: p))").font(ArcadeTheme.mono(11, p == c.game.current ? .bold : .regular))
                        .foregroundStyle(p == c.game.current ? Color(nsColor: ArcadeTheme.seatColor(p)) : ArcadeTheme.dim)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(c.seatNames[p]), \(c.kind.scoreNoun) \(c.game.score(of: p))")
            }
        }
        .buttonStyle(GTNWButtonStyle())
        .gtnwPanel()
    }

    // MARK: Setup

    private var setupPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(ArcadeTheme.greeting).font(ArcadeTheme.mono(13, .bold)).foregroundStyle(ArcadeTheme.header)
                section("GAME") {
                    Picker("Game", selection: $kind) { ForEach(BoardGameKind.allCases) { Text($0.title.uppercased()).tag($0) } }
                        .labelsHidden()
                        .onChange(of: kind) { _, k in
                            if !k.playerOptions.contains(players) { players = 2 }
                            seats = ArcadeController.defaultSeats(players: players)
                        }
                    Text(kind.blurb).font(ArcadeTheme.body(11)).foregroundStyle(ArcadeTheme.dim).fixedSize(horizontal: false, vertical: true)
                }
                if kind.playerOptions.count > 1 {
                    section("FORCES") {
                        Picker("Players", selection: $players) { ForEach(kind.playerOptions, id: \.self) { Text("\($0)").tag($0) } }
                            .pickerStyle(.segmented).labelsHidden()
                            .onChange(of: players) { _, n in seats = ArcadeController.defaultSeats(players: n) }
                    }
                }
                section("COMMAND") {
                    ForEach(seats.indices, id: \.self) { i in
                        HStack {
                            Circle().fill(Color(nsColor: ArcadeTheme.seatColor(i))).frame(width: 10, height: 10)
                            Text(ArcadeTheme.seatNames(seats.count)[i]).font(ArcadeTheme.mono(11, .bold)).frame(width: 100, alignment: .leading)
                            Picker(ArcadeTheme.seatNames(seats.count)[i], selection: $seats[i]) {
                                Text("HUMAN").tag(SeatControl.human)
                                ForEach(0..<4) { l in Text("AI · \(SeatControl.levelNames[l].uppercased())").tag(SeatControl.ai(level: l)) }
                            }
                            .labelsHidden()
                        }
                    }
                }
                Button("New Game") { c.newGame(kind, players: players, seats: seats) }
                    .buttonStyle(GTNWButtonStyle(prominent: true))
                    .keyboardShortcut(.return, modifiers: [.command])
                lanSection
            }
            .padding(2)
        }
        .gtnwPanel()
    }

    private var lanSection: some View {
        section("LAN LINK (2 PLAYERS)") {
            if let code = c.lanCode {
                Text("PAIRING CODE \(code)").font(ArcadeTheme.mono(15, .bold)).foregroundStyle(ArcadeTheme.header).textSelection(.enabled)
            }
            if let s = c.lanStatus { Text(s.uppercased()).font(ArcadeTheme.mono(10)).foregroundStyle(ArcadeTheme.dim) }
            HStack {
                Button("Host") {
                    do { try c.hostLAN(kind: kind); lanError = nil } catch { lanError = error.localizedDescription }
                }
                Button("End") { c.endLAN() }.disabled(c.lanStatus == nil)
            }
            FoundHosts(lan: c.lan, enabled: LANSecurity.isValidCode(joinCode)) { join($0) }
            TextField("6-digit code", text: $joinCode).textFieldStyle(.roundedBorder).font(ArcadeTheme.mono(12))
            TextField("or host:port", text: $joinAddress).textFieldStyle(.roundedBorder).font(ArcadeTheme.mono(12))
            Button("Join address") { join(nil) }.disabled(!LANSecurity.isValidCode(joinCode) || joinAddress.isEmpty)
            if let e = lanError { Text(e.uppercased()).font(ArcadeTheme.mono(10)).foregroundStyle(ArcadeTheme.alert) }
        }
        .buttonStyle(GTNWButtonStyle())
        .onAppear { c.lan.browse() }
    }

    private func join(_ f: LANSession.Found?) {
        do { try c.joinLAN(f, address: f == nil ? joinAddress : nil, code: joinCode); lanError = nil } catch { lanError = error.localizedDescription }
    }

    // MARK: Feed (Nova ticker + move log) and the accessible move list

    private var feedPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("NOVA SAYS").font(ArcadeTheme.mono(12, .bold)).foregroundStyle(ArcadeTheme.header)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(c.feed) { item in feedRow(item).id(item.id) }
                    }
                }
                .onChange(of: c.feed.count) { _, _ in if let last = c.feed.last { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
            Divider().overlay(ArcadeTheme.accent.opacity(0.35))
            Text("MOVES").font(ArcadeTheme.mono(12, .bold)).foregroundStyle(ArcadeTheme.header)
            List {
                if c.canHumanMove {
                    ForEach(Array(c.shapes.enumerated()), id: \.offset) { i, s in
                        Button(s.text) { c.playListed(i) }.buttonStyle(.plain).font(ArcadeTheme.mono(11))
                            .accessibilityLabel("Play \(s.text)\(s.isCapture ? ", capture" : "")")
                    }
                } else {
                    Text(c.game.isOver ? "GAME OVER" : "STANDBY").font(ArcadeTheme.mono(11)).foregroundStyle(ArcadeTheme.dim)
                }
            }
            .scrollContentBackground(.hidden)
            .frame(maxHeight: 200)
        }
        .gtnwPanel()
    }

    @ViewBuilder private func feedRow(_ item: ArcadeFeedItem) -> some View {
        switch item.kind {
        case .nova:
            Text("NOVA: \(item.text)").font(ArcadeTheme.mono(12)).foregroundStyle(ArcadeTheme.text).fixedSize(horizontal: false, vertical: true)
        case .move:
            Text(item.text).font(ArcadeTheme.mono(11)).foregroundStyle(ArcadeTheme.accent)
        case .system:
            Text(item.text.uppercased()).font(ArcadeTheme.mono(11, .bold)).foregroundStyle(ArcadeTheme.header).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section<V: View>(_ title: String, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(ArcadeTheme.mono(11, .bold)).foregroundStyle(ArcadeTheme.dim)
            content()
        }
    }
}

/// Bonjour hosts, observed directly so the list updates as Macs appear.
private struct FoundHosts: View {
    @ObservedObject var lan: LANSession
    var enabled: Bool
    var join: (LANSession.Found) -> Void
    var body: some View {
        ForEach(lan.found) { f in Button("Join \(f.name)") { join(f) }.disabled(!enabled) }
    }
}
