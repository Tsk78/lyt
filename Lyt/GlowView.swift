import AppKit
import LytCore
import CoreImage
import Metal
import ImageIO
import QuartzCore

/// The light around the screen's edge, drawn by a small Metal shader.
///
/// A soft mask of the screen's outline (a wide bloom, a soft glow and a crisp edge, blurred once) is made when the
/// settings change. Each frame the shader colours it from a turning conic gradient in one pass, at 30 frames a second
/// and half the screen's pixels (it's soft light, so nobody can tell). Core Animation's own masked, rotating layers cost
/// the window server about a third of a core here, because it redrew a full-screen mask every frame.
final class GlowView: NSView {
    struct Config: Equatable {
        var prefs: Prefs
        var colors: (primary: RGB, secondary: RGB)
        /// false while nothing plays: the light holds still
        var moving: Bool
        /// true while the beat from the Mac's sound is coming in (Music Sync follows it instead of breathing)
        var beat: Bool
        var cornerRadius: CGFloat
        var notch: CGRect?

        static func == (a: Config, b: Config) -> Bool {
            a.prefs == b.prefs && a.moving == b.moving && a.beat == b.beat && a.colors.primary == b.colors.primary && a.colors.secondary == b.colors.secondary
                && a.cornerRadius == b.cornerRadius && a.notch == b.notch
        }

        /// What the mask depends on; colour and motion changes don't need a new one.
        var maskKey: [CGFloat] {
            [CGFloat(prefs.thickness), CGFloat(prefs.glow), cornerRadius, notch?.minX ?? -1, notch?.maxX ?? -1, notch?.minY ?? -1]
        }
    }

    private static let maxStops = 16
    /// Matches `Uniforms` in the shader.
    private struct Uniforms {
        var turn: Float = 0
        var opacity: Float = 1
        var count: Int32 = 0
        /// 0...1 from the beat, or -1 for none
        var level: Float = -1
        var colors = [SIMD4<Float>](repeating: .zero, count: 16)
        /// Lyrics animation, per running ripple: seconds since the word, strength (0 for none), start, direction × span
        var waves = [SIMD4<Float>](repeating: .zero, count: WordPulse.most)
        var locations = [Float](repeating: 0, count: 16) // = maxStops
        /// Lyrics animation: the colour the sung words light up in (the album's second colour)
        var voice = SIMD3<Float>(1, 1, 1)
        /// Lyrics animation: how far the light has breathed in over the sung line (0...1)
        var breath: Float = 0
        /// Lyrics animation: how much the voice's colour has flooded the light (0 in instrumental gaps, 1 while singing),
        /// spreading out from where this section's ripples start
        var vocal: Float = 0
        var origin: Float = 0
    }

    private let device = MTLCreateSystemDefaultDevice()
    private lazy var queue = device?.makeCommandQueue()
    private lazy var pipeline = makePipeline()
    private let metal = CAMetalLayer()
    private var maskTexture: MTLTexture?
    private var maskFor: (key: [CGFloat], size: CGSize)?
    private var config: Config?
    private var uniforms = Uniforms()
    private var link: CADisplayLink?
    private let start = CACurrentMediaTime()
    private var lastTick = CACurrentMediaTime()
    private let meter: SharedMeter
    private let pulse: LyricPulse

    init(meter: SharedMeter, pulse: LyricPulse) {
        self.meter = meter
        self.pulse = pulse
        super.init(frame: .zero)
        metal.device = device
        metal.pixelFormat = .bgra8Unorm
        metal.isOpaque = false
        metal.framebufferOnly = true
        metal.contentsScale = 1 // half the pixels of a Retina screen
        layer = metal
        wantsLayer = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ c: Config) {
        guard c != config else { return }
        config = c
        let stops = GlowPalette.stops(primary: c.colors.primary, secondary: c.colors.secondary, mode: c.prefs.gradient)
            .prefix(Self.maxStops)
        uniforms.count = Int32(stops.count)
        for (i, s) in stops.enumerated() {
            uniforms.colors[i] = SIMD4(Float(s.color.r), Float(s.color.g), Float(s.color.b), 1)
            uniforms.locations[i] = Float(s.location)
        }
        // the sung words' colour: the album's second colour, or a pale one if it's too like the first
        let p = c.colors.primary, q = c.colors.secondary
        let apart = abs(p.r - q.r) + abs(p.g - q.g) + abs(p.b - q.b)
        uniforms.voice = apart > 0.35
            ? SIMD3(Float(q.r), Float(q.g), Float(q.b))
            : SIMD3(Float(p.r * 0.4 + 0.6), Float(p.g * 0.4 + 0.6), Float(p.b * 0.4 + 0.6))
        rebuildMaskIfNeeded()
        updateLink(restart: true)
        draw()
    }

