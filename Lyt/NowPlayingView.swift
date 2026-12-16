import AppKit
import LytCore
import SwiftUI

/// The now-playing window: the cover in motion, the title, the controls you reach for most, and a tool bar.
/// The controls step aside after a few seconds without the mouse moving, while music plays.
struct NowPlayingView: View {
    @Bindable var settings: AppSettings
    let player: PlayerBridge
    let audio: AudioTap
    let lyrics: LyricsService
    var openLyrics: () -> Void = {}

    @State private var controlsShown = true
    @State private var lastMove = Date()
    @State private var popover: Popover?
    @FocusState private var focused: Bool

    enum Popover { case colors, settings }

    var body: some View {
        ZStack {
            ArtworkView(image: player.art, moving: player.isPlaying)
                .ignoresSafeArea()

            if let n = player.now {
                VStack(spacing: 22) {
                    Spacer()
                    VStack(spacing: 4) {
                        Text(n.title)
                            .font(.system(size: 30, weight: .bold))
                            .lineLimit(1)
                        Text(n.artist)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                    .shadow(color: .black.opacity(0.5), radius: 12)
                    .padding(.horizontal, 40)

                    transport(n)
                    toolbar
                        .opacity(controlsShown ? 1 : 0)
                }
                .padding(.bottom, 36)
                .foregroundStyle(.white)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "music.note").font(.system(size: 40, weight: .light))
                    Text(player.running.isEmpty ? "Play something in Spotify or Music." : "Nothing playing.")
                        .font(.title3)
                }
                .foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(minWidth: 640, minHeight: 420)
        .background(.black)
        .animation(.easeInOut(duration: 0.4), value: controlsShown)
        .onContinuousHover { _ in noteActivity() }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.space) { player.send(.playPause); return .handled }
        .onKeyPress(.leftArrow) { player.send(.skip(seconds: -15)); return .handled }
        .onKeyPress(.rightArrow) { player.send(.skip(seconds: 15)); return .handled }
        .task {
            // step the controls aside after 3 s without the mouse moving, while music plays
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let idle = Date().timeIntervalSince(lastMove) > 3
                if idle && player.isPlaying && popover == nil && controlsShown {
                    controlsShown = false
                    NSCursor.setHiddenUntilMouseMoves(true)
                }
            }
        }
    }

    private func noteActivity() {
        lastMove = Date()
        if !controlsShown { controlsShown = true }
    }

    // MARK: - controls

    private func transport(_ n: NowPlaying) -> some View {
        HStack(spacing: 14) {
            round("gobackward.15", "Back 15 seconds (←)") { player.send(.skip(seconds: -15)) }
            round("backward.fill", "Previous") { player.send(.previous) }
            round(n.playing ? "pause.fill" : "play.fill", n.playing ? "Pause (space)" : "Play (space)", size: 66) { player.send(.playPause) }
            round("forward.fill", "Next") { player.send(.next) }
            round("goforward.15", "Forward 15 seconds (→)") { player.send(.skip(seconds: 15)) }
        }
        .opacity(controlsShown ? 1 : 0)
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            round("paintpalette.fill", "Colours", size: 50) { popover = popover == .colors ? nil : .colors }
                .popover(isPresented: binding(.colors), arrowEdge: .top) { colorsPopover }

            Menu {
                ForEach(AnimationMode.allCases, id: \.self) { m in
                    Toggle(m.label, isOn: Binding(get: { settings.prefs.motion == m }, set: { if $0 { settings.prefs.motion = m } }))
                }
            } label: {
                pill { Image(systemName: "waveform") }
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Animation: \(settings.prefs.motion.label)")

            round(settings.prefs.lightOn ? "lightbulb.fill" : "lightbulb", settings.prefs.lightOn ? "Turn the light off" : "Turn the light on", size: 50, on: settings.prefs.lightOn) {
                settings.prefs.lightOn.toggle()
            }

            Button { popover = popover == .settings ? nil : .settings } label: {
                pill { Text("Settings").font(.system(size: 15, weight: .semibold)).padding(.horizontal, 10) }
            }
            .buttonStyle(.plain)
            .popover(isPresented: binding(.settings), arrowEdge: .top) {
                ScrollView { SettingsPanel(settings: settings, player: player, audio: audio, lyrics: lyrics, showNowPlaying: false) }
                    .frame(height: 560)
            }

            Menu {
                displayItem("All displays", id: Prefs.allDisplays)
                ForEach(NSScreen.screens, id: \.displayID) { displayItem($0.localizedName, id: String($0.displayID)) }
            } label: {
                pill { Image(systemName: "display") }
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Which display lights up")

            round("quote.bubble.fill", "Lyrics", size: 50) { openLyrics() }

            round("arrow.up.left.and.arrow.down.right", "Full screen", size: 50) {
                NSApp.keyWindow?.toggleFullScreen(nil)
            }
        }
    }

    private var colorsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Gradient", selection: $settings.prefs.gradient) {
                ForEach(GradientMode.allCases, id: \.self) { Text($0.label) }
            }
            .pickerStyle(.segmented)
            Toggle("Override album color", isOn: $settings.prefs.overrideAlbumColor).toggleStyle(.switch)
            HStack(alignment: .top, spacing: 16) {
                ColorWheel(color: $settings.prefs.primary).frame(width: 120)
                if settings.prefs.gradient == .two { ColorWheel(color: $settings.prefs.secondary).frame(width: 120) }
            }
            .disabled(!settings.prefs.overrideAlbumColor && player.artColors != nil)
        }
        .padding(16)
    }

    private func displayItem(_ name: String, id: String) -> some View {
        Toggle(name, isOn: Binding(get: { settings.prefs.display == id }, set: { if $0 { settings.prefs.display = id } }))
    }

    private func binding(_ p: Popover) -> Binding<Bool> {
        Binding(get: { popover == p }, set: { if !$0, popover == p { popover = nil } })
    }

    private func round(_ icon: String, _ label: String, size: CGFloat = 52, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.36, weight: .semibold))
                .frame(width: size, height: size)
                .background(Circle().fill(on ? AnyShapeStyle(.white.opacity(0.28)) : AnyShapeStyle(.ultraThinMaterial)))
                .overlay(Circle().strokeBorder(.white.opacity(0.12)))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    private func pill<L: View>(@ViewBuilder _ label: () -> L) -> some View {
        label()
            .font(.system(size: 18, weight: .semibold))
            .frame(minWidth: 50, minHeight: 50)
            .background(Capsule().fill(.ultraThinMaterial))
            .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
            .contentShape(Capsule())
            .foregroundStyle(.white)
    }
}

/// Buttons sink a little while pressed.
private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Opens (or brings back) one dark, full-bleed window: the player or the lyrics.
@MainActor
final class BleedWindowController {
    private var window: NSWindow?
    private let autosaveName: String
    private let makeView: () -> AnyView

    init(autosaveName: String, makeView: @escaping () -> AnyView) {
        self.autosaveName = autosaveName
        self.makeView = makeView
    }

    /// On screen and not hidden behind other windows.
    var isShowing: Bool {
        guard let window else { return false }
        return window.isVisible && window.occlusionState.contains(.visible)
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.backgroundColor = .black
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.fullScreenPrimary]
            w.contentView = NSHostingView(rootView: makeView())
            w.setFrameAutosaveName(autosaveName)
            if w.frame.origin == .zero { w.center() }
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
