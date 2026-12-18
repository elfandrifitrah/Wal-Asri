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
    private let metalLayer = CAMetalLayer()
    private var animTimer: Timer?
    private let startTime = Date()

    var isMetalReady: Bool {
        pipeline != nil && atlasTexture != nil && metalLayer.device != nil
    }

    init(location: SavedLocation, frame: NSRect = NSRect(x: 0, y: 0, width: 376, height: 480)) {
        self.location = location
        super.init(frame: frame)
        // Per Apple AppKit docs: assign backing CAMetalLayer BEFORE setting wantsLayer = true
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.framebufferOnly = true
        metalLayer.frame = NSRect(origin: .zero, size: frame.size)
        metalLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
        self.layer = metalLayer
        self.wantsLayer = true
        self.autoresizingMask = [.width, .height]
        setupMetal()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupMetal() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            return
        }
        self.device = device
        self.commandQueue = queue

        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.framebufferOnly = true
        metalLayer.frame = bounds
        metalLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0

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

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        syncLayerSizeAndRender()
    }

    override func layout() {
        super.layout()
        syncLayerSizeAndRender()
    }

    private func syncLayerSizeAndRender() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer.frame = bounds
        metalLayer.contentsScale = scale
        let w = max(1, Int((bounds.width * scale).rounded()))
        let h = max(1, Int((bounds.height * scale).rounded()))
        if Int(metalLayer.drawableSize.width) != w || Int(metalLayer.drawableSize.height) != h {
            metalLayer.drawableSize = CGSize(width: w, height: h)
        }
        CATransaction.commit()
        renderFrame()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            if device == nil {
                setupMetal()
            }
            syncLayerSizeAndRender()
            startAnimationIfAllowed()
        } else {
            teardown()
        }
    }

    private func startAnimationIfAllowed() {
        animTimer?.invalidate()
        animTimer = nil
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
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
        guard let pipeline,
              let queue = commandQueue,
              let atlas = atlasTexture,
              metalLayer.device != nil,
              bounds.width > 4, bounds.height > 4,
              metalLayer.drawableSize.width >= 4, metalLayer.drawableSize.height >= 4,
              let drawable = metalLayer.nextDrawable() else {
            return
        }

        let now = Date()
        let sun = SolarPosition.subsolarPoint(for: now)
        let sunLat = Float(sun.latitude * .pi / 180.0)
        let sunLon = Float(sun.longitude * .pi / 180.0)
        // Right-handed sphere: +lon (East) maps to -Z so East is ALWAYS on the RIGHT!
        let sunDir = SIMD3<Float>(
            cos(sunLat) * cos(sunLon),
            sin(sunLat),
            -cos(sunLat) * sin(sunLon)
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
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.032, green: 0.050, blue: 0.095, alpha: 1.0)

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

    static let metalShaderSource = """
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

        // Frame the globe prominently so the curved glowing limb sits dramatically in the upper card
        // and the user's city (e.g., Bekasi) sits centered in satellite orbit view.
        float2 p = (in.uv - float2(0.50, 0.44)) * float2(aspect, 1.0) * 1.78;

        // Orbital camera looking down at user's lat/lon (+lon East = -Z so East is on screen RIGHT!)
        float camLat = userLatRad + 0.06 + 0.025 * sin(time * 0.14);
        float camLon = userLonRad + 0.025 * cos(time * 0.11);

        float3 camForward = -normalize(float3(
            cos(camLat) * cos(camLon),
            sin(camLat),
            -cos(camLat) * sin(camLon)
        ));
        float3 worldUp = float3(0.0, 1.0, 0.0);
        float3 camRight = normalize(cross(camForward, worldUp));
        float3 camUp = normalize(cross(camRight, camForward));

        // ISS / orbital satellite altitude showing iconic curved horizon & continent outlines
        float camDist = 1.92;
        float3 ro = -camForward * camDist;
        float3 rd = normalize(camForward * 1.38 + camRight * p.x + camUp * p.y);

        float b = dot(ro, rd);
        float c = dot(ro, ro) - 1.0;
        float disc = b * b - c;

        // Deep space circular pinpoint starfield
        float3 spaceCol = mix(float3(0.020, 0.032, 0.068), float3(0.042, 0.066, 0.125), in.uv.y);
        float2 starGrid = in.uv * float2(70.0, 95.0);
        float2 starCell = floor(starGrid);
        float2 starLocal = fract(starGrid);
        float starRnd = hash21(starCell);
        if (starRnd > 0.92) {
            float2 starCenter = float2(hash21(starCell + 11.3), hash21(starCell + 27.9)) * 0.7 + 0.15;
            float dist = length(starLocal - starCenter);
            float starDot = smoothstep(0.14, 0.02, dist);
            float twinkle = 0.60 + 0.40 * sin(time * (1.6 + starRnd * 3.5) + starRnd * 50.0);
            spaceCol += float3(0.88, 0.94, 1.0) * starDot * twinkle * 0.85;
        }

        // Outer glowing blue atmospheric rim around the planet limb
        float closestDist = length(ro - rd * min(0.0, b));
        float haloFactor = exp(-max(0.0, closestDist - 1.0) * 11.5);
        float sunSideHalo = clamp(dot(normalize(-camForward + camRight * p.x * 0.4 + camUp * p.y * 0.4), sunDir) * 0.5 + 0.5, 0.25, 1.0);
        float3 haloColor = mix(float3(0.18, 0.38, 0.82), float3(0.38, 0.76, 1.0), sunSideHalo);

        if (disc < 0.0) {
            float3 col = spaceCol + haloColor * haloFactor * 0.78;
            return float4(col, 1.0);
        }

        float tHit = -b - sqrt(disc);
        float3 hitPos = ro + rd * tHit;
        float3 N = normalize(hitPos);

        float lat = asin(clamp(N.y, -1.0, 1.0));
        float lon = atan2(-N.z, N.x); // Matches P.z = -cos(lat)*sin(lon) so East (+lon) is RIGHT!

        // Equirectangular UV matching EarthAtlas CGContext (row 0 = -90°, Metal v=0 = +90°)
        float2 earthUV = float2(
            fract((lon / (2.0 * 3.14159265)) + 0.5),
            clamp(0.5 - (lat / 3.14159265), 0.002, 0.998)
        );

        float4 mapSample = atlas.sample(s, earthUV);
        float land = smoothstep(0.22, 0.68, mapSample.r);
        float cityGlow = mapSample.g;

        float terrainNoise = fbm(earthUV * float2(36.0, 18.0));
        // Fine sparkling urban pinpoint grid so night cities look like real NASA Black Marble lights
        float fineSparkle1 = smoothstep(0.54, 0.82, fbm(earthUV * float2(260.0, 130.0)));
        float fineSparkle2 = smoothstep(0.62, 0.90, noise2(earthUV * float2(520.0, 260.0)));
        float urbanTexture = mix(0.35, 1.0, fineSparkle1) + fineSparkle2 * 0.85;

        // Real-time astronomical solar illumination
        float sunDot = dot(N, sunDir);
        float dayMask = smoothstep(-0.10, 0.14, sunDot);
        float nightMask = smoothstep(0.10, -0.12, sunDot);
        float twilightBand = exp(-pow((sunDot + 0.01) / 0.10, 2.0));

        // --- DAY SIDE ---
        float3 oceanDay = mix(float3(0.05, 0.24, 0.54), float3(0.10, 0.42, 0.74), clamp(sunDot * 1.15, 0.0, 1.0));
        float aridFactor = exp(-pow((abs(lat) - 0.42) / 0.22, 2.0)) * smoothstep(0.35, 0.70, terrainNoise);
        float3 landDay = mix(
            mix(float3(0.12, 0.42, 0.25), float3(0.24, 0.54, 0.30), terrainNoise),
            float3(0.62, 0.52, 0.36),
            aridFactor * 0.65
        );
        float3 daySurface = mix(oceanDay, landDay, land) * (0.35 + 0.82 * max(0.0, sunDot));

        float3 V = normalize(-rd);
        float3 H = normalize(sunDir + V);
        float oceanSpec = pow(max(0.0, dot(N, H)), 32.0) * (1.0 - land) * dayMask * 0.50;
        daySurface += float3(1.0, 0.93, 0.80) * oceanSpec;

        // --- NIGHT SIDE (Satellite POV with crisp sparkling golden city lights!) ---
        float3 oceanNight = float3(0.020, 0.038, 0.088);
        float3 landNight = float3(0.052, 0.075, 0.130);
        float3 nightSurface = mix(oceanNight, landNight, land);

        float shimmer = 0.92 + 0.08 * sin(time * 2.2 + earthUV.x * 160.0 + earthUV.y * 95.0);
        float cityCore = pow(clamp(cityGlow, 0.0, 1.0), 1.35) * urbanTexture;
        float ruralTowns = smoothstep(0.76, 0.94, noise2(earthUV * float2(340.0, 170.0))) * land * 0.22;
        float lights = clamp(cityCore * 1.65 + cityGlow * 0.28 + ruralTowns, 0.0, 1.7);
        float3 lightTint = mix(float3(1.0, 0.56, 0.14), float3(1.0, 0.92, 0.62), clamp(cityCore, 0.0, 1.0));
        nightSurface += lightTint * lights * nightMask * shimmer * 1.25;

        // Combine day & night + warm golden-coral sunrise/sunset twilight scattering
        float3 surface = mix(nightSurface, daySurface, dayMask);
        float3 twilightCol = float3(1.0, 0.46, 0.22) * twilightBand * (0.55 + 0.30 * land);
        surface += twilightCol;

        // Real-time gently drifting satellite clouds
        float2 cloudUV = earthUV + float2(time * 0.0025, sin(time * 0.05) * 0.001);
        float clouds = smoothstep(0.50, 0.78, fbm(cloudUV * float2(14.0, 7.0)));
        float3 cloudColor = mix(float3(0.14, 0.20, 0.34), float3(0.95, 0.97, 1.0), dayMask)
            + float3(0.98, 0.56, 0.28) * twilightBand * 0.55;
        surface = mix(surface, cloudColor, clouds * (0.16 + 0.38 * dayMask));

        // Fresnel orbital atmospheric limb glow
        float fresnel = pow(1.0 - max(0.0, dot(N, V)), 2.8);
        float3 atmoCol = mix(float3(0.22, 0.48, 0.95), float3(0.42, 0.80, 1.0), dayMask)
            + float3(1.0, 0.50, 0.24) * twilightBand * 0.65;
        surface += atmoCol * fresnel * 0.95;

        // Glowing pulsing orbital beacon right at user's city (e.g., Bekasi!)
        float3 userVec = normalize(float3(
            cos(userLatRad) * cos(userLonRad),
            sin(userLatRad),
            -cos(userLatRad) * sin(userLonRad)
        ));
        float angDist = acos(clamp(dot(N, userVec), -1.0, 1.0));
        float pulse = 0.68 + 0.32 * sin(time * 3.0);
        float beaconCore = smoothstep(0.026, 0.006, angDist);
        float beaconRing = smoothstep(0.060, 0.036, angDist) * smoothstep(0.018, 0.036, angDist) * pulse;
        float3 beaconCol = mix(float3(1.0, 0.82, 0.34), float3(0.26, 0.95, 0.78), dayMask);
        surface += beaconCol * (beaconCore * 1.15 + beaconRing * 0.75);

        // Gentle readable scrim (strong enough for crisp white text, light enough so Earth shines clearly!)
        float scrimStrength = mix(0.24, 0.42, dayMask);
        float3 finalCol = mix(surface, float3(0.055, 0.078, 0.135), scrimStrength);

        return float4(finalCol, 1.0);
    }
    """
}
