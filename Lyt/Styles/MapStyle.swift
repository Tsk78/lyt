import LytCore
import MapKit
import NaturalLanguage
import SwiftUI

/// The map style (phone-screen family): each lyric line is a location card. On top, a dark, tilted 3D map of a
/// place: the one the line names ("midnight in Tokyo") for the rest of its section, otherwise one from our own list
/// for the section. A route draws itself as the words are sung, with a pulsing dot at its tip and a pin where it
/// ends. Below, the line in semibold, filling in, and a row with the place's name. Section changes fly the camera
/// to the next place. The map is MapKit (its own logo and legal link stay, as its terms require); the card and
/// everything on the map are ours.
struct MapStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    /// Bumped when the full place list is ready, so the plan is redone.
    @State private var loaded = 0
    /// Walking routes along real streets, by place and line, kept for the session.
    @MainActor static var streets: [String: [CLLocationCoordinate2D]] = [:]
    static func key(_ p: Place, _ line: Int) -> String { "\(p.name)|\(line)" }

    /// Worked out once per song (place names, the name tagger, sections), not on every word.
    @MainActor private static var cached: (lines: [LyricLine], full: Bool, plan: MapPlan)?
    private var plan: MapPlan { _ = loaded; return Self.plan(for: lines) }
    /// Shared with the thread style's location cards.
    @MainActor static func plan(for lines: [LyricLine]) -> MapPlan {
        let full = fullReady
        if let c = cached, c.full == full, c.lines == lines { return c.plan }
        let p = MapPlan(lines: lines, gazetteer: full ? gazetteer : .builtIn, isPerson: isPerson)
        cached = (lines, full, p)
        return p
    }
    /// The full list takes most of a second to read, so it's read in the background; until then the hand-picked
    /// list is used and the plan is redone when the full one is ready.
    @MainActor private(set) static var fullReady = false
    /// Reads the full list off the main thread; returns whether it was newly read (so the caller redraws).
    @MainActor static func loadFull() async -> Bool {
        guard !fullReady else { return false }
        _ = await Task.detached(priority: .utility) { MapStyle.gazetteer.names.count }.value
        fullReady = true
        return true
    }

    /// Our hand-picked places plus GeoNames' 34,000 cities (shipped in the app, read once on first use).
    nonisolated static let gazetteer: Gazetteer = {
        var g = Gazetteer.builtIn
        guard let url = Bundle.main.url(forResource: "places-geonames", withExtension: "tsv"),
              let tsv = try? String(contentsOf: url, encoding: .utf8) else { return g }
        let common = Bundle.main.url(forResource: "places-common", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.split(separator: "\n").map(String.init) ?? []
        var countries: [String: String] = [:]
        for r in Locale.Region.isoRegions {
            if let n = Locale.current.localizedString(forRegionCode: r.identifier) { countries[r.identifier] = n }
        }
        g.merge(.geoNames(tsv, countries: countries, common: Set(common)))
        return g
    }()

    /// Places from our own list; anything else the lyrics named came from GeoNames, whose licence asks for credit.
    static let handPicked: Set<Place> = Set(Gazetteer.builtIn.names.values).union(Places.ours)
    static func fromGeoNames(_ p: Place, named: Bool) -> Bool { named && !handPicked.contains(p) }

    private var size: CGFloat { base * 0.42 }
    private var at: Int { min(max(index, 0), max(lines.count - 1, 0)) }

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width * 0.62, size * 30)
            let mapHeight = min(width * 0.62, geo.size.height * 0.5)
            VStack(spacing: 0) {
                if !lines.isEmpty {
                    RouteMap(place: plan.place[at], line: at, progress: progress, highlight: colors.highlight)
                        .frame(width: width, height: mapHeight)
                }
                if !lines.isEmpty { caption(at) }
            }
            .frame(width: width)
            .background(Color(red: 0.11, green: 0.115, blue: 0.13))
            .clipShape(RoundedRectangle(cornerRadius: size * 1.3, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 1.3, style: .continuous).stroke(.white.opacity(0.1), lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: size, y: size * 0.4)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .task { if await Self.loadFull() { loaded += 1 } }
        // the next line's street route, fetched ahead (the map fetches its own line's), and the next place's map
        .task(id: at) {
            let i = at + 1
            guard i < lines.count else { return }
            await Self.fetchStreets(plan.place[i], i)
            if let j = (i..<lines.count).first(where: { plan.place[$0] != plan.place[at] }) {
                await Self.preload(plan.place[j], line: j)
            }
        }
    }

    /// Places whose map has been drawn ahead this session.
    @MainActor private static var preloaded: Set<String> = []

    /// Draws the map the camera will fly to into a snapshot nobody sees, so its tiles are already loaded and the map
    /// isn't an empty grid for the first seconds after the flight.
    @MainActor static func preload(_ p: Place, line: Int) async {
        guard preloaded.insert(p.name).inserted else { return }
        let o = MKMapSnapshotter.Options()
        o.camera = camera(for: p, line: line)
        o.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
        o.size = CGSize(width: 900, height: 560)
        o.appearance = NSAppearance(named: .darkAqua)
        _ = try? await MKMapSnapshotter(options: o).start()
    }

    /// Where the camera sits for a line: over the middle of its walk, turned a little per line.
    static func camera(for p: Place, line: Int) -> MKMapCamera {
        let route = route(for: p, line: line)
        let mid = route.isEmpty ? CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon) : route[route.count / 2]
        // 40°, not steeper: from about 45° MapKit draws far more of the scene towards the horizon, and the frame rate
        // halves (measured with the Metal HUD: median 98 fps at 40°, 42–48 fps at 45–58°) for little visible gain
        return MKMapCamera(lookingAtCenter: mid, fromDistance: p.distance, pitch: 40, heading: Double((line * 37) % 360))
    }

    /// Fetches and keeps the street route for a place and line, once.
    @MainActor static func fetchStreets(_ p: Place, _ line: Int) async {
        let key = key(p, line)
        guard streets[key] == nil else { return }
        streets[key] = await streetRoute(for: p, line: line)
    }

    /// How much of the current line has been sung, 0...1 (a gap holds the route at its start).
    private var progress: Double {
        guard index >= 0, index < lines.count else { return 0 }
        let n = lines[index].words.count
        return n == 0 ? 0 : Double(min(sung, n)) / Double(n)
    }

    // MARK: - the card under the map

    private func caption(_ i: Int) -> some View {
        let l = lines[i]
        let p = plan.place[i]
        let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
        let lit = i == index ? min(sung, words.count) : (i < index ? words.count : 0)
        return VStack(alignment: .leading, spacing: size * 0.7) {
            Group {
                if l.text.isEmpty {
                    BreathingDots(color: colors.secondary, size: size * 0.7).frame(height: size * 1.4)
                } else {
                    FlowLeft(spacing: size * 0.34, lineSpacing: size * 0.14) {
                        ForEach(Array(words.enumerated()), id: \.offset) { j, w in
                            Text(w.text.trimmingCharacters(in: .whitespaces))
                                .font(LyricType.font(font, size: size * 1.25))
                                .fontWeight(.semibold)
                                .foregroundStyle(Color(rgb: colors.text).opacity(j < lit ? 1 : 0.3))
                                .animation(.easeOut(duration: 0.18), value: lit)
                        }
                    }
                    .pickable(i, onPick)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: size * 0.5) {
                Image(systemName: plan.named[i] ? "mappin.and.ellipse" : "location.north.line.fill")
                    .font(.system(size: size * 0.8, weight: .semibold))
                    .foregroundStyle(Color(rgb: colors.highlight))
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.name).font(.system(size: size * 0.82, weight: .semibold)).foregroundStyle(Color(rgb: colors.text))
                    Text(p.area).font(.system(size: size * 0.7)).foregroundStyle(Color(rgb: colors.secondary))
                }
                Spacer()
            }
            .padding(size * 0.6)
            .background(RoundedRectangle(cornerRadius: size * 0.7, style: .continuous).fill(.white.opacity(0.06)))
            if Self.fromGeoNames(p, named: plan.named[i]) {
                Text("Place names: GeoNames, CC BY 4.0")
                    .font(.system(size: max(9, size * 0.5)))
                    .foregroundStyle(Color(rgb: colors.secondary).opacity(0.6))
            }
        }
        .padding(size * 1.0)
        .id(i)
        .transition(.opacity)
    }

    // MARK: - helpers

    /// A made-up walk through the place, the same every time for a line: a gently bending path about half the
    /// camera's view across, starting a little before the centre.
    static func route(for p: Place, line: Int) -> [CLLocationCoordinate2D] {
        let steps = 28
        let span = p.distance * 0.55
        let metresPerLat = 111_000.0, metresPerLon = 111_000.0 * max(0.2, cos(p.lat * .pi / 180))
        var heading = Double((line * 53) % 360) * .pi / 180
        var x = -cos(heading) * span / 2, y = -sin(heading) * span / 2
        var out: [CLLocationCoordinate2D] = []
        for k in 0..<steps {
            out.append(CLLocationCoordinate2D(latitude: p.lat + y / metresPerLat, longitude: p.lon + x / metresPerLon))
            // turn a little, sometimes the other way, like streets
            let v = sin(Double(line * 31 + k) * 12.9898) * 43758.5453
            heading += ((v - v.rounded(.down)) - 0.5) * 0.7
            x += cos(heading) * span / Double(steps)
            y += sin(heading) * span / Double(steps)
        }
        return out
    }

    /// A walking route along real streets between the ends of the made-up walk (MapKit directions), so the line
    /// follows roads and bridges instead of crossing water. Falls back to the made-up walk if there's no answer or
    /// the route wanders far off.
    static func streetRoute(for p: Place, line: Int) async -> [CLLocationCoordinate2D] {
        let walk = route(for: p, line: line)
        guard let a = walk.first, let b = walk.last else { return walk }
        let mid = walk[walk.count / 2]
        // if an end is in water there's no route; try again from the middle of the walk to each end
        for (from, to) in [(a, b), (mid, b), (a, mid)] {
            if let pts = await walking(from, to), pts.count > 1 {
                let length = zip(pts, pts.dropFirst()).reduce(0.0) { $0 + metres($1.0, $1.1) }
                if length < p.distance * 2.5 { return pts }
            }
        }
        return walk
    }

    private static func walking(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) async -> [CLLocationCoordinate2D]? {
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: a))
        req.destination = MKMapItem(placemark: MKPlacemark(coordinate: b))
        req.transportType = .walking
        guard let r = try? await MKDirections(request: req).calculate().routes.first else { return nil }
        var pts = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: r.polyline.pointCount)
        r.polyline.getCoordinates(&pts, range: NSRange(location: 0, length: pts.count))
        return pts
    }

    private static func metres(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    /// Whether the line uses `name` as a person ("Georgia keeps calling"), from the system's on-device name tagger.
    static func isPerson(_ line: String, _ name: String) -> Bool {
        let t = NLTagger(tagSchemes: [.nameType])
        t.string = line
        var hit = false
        t.enumerateTags(in: line.startIndex..<line.endIndex, unit: .word, scheme: .nameType,
                        options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, r in
            if tag == .personalName, PlaceFinder.normalise(String(line[r])).contains(name) { hit = true; return false }
            return true
        }
        return hit
    }
}

