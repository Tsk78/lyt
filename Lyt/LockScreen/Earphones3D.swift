import AppKit
import SceneKit
import simd

/// Renders wired earbuds and their cables as 3D objects, seen from straight above, on a transparent background.
/// Coordinates are the card's design canvas (x right, y down); the cables lie on a "table" at z = 0.
enum Earphones3D {
    struct Bud { var head: CGPoint; var stemEnd: CGPoint }
    /// A length of cable through `points`, lying at height `z` above the table: where two cross, the higher one is on top.
    struct Cord { var points: [CGPoint]; var z: CGFloat }

    static func render(size: CGSize, scale: CGFloat, cords: [Cord], buds: [Bud], splitter: CGPoint, splitterAngle: CGFloat,
                       plug: CGPoint) -> NSImage? {
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = environment()
        scene.lightingEnvironment.intensity = 1.0

        func P(_ p: CGPoint, _ z: CGFloat = 0) -> SCNVector3 { SCNVector3(p.x, -p.y, z) }

        // camera: orthographic, straight down, one unit per design point
        let cam = SCNCamera()
        cam.usesOrthographicProjection = true
        cam.orthographicScale = Double(size.height / 2)
        cam.zNear = 1; cam.zFar = 4000
        let camNode = SCNNode(); camNode.camera = cam
        camNode.position = SCNVector3(size.width / 2, -size.height / 2, 2000)
        scene.rootNode.addChildNode(camNode)

        // key light from the top left, casting soft shadows onto the table
        let key = SCNLight()
        key.type = .directional
        key.intensity = 750
        key.castsShadow = false
        key.shadowMode = .forward
        key.shadowRadius = 10
        key.shadowSampleCount = 24
        key.shadowColor = NSColor.black.withAlphaComponent(0.42)
        key.shadowMapSize = CGSize(width: 4096, height: 4096)
        key.orthographicScale = Double(max(size.width, size.height) / 2 + 40)
        key.automaticallyAdjustsShadowProjection = true
        let keyNode = SCNNode(); keyNode.light = key
        keyNode.position = SCNVector3(size.width / 2 - 350, -size.height / 2 + 650, 1000)
        keyNode.look(at: SCNVector3(size.width / 2, -size.height / 2, 0))
        scene.rootNode.addChildNode(keyNode)
        let fill = SCNLight(); fill.type = .ambient; fill.intensity = 260
        let fillNode = SCNNode(); fillNode.light = fill
        scene.rootNode.addChildNode(fillNode)

        let plastic = SCNMaterial()
        plastic.lightingModel = .physicallyBased
        plastic.diffuse.contents = NSColor(white: 0.98, alpha: 1)
        plastic.roughness.contents = 0.28
        plastic.metalness.contents = 0.0

        let cable = SCNMaterial()
        cable.lightingModel = .physicallyBased
        cable.diffuse.contents = NSColor(white: 1, alpha: 1)
        cable.roughness.contents = 0.3

        let grey = SCNMaterial()
        grey.lightingModel = .physicallyBased
        grey.diffuse.contents = NSColor(white: 0.55, alpha: 1)
        grey.roughness.contents = 0.6

        let metal = SCNMaterial()
        metal.lightingModel = .physicallyBased
        metal.diffuse.contents = NSColor(white: 0.85, alpha: 1)
        metal.metalness.contents = 1.0
        metal.roughness.contents = 0.2

        // cables
        let r: CGFloat = 3.2
        for c in cords {
            let lifted = sample(c.points, spacing: 2.5).map { SIMD3(Float($0.x), Float(-$0.y), Float(r + c.z)) }
            if let g = tube(lifted, radius: Float(r)) {
                g.materials = [cable]
                scene.rootNode.addChildNode(SCNNode(geometry: g))
            }
        }

        // splitter: a short metal-and-plastic cylinder along the cable
        let sp = SCNCapsule(capRadius: 8.5, height: 48)
        sp.materials = [plastic]
        let spNode = SCNNode(geometry: sp)
        spNode.position = P(splitter, r + 9)
        spNode.eulerAngles = SCNVector3(0, 0, -splitterAngle - .pi / 2)
        scene.rootNode.addChildNode(spNode)

        // plug in the jack: a white sleeve, and a thinner strain relief where the cable leaves it (`plug` is the top)
        let sleeve = SCNCapsule(capRadius: 7.5, height: 38)
        sleeve.materials = [plastic]
        let sleeveNode = SCNNode(geometry: sleeve)
        sleeveNode.position = P(CGPoint(x: plug.x, y: plug.y + 36), r + 8)
        scene.rootNode.addChildNode(sleeveNode)
        let relief = SCNCylinder(radius: 4.6, height: 18)
        relief.materials = [plastic]
        let reliefNode = SCNNode(geometry: relief)
        reliefNode.position = P(CGPoint(x: plug.x, y: plug.y + 9), r + 6)
        scene.rootNode.addChildNode(reliefNode)

        // earbuds
        for (i, b) in buds.enumerated() {
            let d0 = CGPoint(x: b.stemEnd.x - b.head.x, y: b.stemEnd.y - b.head.y)
            let side: CGFloat = i == 0 ? 1 : -1
            let tipAngle = side * 1.15
            let node = earbud(length: hypot(d0.x, d0.y), tip: tipAngle, plastic: plastic, grey: grey, metal: metal)
            let d = d0
            // stem along -y in the bud's own frame; turn it to point at the cable, and tip the face towards the middle
            let spin = SCNMatrix4MakeRotation(atan2(d.x, d.y), 0, 0, 1)
            let tip = SCNMatrix4MakeRotation(tipAngle, 0, 1, 0)
            node.transform = SCNMatrix4Mult(SCNMatrix4Mult(tip, spin), SCNMatrix4MakeTranslation(b.head.x, -b.head.y, 30))
            scene.rootNode.addChildNode(node)
        }

        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camNode
        return renderer.snapshot(atTime: 0, with: CGSize(width: size.width * scale, height: size.height * scale),
                                 antialiasingMode: .multisampling4X)
    }

