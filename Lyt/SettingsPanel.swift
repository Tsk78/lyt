import ApplicationServices
import ServiceManagement
import AppKit
import LytCore
import SwiftUI

/// The menu-bar panel.
struct SettingsPanel: View {
    @Bindable var settings: AppSettings
    let player: PlayerBridge
    let audio: AudioTap
    let lyrics: LyricsService
    /// false inside the now-playing window, which shows the song itself
    var showNowPlaying = true
    var openPlayer: (() -> Void)?
    var openLyrics: (() -> Void)?
    var openTurntable: (() -> Void)?
    @State var screens: [NSScreen] = NSScreen.screens
    /// The panel shows one group of settings at a time, so it always fits on screen.
    @State private var tab: SettingsTab = .light
    /// testing only: which tab to open on
    var startTab: String? = nil

    enum SettingsTab: String, CaseIterable, Identifiable {
        case light = "Light", rooms = "Rooms", lock = "Lock", general = "General"
        var id: String { rawValue }
    }

    /// Room for the settings under the header: most of the screen, never past it.
    private var maxScroll: CGFloat {
        let h = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.height ?? 800
        return max(240, h - (showNowPlaying ? 380 : 160))
    }

    private var version: String {
        let i = Bundle.main.infoDictionary
        return "Version \(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Lyt").font(.headline)
                Spacer()
                Toggle("Light", isOn: $settings.prefs.lightOn)
                    .toggleStyle(.switch).controlSize(.small)
                    .help(settings.prefs.lightOn ? "Turn the light around the screen off" : "Turn the light around the screen on")
            }
            Divider()
            if showNowPlaying {
                NowPlayingRow(player: player)
                PlayerStatusCard(player: player, lyrics: lyrics)
                HStack {
                    if let openPlayer {
                        Button("Player", systemImage: "rectangle.inset.filled", action: openPlayer)
                    }
                    if let openLyrics {
                        Button("Lyrics", systemImage: "quote.bubble", action: openLyrics)
                    }
                    if let openTurntable {
                        Button("Turntable", systemImage: "opticaldisc", action: openTurntable)
                    }
                }
                .controlSize(.small)
                Divider()
            }

            Picker("Settings", selection: $tab) {
                ForEach(SettingsTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small)
            .frame(maxWidth: .infinity)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch tab {
                    case .light: lightSection
                    case .rooms: vinylSection; Divider(); turntableSection
                    case .lock: lockScreenSection
                    case .general: generalSection
                    }
                }
                .padding(.trailing, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: maxScroll)
            .fixedSize(horizontal: false, vertical: true)

            Divider()
            HStack {
                Text(version).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit Lyt") { NSApp.terminate(nil) }
            }
        }
        .toggleStyle(.switch)
        .padding(18)
        .frame(width: 320)
        .onAppear { if let t = startTab.flatMap({ SettingsTab(rawValue: $0) }) { tab = t } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }
    }

    @ViewBuilder private var lightSection: some View {
            LabeledContent("Gradient") {
                Picker("Gradient", selection: $settings.prefs.gradient) {
                    ForEach(GradientMode.allCases, id: \.self) { Text($0.label) }
                }.labelsHidden().fixedSize()
            }
            LabeledContent("Animation") {
                Picker("Animation", selection: $settings.prefs.motion) {
                    ForEach(AnimationMode.allCases, id: \.self) { Text($0.label) }
                }.labelsHidden().fixedSize()
            }
            if settings.prefs.motion == .musicSync || settings.prefs.motion == .lyrics { hearingNote }
            if settings.prefs.motion == .lyrics {
                Text("The light swells on each sung word and breathes with the beat between lines. Works best with word-timed lyrics.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Notch compatibility", isOn: $settings.prefs.notchCompatible)

            VStack(alignment: .leading, spacing: 2) {
                Text("Thickness").font(.subheadline)
                Slider(value: $settings.prefs.thickness, in: Prefs.thicknessRange).accessibilityLabel("Thickness")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Glow").font(.subheadline)
                Slider(value: $settings.prefs.glow, in: 0...1).accessibilityLabel("Glow")
            }

            Toggle("Override album color", isOn: $settings.prefs.overrideAlbumColor)
            HStack(alignment: .top, spacing: 16) {
                wheel("Primary", share: "60%", color: $settings.prefs.primary)
                if settings.prefs.gradient == .two {
                    wheel("Secondary", share: "40%", color: $settings.prefs.secondary)
                }
            }
            .disabled(!settings.prefs.overrideAlbumColor && player.artColors != nil)

            VStack(alignment: .leading, spacing: 6) {
                Text("Display").font(.subheadline)
                displayRow("All displays", icon: "rectangle.on.rectangle", id: Prefs.allDisplays)
                ForEach(screens, id: \.displayID) { s in
                    displayRow(s.localizedName, icon: s.isBuiltIn ? "laptopcomputer" : "display", id: String(s.displayID))
                }
            }

    }

    @ViewBuilder private var generalSection: some View {
        learnTimingToggle
        spotifyToggle
        Divider()
        Toggle("Show in Dock", isOn: $settings.prefs.showInDock)
        Toggle("Keep the screen awake while music plays", isOn: $settings.prefs.keepAwake)
        LaunchAtLoginToggle()
    }

    private var learnTimingToggle: some View {
        Toggle(isOn: $settings.prefs.lyrics.learnTiming) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Learn timing from the audio")
                Text("For songs with plain lyrics: Lyt listens on this Mac and times the lines it hears. Nothing is recorded or sent.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
    }

    @State private var canReadApps = AXIsProcessTrusted()
    @State private var spotifyLaunch = SpotifyLyricsReader.spotifyLaunch()
    @State private var restartingSpotify = false

    private var spotifyToggle: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $settings.prefs.lyrics.learnFromSpotify) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Learn timing from Spotify's lyrics")
                    Text("For songs with plain lyrics: open Spotify's lyrics and Lyt times its lines to the one Spotify highlights. Nothing is sent.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            if settings.prefs.lyrics.learnFromSpotify && spotifyLaunch != .readable {
                HStack {
                    Text(spotifyLaunch == .notRunning ? "Spotify needs to open with its lyrics readable."
                                                      : "Spotify needs a restart for Lyt to read its lyrics.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button(restartingSpotify ? "Restarting…" : (spotifyLaunch == .notRunning ? "Open Spotify" : "Restart Spotify")) {
                        restartingSpotify = true
                        Task {
                            await SpotifyLyricsReader.restartSpotifyReadable()
                            restartingSpotify = false
                            spotifyLaunch = SpotifyLyricsReader.spotifyLaunch()
                        }
                    }
                    .controlSize(.small)
                    .disabled(restartingSpotify)
                }
            }
            if settings.prefs.lyrics.learnFromSpotify && !canReadApps {
                HStack {
                    Text("Needs Accessibility permission.").font(.caption).foregroundStyle(.secondary)
                    Button("Allow…") {
                        let key = "AXTrustedCheckOptionPrompt" // kAXTrustedCheckOptionPrompt
                        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                    }
                    .controlSize(.small)
                }
            }
        }
        .task {
            // notice when the permission is given in System Settings
            while !Task.isCancelled {
                canReadApps = AXIsProcessTrusted()
                if settings.prefs.lyrics.learnFromSpotify, !restartingSpotify { spotifyLaunch = SpotifyLyricsReader.spotifyLaunch() }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// Only when there's something to fix.
    @ViewBuilder private var hearingNote: some View {
        switch audio.hearing {
        case .silent:
            VStack(alignment: .leading, spacing: 6) {
                Text("Lyt can't hear your Mac, so the light breathes instead of following the beat.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Allow in Screen & System Audio Recording") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!)
                }.controlSize(.small)
            }
        case .unavailable:
            Text("Following the beat needs macOS 14.2 or later, so the light breathes instead.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        case .off, .listening:
            EmptyView()
        }
    }

    private func wheel(_ title: String, share: String, color: Binding<HSB>) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(title).font(.caption.bold())
                if settings.prefs.gradient == .two { Text(share).font(.caption).foregroundStyle(.secondary) }
            }
            ColorWheel(color: color)
        }
        .frame(maxWidth: .infinity)
    }

    private func displayRow(_ name: String, icon: String, id: String) -> some View {
        let on = settings.prefs.display == id
        return Button {
            settings.prefs.display = id
        } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(.tint)
                Text(name)
                Spacer()
                if on { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? Color.accentColor : .secondary.opacity(0.3)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What's playing, with the controls you reach for most. If a player is open but won't answer, says why.
struct NowPlayingRow: View {
    let player: PlayerBridge

    var body: some View {
        if let n = player.now {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Group {
                        if let art = player.art { Image(nsImage: art).resizable().aspectRatio(contentMode: .fill) }
                        else { RoundedRectangle(cornerRadius: 6).fill(.quaternary) }
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.title).font(.callout.weight(.semibold)).lineLimit(1)
                        Text(n.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Text(n.player.name).font(.caption2).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 6) {
                    control("gobackward.15", "Back 15 seconds", .skip(seconds: -15))
                    control("backward.fill", "Previous", .previous)
                    control(n.playing ? "pause.fill" : "play.fill", n.playing ? "Pause" : "Play", .playPause, big: true)
                    control("forward.fill", "Next", .next)
                    control("goforward.15", "Forward 15 seconds", .skip(seconds: 15))
                }
                .frame(maxWidth: .infinity)
            }
        } else if let denied = Player.allCases.first(where: { player.running.contains($0) && player.access[$0] == .denied }) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Lyt can't see what \(denied.name) is playing").font(.callout.weight(.semibold))
                Text("Turn on Lyt under \(denied.name) in Privacy & Security › Automation.").font(.caption).foregroundStyle(.secondary)
                Button("Open Automation settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                }.controlSize(.small)
            }
        } else {
            Text(player.running.isEmpty ? "Play something in Spotify or Music." : "Nothing playing.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func control(_ icon: String, _ label: String, _ c: Control, big: Bool = false) -> some View {
        Button { player.send(c) } label: {
            Image(systemName: icon)
                .font(big ? .title3 : .body)
                .frame(width: big ? 40 : 32, height: big ? 40 : 32)
                .background(Circle().fill(.quaternary))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// One dot per player, and for the chosen one the checklist of what has to be true before lyrics appear,
/// with the per-song timing nudge.
struct PlayerStatusCard: View {
    let player: PlayerBridge
    @Bindable var lyrics: LyricsService
    @State private var picked: Player?
    @State private var expanded = false

    private var shown: Player { picked ?? player.now?.player ?? player.running.first ?? .spotify }

    private func items(_ p: Player) -> [PlayerStatus.Item] {
        let access = player.access[p]
        return PlayerStatus.checklist(for: p, running: player.running.contains(p),
                                      canRead: access == .granted ? true : access == .denied ? false : nil,
                                      now: player.now, lyrics: lyrics.state)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Player", selection: Binding(get: { shown }, set: { picked = $0 })) {
                    ForEach(Player.allCases, id: \.self) { p in Text(p.name) }
                }
                .pickerStyle(.segmented).labelsHidden()

                ForEach(Array(items(shown).enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        mark(item.mark)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.callout)
                            if let d = item.detail { Text(d).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }

                if case .found = lyrics.state {
                    HStack {
                        Button { lyrics.nudge -= 1 } label: { Image(systemName: "gobackward.1") }
                            .help("Lyrics 1 second sooner")
                        VStack(spacing: 0) {
                            Text("\(lyrics.nudge > 0 ? "+" : "")\(Int(lyrics.nudge)) s").font(.title3.monospacedDigit().weight(.semibold))
                            Text("Lyrics timing · resets with the next song").font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        Button { lyrics.nudge += 1 } label: { Image(systemName: "goforward.1") }
                            .help("Lyrics 1 second later")
                    }
                    .buttonStyle(.borderless)
                    .font(.title3)
                }

                if items(shown).contains(where: { $0.title.hasPrefix("Lyt can't read") }) {
                    Button("Ask for permission again") { player.askPermissionAgain() }.controlSize(.small)
                    Text("Clears Lyt's access to both players, so macOS asks you afresh.").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 8)
        } label: {
            HStack(spacing: 8) {
                Text("Player status").font(.subheadline)
                Spacer()
                ForEach(Player.allCases, id: \.self) { p in
                    HStack(spacing: 3) {
                        Circle().fill(color(PlayerStatus.dot(for: items(p)))).frame(width: 7, height: 7)
                        Text(p.name).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func mark(_ m: PlayerStatus.Mark) -> some View {
        Image(systemName: m == .ok ? "checkmark.circle.fill" : m == .no ? "xmark.circle.fill" : "circle.dotted")
            .foregroundStyle(color(m))
    }

    private func color(_ m: PlayerStatus.Mark) -> Color {
        switch m { case .ok: .green; case .no: .red; case .waiting: .secondary }
    }
}

extension SettingsPanel {
    /// The now-playing card on the lock screen.
    @ViewBuilder var lockScreenSection: some View {
        Toggle(isOn: $settings.prefs.lockScreen.on) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Now playing on the lock screen")
                Text("A card with the cover, song, progress and play controls while the Mac is locked. It uses an undocumented part of macOS that an update may break.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        if settings.prefs.lockScreen.on {
            Toggle("Lyrics on the card", isOn: $settings.prefs.lockScreen.lyrics)
            LabeledContent("Player") {
                Picker("Player", selection: $settings.prefs.lockScreen.finish) {
                    ForEach(LockScreenFinish.allCases, id: \.self) { Text($0.label) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
        }
        LabeledContent {
            Button(SaverExport.installed ? "Reinstall" : "Install…") { SaverExport.install() }
                .controlSize(.small).fixedSize()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Screen saver")
                Text("The playing song full screen, with lyrics and a clock. Pick it in System Settings › Screen Saver; with “Require password after screen saver begins”, it's what you see before the lock screen.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The turntable window's sounds and feel (speed and what's beside the record are in the window itself).
    @ViewBuilder var turntableSection: some View {
        Text("Turntable window").font(.subheadline.weight(.semibold))
        Toggle("Needle-drop sound", isOn: $settings.prefs.turntable.needleSound)
        Toggle("Crackle", isOn: $settings.prefs.turntable.crackle)
        if settings.prefs.turntable.crackle {
            LabeledContent("Crackle volume") {
                Slider(value: $settings.prefs.turntable.crackleVolume, in: 0...1).frame(width: 140)
            }
        }
        Toggle("Haptics on the trackpad", isOn: $settings.prefs.turntable.haptics)
    }

    /// The record player on the desktop.
    @ViewBuilder var vinylSection: some View {
        Toggle(isOn: $settings.prefs.vinyl.on) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Desktop vinyl")
                Text("A record player as your wallpaper: the cover on the sleeve, the record turning while music plays.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        if settings.prefs.vinyl.on {
            LabeledContent("Scene") {
                Picker("Scene", selection: $settings.prefs.vinyl.scene) {
                    ForEach(VinylScene.allCases, id: \.self) { Text($0.label) }
                }.labelsHidden().fixedSize()
            }
            if settings.prefs.vinyl.scene.framings.count > 1 {
                LabeledContent("Framing") {
                    Picker("Framing", selection: $settings.prefs.vinyl.framing) {
                        ForEach(VinylFraming.allCases, id: \.self) { Text($0.label) }
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            Toggle("Transparent background", isOn: $settings.prefs.vinyl.transparent)
            LabeledContent("Speed") {
                Picker("Speed", selection: $settings.prefs.vinyl.speed) {
                    ForEach(VinylSpeed.allCases, id: \.self) { Text($0.label) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            LabeledContent("Display") {
                Picker("Display", selection: $settings.prefs.vinyl.display) {
                    Text("All displays").tag(Prefs.allDisplays)
                    ForEach(screens, id: \.displayID) { Text($0.localizedName).tag(String($0.displayID)) }
                }.labelsHidden().fixedSize()
            }
            Toggle("Cover on the sleeve", isOn: $settings.prefs.vinyl.coverOnSleeve)
            LabeledContent("Record") {
                Picker("Record", selection: $settings.prefs.vinyl.recordColor) {
                    ForEach(VinylColor.allCases, id: \.self) { Text($0.label) }
                }.labelsHidden().fixedSize()
            }
            LabeledContent("Finish") {
                Picker("Finish", selection: $settings.prefs.vinyl.finish) {
                    ForEach(VinylFinish.allCases, id: \.self) { Text($0.label) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Toggle("Cover as the label", isOn: $settings.prefs.vinyl.labelFromCover)
            LabeledContent("Lyrics") {
                Picker("Lyrics", selection: $settings.prefs.vinyl.lyrics) {
                    ForEach(VinylLyrics.allCases, id: \.self) { Text($0.label) }
                }.labelsHidden().fixedSize()
            }
            if settings.prefs.vinyl.scene == .lateNight {
                LabeledContent("Lamp") {
                    Picker("Lamp", selection: $settings.prefs.vinyl.lamp) {
                        ForEach(VinylLamp.allCases, id: \.self) { Text($0.label) }
                    }.labelsHidden().fixedSize()
                }
                Toggle("Lamp takes the cover's colour", isOn: $settings.prefs.vinyl.lampFromCover)
            }
            if settings.prefs.vinyl.scene.hasStack {
                Toggle("Earlier sleeves on the desk", isOn: $settings.prefs.vinyl.sleeveStack)
            }
            Toggle("Hide artwork on pause", isOn: $settings.prefs.vinyl.hideArtworkOnPause)
            Toggle("Save energy on battery", isOn: $settings.prefs.vinyl.saveEnergyOnBattery)
        }
    }
}

/// Starts Lyt when you log in. macOS keeps this setting (Login Items), so it's read from there each time.
struct LaunchAtLoginToggle: View {
    @State private var on = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle("Launch at login", isOn: Binding(get: { on }, set: set))
            if let problem { Text(problem).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .onAppear { on = SMAppService.mainApp.status == .enabled }
    }

    private func set(_ want: Bool) {
        do {
            if want { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = SMAppService.mainApp.status == .requiresApproval
                ? "Allow Lyt in System Settings → General → Login Items." : nil
        } catch {
            problem = "Couldn't change it: \(error.localizedDescription)"
        }
        on = SMAppService.mainApp.status == .enabled
    }
}
