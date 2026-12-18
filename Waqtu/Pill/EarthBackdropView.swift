import AppKit
import Metal
import QuartzCore
import ShalatCore
import simd

/// Real-time satellite-POV 3D Earth rendered on the GPU via Metal (`CAMetalLayer`).
/// Shows accurate astronomical day/night rotation for the user's city, glowing satellite city lights
/// on the night side, warm sunrise/sunset twilight terminator, drifting clouds, and atmospheric limb glow.
/// Created ONLY while ExpandedCardView is open and freed completely on close (0 idle RAM / 0 idle CPU).
@MainActor
final class EarthBackdropView: NSView {
    private struct Uniforms {
        var sunDirAndTime: SIMD4<Float>     // xyz = normalized sunDir, w = elapsed seconds
        var userAndAspect: SIMD4<Float>     // x = userLatRad, y = userLonRad, z = aspect, w = 0
    }

    private let location: SavedLocation
    private var device: MTLDevice?
    private var commandQueue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var atlasTexture: MTLTexture?
    private var metalLayer: CAMetalLayer?
    private var animTimer: Timer?
    private let startTime = Date()

    init(location: SavedLocation) {
        self.location = location
        super.init(frame: .zero)
        wantsLayer = true
        setupMetal()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func makeBackingLayer() -> CALayer {
        let layer = CAMetalLayer()
        layer.pixelFormat = .bgra8Unorm
        layer.isOpaque = true
        layer.framebufferOnly = true
        layer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
        self.metalLayer = layer
        return layer
    }

    private func setupMetal() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            return
        }
        self.device = device
        self.commandQueue = queue

        let mLayer = (layer as? CAMetalLayer) ?? CAMetalLayer()
        mLayer.device = device
        mLayer.pixelFormat = .bgra8Unorm
        mLayer.isOpaque = true
        mLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
        self.layer = mLayer
        self.metalLayer = mLayer

        do {
            let library = try device.makeLibrary(source: Self.metalShaderSource, options: nil)
            guard let vert = library.makeFunction(name: "earthVertex"),
                  let frag = library.makeFunction(name: "earthFragment") else {
                return
            }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vert
            desc.fragmentFunction = frag
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            self.pipeline = try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            return
        }