    override func layout() {
        super.layout()
        metal.drawableSize = bounds.size
        rebuildMaskIfNeeded()
        draw()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateLink()
    }

    private func updateLink(restart: Bool = false) {
        let moving = config.map { $0.moving && $0.prefs.motion != .still } ?? false
        if restart { link?.invalidate(); link = nil }
        if moving, window != nil, link == nil {
            let l = displayLink(target: self, selector: #selector(tick))
            // a beat needs 60 frames a second to land on time; a slow drift looks the same at 30
            let fps: Float = config?.beat == true || config?.prefs.motion == .lyrics ? 60 : 30
            l.preferredFrameRateRange = CAFrameRateRange(minimum: fps * 2 / 3, maximum: fps, preferred: fps)
            l.add(to: .main, forMode: .common)
            link = l
        } else if !moving || window == nil {
            link?.invalidate()
            link = nil
            uniforms.turn = 0
            uniforms.opacity = 1
            uniforms.level = -1
            uniforms.breath = 0
            uniforms.vocal = 0
            for k in uniforms.waves.indices { uniforms.waves[k] = .zero }
        }
    }

    @objc private func tick() {
        guard let c = config else { return }
        let t = CACurrentMediaTime() - start
        let period = c.prefs.motion == .flow ? 14.0 : 9.0
        uniforms.turn = Float((t / period).truncatingRemainder(dividingBy: 1))
        // Lyrics: each sung word sends a ripple round the edge in the voice's colour; the light breathes in over each
        // sung line; the voice's colour floods in while someone sings and drains in the gaps; the beat steps back
        let lyric = c.prefs.motion == .lyrics ? pulse.state() : LyricPulse.State()
        let waves = lyric.waves
        // the spots are the screen's corners and the middles of its edges, so where they fall depends on its shape
        let w = Double(bounds.width), h = Double(bounds.height)
        func around(_ spot: Int) -> Float { Float(WordPulse.around(spot: spot, width: max(w, 1), height: max(h, 1))) }
        for k in uniforms.waves.indices {
            uniforms.waves[k] = k < waves.count
                ? SIMD4(Float(waves[k].age), Float(waves[k].strength), around(waves[k].spot), Float(waves[k].direction * waves[k].span))
                : .zero
        }
        let now = CACurrentMediaTime(), dt = min(0.1, now - lastTick)
        lastTick = now
        uniforms.breath = Float(lyric.breath)
        // the colour floods in over 0.6 s when the singing starts, and drains over 1.5 s when it stops
        let step = Float(dt) / (lyric.singing ? 0.6 : 1.5)
        uniforms.vocal = lyric.singing ? min(1, uniforms.vocal + step) : max(0, uniforms.vocal - step)
        if let s = lyric.spot { uniforms.origin = around(s) }
        if (c.prefs.motion == .musicSync || c.prefs.motion == .lyrics) && c.beat {
            uniforms.level = Float(c.prefs.motion == .lyrics ? meter.level * (1 - 0.7 * Double(uniforms.vocal)) : meter.level)
            uniforms.opacity = 1
        } else {
            // Music Sync without the beat (not allowed, or nothing to hear) breathes gently instead
            uniforms.level = -1
            uniforms.opacity = c.prefs.motion == .musicSync || c.prefs.motion == .lyrics ? Float(0.85 + 0.15 * cos(t * .pi / 1.4)) : 1
        }
        draw()
    }

    private func draw() {
        guard let queue, let pipeline, let maskTexture, metal.drawableSize.width > 0,
              let drawable = metal.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let enc = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(pipeline)
        var head = (uniforms.turn, uniforms.opacity, uniforms.count, uniforms.level, Float(WordPulse.life), Int32(WordPulse.most),
                    uniforms.voice.x, uniforms.voice.y, uniforms.voice.z, uniforms.breath, uniforms.vocal, uniforms.origin)
        enc.setFragmentBytes(&head, length: MemoryLayout.size(ofValue: head), index: 0)
        uniforms.colors.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
        uniforms.locations.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 2) }
        uniforms.waves.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 3) }
        enc.setFragmentTexture(maskTexture, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    private func rebuildMaskIfNeeded() {
        guard let c = config, let device, bounds.width > 0 else { return }
        guard maskFor?.key != c.maskKey || maskFor?.size != bounds.size else { return }
        maskFor = (c.maskKey, bounds.size)
        guard let bytes = GlowMask.draw(size: bounds.size, config: c) else { return }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: bytes.width, height: bytes.height, mipmapped: false)
        desc.usage = .shaderRead
        let tex = device.makeTexture(descriptor: desc)
        bytes.data.withUnsafeBytes {
            tex?.replace(region: MTLRegionMake2D(0, 0, bytes.width, bytes.height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: bytes.width)
        }
        maskTexture = tex
    }

    private func makePipeline() -> MTLRenderPipelineState? {
        guard let device, let lib = try? device.makeLibrary(source: Self.shader, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "glowVertex")
        d.fragmentFunction = lib.makeFunction(name: "glowFragment")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try? device.makeRenderPipelineState(descriptor: d)
    }

    /// Conic gradient (0 at the top, going clockwise, turned by `turn`) times the mask, premultiplied.
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Head { float turn; float opacity; int count; float level; float life; int waves;
                  float vr; float vg; float vb; float breath; float vocal; float origin; };
    struct VOut { float4 pos [[position]]; float2 uv; };

    vertex VOut glowVertex(uint vid [[vertex_id]]) {
        float2 uv = float2(vid & 1, vid >> 1);
        VOut o;
        o.pos = float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1);
        o.uv = uv;
        return o;
    }

    fragment float4 glowFragment(VOut in [[stage_in]],
                                 constant Head &h [[buffer(0)]],
                                 constant float4 *colors [[buffer(1)]],
                                 constant float *locs [[buffer(2)]],
                                 constant float4 *waves [[buffer(3)]],
                                 texture2d<float> mask [[texture(0)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        float a = mask.sample(s, in.uv).r;
        if (h.level >= 0) {
            // on a kick the light reaches further in and burns brighter; between kicks it pulls back to the edge
            a = min(1.0, pow(a, mix(1.6, 0.7, h.level)) * mix(0.7, 1.2, h.level));
        }
        float2 size = float2(mask.get_width(), mask.get_height());
        float2 p = (in.uv - 0.5) * size;            // y grows downward
        float g = atan2(p.x, -p.y) / (2 * M_PI_F);  // 0 at the top, clockwise, -0.5...0.5
        // Lyrics: each word's ripple rolls from its own start round the edge, a sharp leading crest with fading
        // crests behind it, easing out as it goes and fading in and out
        float wave = 0;
        float around = fract(g);                    // 0...1 clockwise from the top centre
        for (int i = 0; i < h.waves; i++) {
            float4 w = waves[i];
            if (w.y <= 0) continue;
            float dir = sign(w.w), span = abs(w.w);
            float x = clamp(w.x / h.life, 0.0, 1.0);
            float s = (around - w.z) * dir;
            s -= floor(s + 0.5);                    // signed distance from the start, -0.5...0.5
            float front = span * (1 - pow(1 - x, 1.7));
            float dist = s - front;                 // > 0 ahead of the crest
            float env = dist > 0 ? exp(-pow(dist / 0.035, 2.0)) : exp(-pow(dist / 0.16, 2.0));
            float crests = dist > 0 ? 1.0 : 0.6 + 0.4 * cos(2 * M_PI_F * dist / 0.085);
            float life = smoothstep(0.0, 0.12, x) * pow(1 - x, 1.3);
            float started = smoothstep(-0.06, 0.02, s); // nothing behind where it began
            wave += w.y * env * crests * life * started;
        }
        // Lyrics: over each sung line the light slowly breathes in, reaching further from the edge
        if (h.breath > 0) a = min(1.0, pow(a, 1 - 0.22 * h.breath) * (1 + 0.15 * h.breath));
        if (wave > 0) {
            wave = min(wave, 1.2);
            // where a ripple passes, the edge burns brighter and the light swells in a little
            a = min(1.0, pow(a, 1 - 0.2 * min(wave, 1.0)) * (1 + 0.8 * wave));
        }
        a *= h.opacity;
        if (a < 0.002) return float4(0);
        float3 voice = float3(h.vr, h.vg, h.vb);
        float f = fract(g + h.turn);
        float3 c = colors[0].rgb;
        for (int i = 1; i < h.count; i++) {
            if (f <= locs[i]) {
                float span = max(1e-5, locs[i] - locs[i - 1]);
                c = mix(colors[i - 1].rgb, colors[i].rgb, clamp((f - locs[i - 1]) / span, 0.0, 1.0));
                break;
            }
        }
        // while someone sings the voice's colour floods out from where the section's ripples start (and drains back
        // in the gaps), and the ripples themselves light up in it
        float fromOrigin = abs(fract(around - h.origin + 0.5) - 0.5);   // 0...0.5 round the edge
        float flood = h.vocal * (1 - smoothstep(h.vocal * 0.5 - 0.08, h.vocal * 0.5 + 0.02, fromOrigin));
        c = mix(c, voice, 0.3 * flood);
        c = mix(c, voice, clamp(wave, 0.0, 1.0) * 0.6);
        return float4(c * a, a);
    }
    """
}

/// The soft outline the light shines through: three blurred strokes stacked into one 8-bit image, 1 pixel per point.
enum GlowMask {
    private static let ci = CIContext(options: [.cacheIntermediates: false])

    /// Rows run top to bottom, as Metal expects.
    static func draw(size: CGSize, config c: GlowView.Config) -> (data: [UInt8], width: Int, height: Int)? {
        let w = Int(size.width), h = Int(size.height)
        let path = outline(in: CGRect(origin: .zero, size: size), cornerRadius: c.cornerRadius, notch: c.notch)
        let t = CGFloat(c.prefs.thickness), g = CGFloat(c.prefs.glow)
        // The stroke is centred on the screen's edge, so half of it is off screen: width 2t shows t.
        let rings: [(width: CGFloat, blur: CGFloat, alpha: CGFloat)] = [
            (t * 2 * (1.4 + g * 1.6), 18 + g * 70, 0.35 + g * 0.55), // bloom: how far it spills
            (t * 2, 6 + g * 14, 0.9),                                 // soft glow
            (max(2, t * 0.45), 1.2, 1),                               // crisp edge
        ]
        let gray = CGColorSpaceCreateDeviceGray()
        func context() -> CGContext? {
            CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: gray, bitmapInfo: CGImageAlphaInfo.none.rawValue)
        }
        guard let out = context() else { return nil }
        out.setFillColor(gray: 0, alpha: 1)
        out.fill(CGRect(x: 0, y: 0, width: w, height: h))
        out.setBlendMode(.lighten) // the brighter of the rings wins at each point
        for ring in rings {
            guard let stroke = context() else { continue }
            stroke.setFillColor(gray: 0, alpha: 1)
            stroke.fill(CGRect(x: 0, y: 0, width: w, height: h))
            stroke.addPath(path)
            stroke.setLineWidth(ring.width)
            stroke.setStrokeColor(gray: ring.alpha, alpha: 1)
            stroke.strokePath()
            guard let img = stroke.makeImage() else { continue }
            let blurred = CIImage(cgImage: img).clampedToExtent()
                .applyingGaussianBlur(sigma: ring.blur)
                .cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
            guard let soft = ci.createCGImage(blurred, from: blurred.extent, format: .L8, colorSpace: gray) else { continue }
            out.draw(soft, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        if let dir = ProcessInfo.processInfo.environment["LYT_DEBUG_MASK"], let img = out.makeImage(),
           let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: dir + "/mask.png") as CFURL, "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
        }
        guard let base = out.data else { return nil }
        // CGContext memory already starts at the top row
        let data = Array(UnsafeBufferPointer(start: base.assumingMemoryBound(to: UInt8.self), count: w * h))
        return (data, w, h)
    }

    /// The screen's outline (origin bottom-left), with rounded corners and, if given, a dip around the notch.
    static func outline(in r: CGRect, cornerRadius: CGFloat, notch: CGRect?) -> CGPath {
        var pts: [(CGPoint, CGFloat)] = [(CGPoint(x: r.minX, y: r.minY), cornerRadius), (CGPoint(x: r.minX, y: r.maxY), cornerRadius)]
        if let n = notch {
            pts += [
                (CGPoint(x: n.minX, y: r.maxY), 4), (CGPoint(x: n.minX, y: n.minY), 9),
                (CGPoint(x: n.maxX, y: n.minY), 9), (CGPoint(x: n.maxX, y: r.maxY), 4),
            ]
        }
        pts += [(CGPoint(x: r.maxX, y: r.maxY), cornerRadius), (CGPoint(x: r.maxX, y: r.minY), cornerRadius)]

        let path = CGMutablePath()
        let last = pts[pts.count - 1].0, first = pts[0].0
        path.move(to: CGPoint(x: (last.x + first.x) / 2, y: (last.y + first.y) / 2))
        for i in pts.indices {
            let (p, radius) = pts[i], next = pts[(i + 1) % pts.count].0
            path.addArc(tangent1End: p, tangent2End: next, radius: radius)
        }
        path.closeSubpath()
        return path
    }
}