    /// One earbud, head at the origin, stem along -y, the speaker face looking along +z (towards the viewer when untilted).
    private static func earbud(length L: CGFloat, tip: CGFloat, plastic: SCNMaterial, grey: SCNMaterial, metal: SCNMaterial) -> SCNNode {
        let bud = SCNNode()
        // head: a slightly flattened ball
        let head = SCNSphere(radius: 36)
        head.segmentCount = 64
        head.materials = [plastic]
        let headNode = SCNNode(geometry: head)
        let squash = SIMD3<Float>(1.12, 1, 0.85)
        headNode.scale = SCNVector3(squash.x, squash.y, squash.z)
        bud.addChildNode(headNode)
        // the speaker: a dark opening, sunk a little into the face, which mostly faces away to the side
        let speakerMat = SCNMaterial()
        speakerMat.lightingModel = .physicallyBased
        speakerMat.diffuse.contents = NSColor(white: 0.42, alpha: 1)
        speakerMat.roughness.contents = 0.8
        let grille = SCNCylinder(radius: 16, height: 2)
        grille.radialSegmentCount = 64
        grille.materials = [speakerMat]
        let gNode = SCNNode(geometry: grille)
        gNode.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
        gNode.position = SCNVector3(0, 4, 30.7)
        bud.addChildNode(gNode)
        let ring = SCNTorus(ringRadius: 16.6, pipeRadius: 1.6)
        ring.materials = [plastic]
        let rNode = SCNNode(geometry: ring)
        rNode.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
        rNode.position = SCNVector3(0, 4, 30.6)
        bud.addChildNode(rNode)
        // stem: grows out of the back of the head, thick at first, then a slim capsule
        let neck = SCNCone(topRadius: 17, bottomRadius: 9.5, height: 34)
        neck.radialSegmentCount = 48
        neck.materials = [plastic]
        let nNode = SCNNode(geometry: neck)
        nNode.position = SCNVector3(0, -30, -7)
        bud.addChildNode(nNode)
        let h = L - 40
        let stem = SCNCapsule(capRadius: 9.5, height: h)
        stem.materials = [plastic]
        let sNode = SCNNode(geometry: stem)
        sNode.position = SCNVector3(0, -(26 + h / 2), -7)
        bud.addChildNode(sNode)
        // strain relief at the stem's end
        let relief = SCNCylinder(radius: 5.8, height: 14)
        relief.materials = [plastic]
        let rlNode = SCNNode(geometry: relief)
        rlNode.position = SCNVector3(0, -(L - 7), -7)
        bud.addChildNode(rlNode)
        let band = SCNCylinder(radius: 9.8, height: 2)
        band.materials = [grey]
        let bNode = SCNNode(geometry: band)
        bNode.position = SCNVector3(0, -(L - 24), -7)
        bud.addChildNode(bNode)
        // the second, small grille: an oval slot on the top of the head, on the side the viewer sees
        let view = simd_normalize(SIMD3<Float>(-Float(sin(tip)), 0.5, Float(cos(tip))))
        let reach = 1 / simd_length(view / (Float(head.radius) * squash))
        let n = simd_normalize(view / (squash * squash)) // the surface's normal there
        let along = simd_normalize(SIMD3<Float>(1, 0, 0) - simd_dot(SIMD3<Float>(1, 0, 0), n) * n)
        let across = simd_cross(n, along)
        let slot = SCNSphere(radius: 1)
        slot.segmentCount = 32
        let dark = SCNMaterial()
        dark.lightingModel = .physicallyBased
        dark.diffuse.contents = NSColor(white: 0.32, alpha: 1)
        dark.roughness.contents = 0.75
        slot.materials = [dark]
        let slotNode = SCNNode(geometry: slot)
        let c = view * (reach - 0.6)
        slotNode.simdTransform = simd_float4x4(columns: (SIMD4(along * 7.5, 0), SIMD4(across * 3.4, 0), SIMD4(n * 1.4, 0),
                                                         SIMD4(c, 1)))
        bud.addChildNode(slotNode)
        return bud
    }