/// A dark, tilted 3D map of one place with our route drawn on it: the route along real streets (fetched once and
/// kept), drawn up to `progress`, our pulsing dot at its tip and our pin at its end. The camera turns a little for
/// each line and flies when the place changes. Used by the map style and the thread style's location cards.
struct RouteMap: View {
    let place: Place
    let line: Int
    /// How much of the route is drawn, 0...1.
    let progress: Double
    let highlight: RGB
    /// Pulse the dot (only the card being sung; finished cards hold still).
    var live = true

    @State private var camera: MapCameraPosition = .automatic
    @State private var pulse = false
    /// The map is faded out while the camera jumps to a new place.
    @State private var hidden = false
    /// Bumped when the street route arrives.
    @State private var loaded = 0

    var body: some View {
        _ = loaded
        // until the street route arrives, nothing is drawn (it comes within a moment, or the made-up walk does)
        let route = MapStyle.streets[MapStyle.key(place, line)] ?? []
        let shown = route.isEmpty ? [] : Array(route.prefix(max(2, Int((Double(route.count) * progress).rounded()))))
        return Map(position: $camera, interactionModes: []) {
            if shown.count > 1 {
                MapPolyline(coordinates: shown)
                    .stroke(Color(rgb: highlight), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if let end = route.last {
                Annotation("", coordinate: end, anchor: .bottom) { pin }
            }
            if let tip = shown.last {
                Annotation("", coordinate: tip, anchor: .center) { dot }
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .environment(\.colorScheme, .dark)
        .opacity(hidden ? 0 : 1)
        .allowsHitTesting(false)
        .onChange(of: Spot(place: place, line: line), initial: true) { old, new in
            fly(moved: old.place != new.place, first: old == new)
        }
        .task(id: MapStyle.key(place, line)) {
            if MapStyle.streets[MapStyle.key(place, line)] == nil {
                await MapStyle.fetchStreets(place, line)
                loaded += 1
            }
        }
        .onAppear {
            guard live else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
        }
    }

    private struct Spot: Equatable { let place: Place; let line: Int }

    /// A short turn within a place, a flight when the place changes; no animation the first time.
    private func fly(moved: Bool, first: Bool) {
        let cam = MapCamera(MapStyle.camera(for: place, line: line))
        if first { camera = .camera(cam); return }
        guard moved else {
            withAnimation(.easeInOut(duration: 1.2)) { camera = .camera(cam) }
            return
        }
        // a new place: a flight across the world shows an empty grid for most of the way while it loads every zoom
        // level it passes, so fade out, jump there (its tiles were loaded ahead by `MapStyle.preload`), and fade in
        // with a short settle
        Task { @MainActor in
            withAnimation(.easeIn(duration: 0.3)) { hidden = true }
            try? await Task.sleep(for: .milliseconds(320))
            var near = cam
            near.distance *= 1.35
            camera = .camera(near)
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.easeOut(duration: 0.5)) { hidden = false }
            withAnimation(.easeOut(duration: 1.4)) { camera = .camera(cam) }
        }
    }

    private var dot: some View {
        ZStack {
            Circle().fill(Color(rgb: highlight).opacity(0.35))
                .frame(width: 22, height: 22)
                .scaleEffect(pulse ? 2.6 : 1).opacity(pulse ? 0 : (live ? 0.9 : 0))
            Circle().fill(Color(rgb: highlight)).frame(width: 14, height: 14)
                .overlay(Circle().stroke(.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.4), radius: 3)
        }
    }

    /// Our own pin: a round head on a short stem.
    private var pin: some View {
        VStack(spacing: 0) {
            Circle().fill(Color(red: 0.94, green: 0.27, blue: 0.27)).frame(width: 18, height: 18)
                .overlay(Circle().fill(.white).frame(width: 6, height: 6))
            Rectangle().fill(Color(red: 0.94, green: 0.27, blue: 0.27)).frame(width: 2.5, height: 10)
        }
        .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
    }
}