        self.atlasTexture = EarthAtlas.makeTexture(device: device, userLocation: location)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Purely visual backdrop: pass all clicks & drags straight through to ExpandedCardView.
        nil
    }

    override func layout() {
        super.layout()
        guard let mLayer = metalLayer else { return }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        mLayer.contentsScale = scale
        let w = max(1, Int(bounds.width * scale))
        let h = max(1, Int(bounds.height * scale))
        if Int(mLayer.drawableSize.width) != w || Int(mLayer.drawableSize.height) != h {
            mLayer.drawableSize = CGSize(width: w, height: h)
        }
        renderFrame()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            renderFrame()
            startAnimationIfAllowed()
        } else {
            teardown()
        }
    }

    private func startAnimationIfAllowed() {
        animTimer?.invalidate()
        animTimer = nil
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            // Static high-precision real-time frame under Reduce Motion
            return
        }
        // Calm 20 FPS real-time satellite motion (drifting clouds, twinkling city lights, live Sun terminator)
        let timer = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.renderFrame()
            }
        }
        timer.tolerance = 0.015
        RunLoop.main.add(timer, forMode: .common)
        animTimer = timer
    }

    func teardown() {
        animTimer?.invalidate()
        animTimer = nil
        atlasTexture = nil
        pipeline = nil
        commandQueue = nil
        device = nil
    }

    private func renderFrame() {
        guard let mLayer = metalLayer,
              let pipeline,
              let queue = commandQueue,
              let atlas = atlasTexture,
              bounds.width > 4, bounds.height > 4,
              let drawable = mLayer.nextDrawable() else {
            return
        }

        let now = Date()
        let sun = SolarPosition.subsolarPoint(for: now)
        let sunLat = Float(sun.latitude * .pi / 180.0)
        let sunLon = Float(sun.longitude * .pi / 180.0)
        let sunDir = SIMD3<Float>(
            cos(sunLat) * cos(sunLon),
            sin(sunLat),
            cos(sunLat) * sin(sunLon)
        )

        let normSun = simd_normalize(sunDir)
        var uniforms = Uniforms(
            sunDirAndTime: SIMD4<Float>(normSun.x, normSun.y, normSun.z, Float(now.timeIntervalSince(startTime))),
            userAndAspect: SIMD4<Float>(
                Float(location.latitude * .pi / 180.0),
                Float(location.longitude * .pi / 180.0),
                Float(bounds.width / bounds.height),
                0
            )
        )

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.035, green: 0.055, blue: 0.105, alpha: 1.0)

        guard let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else {
            return
        }

        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        enc.setFragmentTexture(atlas, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

    // MARK: - Embedded Metal Satellite-POV 3D Earth Shader

    private static let metalShaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4 sunDirAndTime;
        float4 userAndAspect;
    };

    struct VertexOut {
        float4 pos [[position]];
        float2 uv;
    };

    vertex VertexOut earthVertex(uint vid [[vertex_id]]) {
        float2 positions[3] = {
            float2(-1.0, -1.0),
            float2( 3.0, -1.0),
            float2(-1.0,  3.0)
        };
        VertexOut out;
        out.pos = float4(positions[vid], 0.0, 1.0);
        out.uv = positions[vid] * 0.5 + 0.5;
        return out;
    }

    // Fast lightweight hash & value noise for stars, terrain micro-detail, and drifting satellite clouds
    float hash21(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }

    float noise2(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        float a = hash21(i);
        float b = hash21(i + float2(1.0, 0.0));
        float c = hash21(i + float2(0.0, 1.0));
        float d = hash21(i + float2(1.0, 1.0));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    float fbm(float2 p) {
        float v = 0.0;
        float a = 0.5;
        for (int i = 0; i < 4; i++) {
            v += a * noise2(p);
            p = p * 2.05 + float2(17.1, 31.7);
            a *= 0.5;
        }
        return v;
    }

    fragment float4 earthFragment(
        VertexOut in [[stage_in]],
        constant Uniforms &u [[buffer(0)]],
        texture2d<float> atlas [[texture(0)]]
    ) {
        constexpr sampler s(address::repeat, filter::linear);

        float3 sunDir = u.sunDirAndTime.xyz;
        float time = u.sunDirAndTime.w;
        float userLatRad = u.userAndAspect.x;
        float userLonRad = u.userAndAspect.y;
        float aspect = u.userAndAspect.z;

        // Screen coordinates centered so the curved Earth fills the lower-center orbital horizon dramatically
        float2 p = (in.uv - float2(0.5, 0.42)) * float2(aspect, 1.0) * 2.15;

        // Satellite orbital camera positioned above the user's real lat/lon (with subtle gentle sway)
        float camLat = userLatRad + 0.03 * sin(time * 0.14);
        float camLon = userLonRad + 0.025 * cos(time * 0.11);

        float3 camForward = -normalize(float3(
            cos(camLat) * cos(camLon),
            sin(camLat),
            cos(camLat) * sin(camLon)
        ));
        float3 worldUp = float3(0.0, 1.0, 0.0);
        float3 camRight = normalize(cross(camForward, worldUp));
        float3 camUp = normalize(cross(camRight, camForward));

        // Orbital altitude (1.88 Earth radii gives iconic ISS / satellite POV curvature)
        float camDist = 2.05;
        float3 ro = -camForward * camDist;
        float3 rd = normalize(camForward * 1.45 + camRight * p.x + camUp * p.y);

        // Ray-sphere intersection against unit Earth sphere
        float b = dot(ro, rd);
        float c = dot(ro, ro) - 1.0;
        float disc = b * b - c;

        // Deep space starfield background
        float3 spaceCol = mix(float3(0.024, 0.039, 0.078), float3(0.050, 0.078, 0.135), in.uv.y);
        float2 starCell = floor(in.uv * float2(160.0, 220.0));
        float starRnd = hash21(starCell);
        if (starRnd > 0.992) {
            float twinkle = 0.65 + 0.35 * sin(time * (1.5 + starRnd * 4.0) + starRnd * 40.0);
            spaceCol += float3(0.85, 0.92, 1.0) * twinkle * 0.55;
        }

        // Outer atmospheric halo around the limb
        float closestDist = length(ro - rd * min(0.0, b));
        float haloFactor = exp(-max(0.0, closestDist - 1.0) * 14.0);
        float sunSideHalo = clamp(dot(normalize(-camForward + camRight * p.x * 0.4 + camUp * p.y * 0.4), sunDir) * 0.5 + 0.5, 0.18, 1.0);
        float3 haloColor = mix(float3(0.14, 0.28, 0.62), float3(0.32, 0.68, 1.0), sunSideHalo);

        if (disc < 0.0) {
            float3 col = spaceCol + haloColor * haloFactor * 0.45;
            // Subtle dark scrim so overlay UI text stays super legible
            col = mix(col, float3(0.055, 0.078, 0.135), 0.36);
            return float4(col, 1.0);
        }

        float tHit = -b - sqrt(disc);
        float3 hitPos = ro + rd * tHit;
        float3 N = normalize(hitPos);

        // Spherical coordinates (lat, lon) on Earth
        float lat = asin(clamp(N.y, -1.0, 1.0));
        float lon = atan2(N.z, N.x); // -pi..pi

        // Atlas UV (CGContext row 0 = -90°, Metal texture v=0 is top = +90° -> flip v)
        float2 earthUV = float2(
            fract((lon / (2.0 * 3.14159265)) + 0.5),
            clamp(0.5 - (lat / 3.14159265), 0.002, 0.998)
        );

        float4 mapSample = atlas.sample(s, earthUV);
        float land = smoothstep(0.25, 0.70, mapSample.r);
        float cityGlow = mapSample.g;

        // Add subtle procedural coastline/terrain grain so continents look organic from orbit
        float terrainNoise = fbm(earthUV * float2(34.0, 17.0));
        float fineCity = smoothstep(0.62, 0.88, fbm(earthUV * float2(115.0, 58.0))) * land;

        // Real-time solar illumination dot product
        float sunDot = dot(N, sunDir);
        float dayMask = smoothstep(-0.10, 0.14, sunDot);
        float nightMask = smoothstep(0.08, -0.14, sunDot);
        float twilightBand = exp(-pow((sunDot + 0.01) / 0.095, 2.0));

        // --- DAY SIDE COLORS ---
        float3 oceanDay = mix(float3(0.05, 0.19, 0.44), float3(0.08, 0.34, 0.62), clamp(sunDot * 1.15, 0.0, 1.0));
        float aridFactor = exp(-pow((abs(lat) - 0.42) / 0.22, 2.0)) * smoothstep(0.35, 0.70, terrainNoise);
        float3 landDay = mix(
            mix(float3(0.11, 0.36, 0.22), float3(0.22, 0.46, 0.26), terrainNoise),
            float3(0.56, 0.48, 0.33),
            aridFactor * 0.65
        );
        float3 daySurface = mix(oceanDay, landDay, land) * (0.28 + 0.85 * max(0.0, sunDot));

        // Specular sunlight glint on sunlit oceans
        float3 V = normalize(-rd);
        float3 H = normalize(sunDir + V);
        float oceanSpec = pow(max(0.0, dot(N, H)), 36.0) * (1.0 - land) * dayMask * 0.42;
        daySurface += float3(1.0, 0.92, 0.78) * oceanSpec;

        // --- NIGHT SIDE COLORS (Satellite POV with glowing golden city lights!) ---
        float3 oceanNight = float3(0.018, 0.032, 0.068);
        float3 landNight = float3(0.038, 0.052, 0.092);
        float3 nightSurface = mix(oceanNight, landNight, land);

        // Warm golden-amber satellite city lights (brighter on night side, shimmer gently)
        float shimmer = 0.90 + 0.10 * sin(time * 2.2 + earthUV.x * 120.0 + earthUV.y * 80.0);
        float lights = clamp(cityGlow * 1.25 + fineCity * cityGlow * 0.75 + fineCity * 0.18, 0.0, 1.4);
        float3 lightTint = mix(float3(1.0, 0.62, 0.18), float3(1.0, 0.86, 0.48), clamp(cityGlow, 0.0, 1.0));
        nightSurface += lightTint * lights * nightMask * shimmer * 1.15;

        // Combine day & night + warm golden-coral sunrise/sunset twilight scattering
        float3 surface = mix(nightSurface, daySurface, dayMask);
        float3 twilightCol = float3(0.98, 0.46, 0.24) * twilightBand * (0.38 + 0.25 * land);
        surface += twilightCol;

        // Real-time gently drifting satellite clouds
        float2 cloudUV = earthUV + float2(time * 0.0022, sin(time * 0.05) * 0.001);
        float clouds = smoothstep(0.49, 0.78, fbm(cloudUV * float2(14.0, 7.0)));
        float3 cloudColor = mix(float3(0.10, 0.14, 0.24), float3(0.92, 0.95, 1.0), dayMask)
            + float3(0.95, 0.55, 0.30) * twilightBand * 0.45;
        surface = mix(surface, cloudColor, clouds * (0.14 + 0.34 * dayMask));

        // Fresnel orbital atmospheric limb glow
        float fresnel = pow(1.0 - max(0.0, dot(N, V)), 3.2);
        float3 atmoCol = mix(float3(0.16, 0.34, 0.75), float3(0.38, 0.74, 1.0), dayMask)
            + float3(1.0, 0.48, 0.24) * twilightBand * 0.55;
        surface += atmoCol * fresnel * 0.72;

        // Subtle pulsing orbital beacon right at user's city (e.g., Bekasi!)
        float3 userVec = normalize(float3(
            cos(userLatRad) * cos(userLonRad),
            sin(userLatRad),
            cos(userLatRad) * sin(userLonRad)
        ));
        float angDist = acos(clamp(dot(N, userVec), -1.0, 1.0));
        float pulse = 0.70 + 0.30 * sin(time * 2.8);
        float beaconCore = smoothstep(0.022, 0.006, angDist);
        float beaconRing = smoothstep(0.052, 0.032, angDist) * smoothstep(0.016, 0.032, angDist) * pulse;
        float3 beaconCol = mix(float3(1.0, 0.78, 0.32), float3(0.32, 0.92, 0.78), dayMask);
        surface += beaconCol * (beaconCore * 0.95 + beaconRing * 0.55);

        // Soft readable dark-glass scrim so schedule & focus text remains effortlessly crisp
        float scrimStrength = mix(0.46, 0.62, dayMask);
        float3 finalCol = mix(surface, float3(0.062, 0.086, 0.142), scrimStrength);

        return float4(finalCol, 1.0);
    }
    """
}