    /// A tube of `radius` along the points, with parallel-transported rings so it never twists.
    static func tube(_ p: [SIMD3<Float>], radius: Float, sides: Int = 14) -> SCNGeometry? {
        guard p.count > 1 else { return nil }
        var verts: [SCNVector3] = [], norms: [SCNVector3] = [], idx: [UInt32] = []
        var t0 = simd_normalize(p[1] - p[0])
        var n = simd_normalize(simd_cross(t0, abs(t0.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0)))
        for i in 0..<p.count {
            let t = simd_normalize(i == p.count - 1 ? p[i] - p[i - 1] : p[i + 1] - p[max(0, i - 1)])
            // parallel transport the normal
            let axis = simd_cross(t0, t)
            if simd_length(axis) > 1e-5 {
                let angle = acos(max(-1, min(1, simd_dot(t0, t))))
                n = simd_act(simd_quatf(angle: angle, axis: simd_normalize(axis)), n)
            }
            t0 = t
            let b = simd_cross(t, n)
            for s in 0..<sides {
                let a = Float(s) / Float(sides) * 2 * .pi
                let dir = cos(a) * n + sin(a) * b
                let v = p[i] + radius * dir
                verts.append(SCNVector3(v.x, v.y, v.z)); norms.append(SCNVector3(dir.x, dir.y, dir.z))
            }
        }
        for i in 0..<(p.count - 1) {
            for s in 0..<sides {
                let a = UInt32(i * sides + s), b = UInt32(i * sides + (s + 1) % sides)
                let c = a + UInt32(sides), d = b + UInt32(sides)
                idx += [a, c, b, b, c, d]
            }
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(normals: norms)],
                           elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    }

    /// Centripetal Catmull-Rom through the points, resampled about every `spacing` points: smooth, no cusps or overshoot.
    static func sample(_ p: [CGPoint], spacing: CGFloat) -> [CGPoint] {
        guard p.count > 1 else { return p }
        var out: [CGPoint] = [p[0]]
        func d(_ a: CGPoint, _ b: CGPoint) -> CGFloat { max(1e-3, pow(hypot(b.x - a.x, b.y - a.y), 0.5)) }
        for i in 0..<(p.count - 1) {
            let p0 = i == 0 ? CGPoint(x: 2 * p[0].x - p[1].x, y: 2 * p[0].y - p[1].y) : p[i - 1]
            let p1 = p[i], p2 = p[i + 1]
            let p3 = i + 2 < p.count ? p[i + 2] : CGPoint(x: 2 * p2.x - p1.x, y: 2 * p2.y - p1.y)
            let t0: CGFloat = 0, t1 = t0 + d(p0, p1), t2 = t1 + d(p1, p2), t3 = t2 + d(p2, p3)
            let n = max(2, Int(hypot(p2.x - p1.x, p2.y - p1.y) / spacing))
            for k in 1...n {
                let t = t1 + (t2 - t1) * CGFloat(k) / CGFloat(n)
                func lerp(_ a: CGPoint, _ b: CGPoint, _ ta: CGFloat, _ tb: CGFloat) -> CGPoint {
                    let w = (t - ta) / (tb - ta)
                    return CGPoint(x: a.x + (b.x - a.x) * w, y: a.y + (b.y - a.y) * w)
                }
                let a1 = lerp(p0, p1, t0, t1), a2 = lerp(p1, p2, t1, t2), a3 = lerp(p2, p3, t2, t3)
                let b1 = lerp(a1, a2, t0, t2), b2 = lerp(a2, a3, t1, t3)
                out.append(lerp(b1, b2, t1, t2))
            }
        }
        // relax the corners where hand-placed points meet: a few passes of a short moving average, ends held still
        for _ in 0..<4 {
            var next = out
            for i in 3..<max(3, out.count - 3) {
                var x: CGFloat = 0, y: CGFloat = 0
                for j in -3...3 { x += out[i + j].x; y += out[i + j].y }
                next[i] = CGPoint(x: x / 7, y: y / 7)
            }
            out = next
        }
        return out
    }

    /// A soft studio: bright overhead, darker horizon, for the plastic's reflections.
    private static func environment() -> NSImage {
        NSImage(size: NSSize(width: 256, height: 128), flipped: false) { r in
            NSGradient(colors: [NSColor(white: 0.25, alpha: 1), NSColor(white: 0.7, alpha: 1), NSColor(white: 1, alpha: 1)])?
                .draw(in: r, angle: 90)
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: 60, y: 90, width: 70, height: 26)).fill()
            return true
        }
    }
}
