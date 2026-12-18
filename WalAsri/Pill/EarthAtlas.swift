import CoreGraphics
import Foundation
import Metal
import ShalatCore

/// Generates a crisp 1024×512 equirectangular Earth map (R = land mask, G = satellite city lights)
/// completely offline in < 8ms, freed immediately when the expanded card closes.
enum EarthAtlas {
    static let width = 1024
    static let height = 512

    static func makeTexture(device: MTLDevice, userLocation: SavedLocation) -> MTLTexture? {
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        // 1. Continents & archipelagos -> RED channel
        ctx.setFillColor(red: 1.0, green: 0, blue: 0, alpha: 1)
        ctx.setShouldAntialias(true)
        for poly in continentPolygons {
            guard poly.count >= 3 else { continue }
            ctx.beginPath()
            ctx.move(to: project(lat: poly[0].0, lon: poly[0].1))
            for pt in poly.dropFirst() {
                ctx.addLine(to: project(lat: pt.0, lon: pt.1))
            }
            ctx.closePath()
            ctx.fillPath()
        }

        // 2. Fine, crisp satellite city-light corridors & urban nodes -> GREEN channel
        ctx.setBlendMode(.plusLighter)

        // Subtle urban highway corridors (e.g. Trans-Java Bekasi-Bandung-Semarang-Surabaya, Malay Peninsula, Nile, Honshu)
        ctx.setLineCap(.round)
        for corridor in urbanCorridors {
            guard corridor.points.count >= 2 else { continue }
            ctx.setStrokeColor(red: 0, green: corridor.intensity, blue: 0, alpha: 1)
            ctx.setLineWidth(corridor.widthPx)
            ctx.beginPath()
            ctx.move(to: project(lat: corridor.points[0].0, lon: corridor.points[0].1))
            for pt in corridor.points.dropFirst() {
                ctx.addLine(to: project(lat: pt.0, lon: pt.1))
            }
            ctx.strokePath()
        }

        for city in cityLightClusters {
            drawCityGlow(ctx: ctx, lat: city.lat, lon: city.lon, radiusPx: city.radius, intensity: city.intensity)
        }
        drawCityGlow(ctx: ctx, lat: userLocation.latitude, lon: userLocation.longitude, radiusPx: 5.0, intensity: 0.95)

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        tex.replace(
            region: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0,
            withBytes: pixels,
            bytesPerRow: bytesPerRow
        )
        return tex
    }

    private static func project(lat: Double, lon: Double) -> CGPoint {
        let x = ((lon + 180.0) / 360.0) * Double(width)
        let y = ((lat + 90.0) / 180.0) * Double(height)
        return CGPoint(x: x, y: y)
    }

    private static func drawCityGlow(ctx: CGContext, lat: Double, lon: Double, radiusPx: CGFloat, intensity: CGFloat) {
        let center = project(lat: lat, lon: lon)
        let colors = [
            CGColor(red: 0, green: intensity, blue: 0, alpha: 1),
            CGColor(red: 0, green: intensity * 0.35, blue: 0, alpha: 1),
            CGColor(red: 0, green: 0, blue: 0, alpha: 1)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.38, 1.0]) {
            ctx.drawRadialGradient(
                grad,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: radiusPx,
                options: []
            )
        }
    }

    private struct UrbanCorridor {
        let points: [(Double, Double)]
        let widthPx: CGFloat
        let intensity: CGFloat
    }

    private static let urbanCorridors: [UrbanCorridor] = [
        // Java urban belt (Jakarta - Bekasi - Cirebon - Semarang - Surabaya - Bali)
        UrbanCorridor(points: [(-6.18, 106.63), (-6.24, 107.00), (-6.72, 108.55), (-6.97, 110.42), (-7.25, 112.75), (-8.65, 115.22)], widthPx: 2.2, intensity: 0.42),
        UrbanCorridor(points: [(-6.24, 107.00), (-6.91, 107.61), (-7.80, 110.37), (-7.98, 112.63)], widthPx: 1.8, intensity: 0.35),
        // Malay Peninsula (Singapore - KL - Penang)
        UrbanCorridor(points: [(1.35, 103.82), (3.14, 101.69), (5.41, 100.33)], widthPx: 1.8, intensity: 0.42),
        // Japan Honshu corridor (Tokyo - Nagoya - Osaka - Fukuoka)
        UrbanCorridor(points: [(35.68, 139.65), (35.18, 136.91), (34.69, 135.50), (33.59, 130.40)], widthPx: 2.2, intensity: 0.55),
        // Nile River Valley (Cairo - Aswan)
        UrbanCorridor(points: [(31.20, 29.92), (30.04, 31.24), (27.18, 31.18), (24.09, 32.90)], widthPx: 1.8, intensity: 0.48),
        // US East Coast Megalopolis (Boston - NYC - Philadelphia - DC)
        UrbanCorridor(points: [(42.36, -71.06), (40.71, -74.01), (39.95, -75.16), (38.91, -77.04)], widthPx: 2.4, intensity: 0.50),
        // China East Coast (Beijing - Shanghai - Hong Kong)
        UrbanCorridor(points: [(39.90, 116.40), (36.65, 117.00), (31.23, 121.47), (26.07, 119.30), (22.32, 114.17)], widthPx: 2.2, intensity: 0.42),
        // Ganges Plain (Delhi - Lucknow - Kolkata)
        UrbanCorridor(points: [(28.61, 77.21), (26.85, 80.95), (25.32, 82.97), (22.57, 88.36)], widthPx: 2.2, intensity: 0.40)
    ]

    // MARK: - Simplified Real Earth Continent & Archipelago Polygons (lat, lon)

    private static let continentPolygons: [[(Double, Double)]] = [
        // Sumatra
        [(5.5, 95.3), (3.8, 98.5), (1.0, 102.5), (-1.5, 104.5), (-5.8, 105.7), (-5.5, 104.0), (-2.0, 100.8), (2.0, 97.5)],
        // Java
        [(-5.9, 105.9), (-6.1, 107.2), (-6.7, 108.6), (-6.9, 110.5), (-7.0, 112.7), (-8.1, 114.4), (-8.5, 113.8), (-8.2, 111.0), (-7.7, 108.2), (-7.0, 106.2)],
        // Bali & Nusa Tenggara
        [(-8.1, 114.6), (-8.3, 115.6), (-8.7, 115.2)],
        [(-8.3, 116.0), (-8.5, 119.0), (-8.9, 118.6), (-8.8, 116.1)],
        [(-8.4, 120.0), (-8.5, 123.5), (-9.0, 123.0), (-8.9, 120.2)],
        [(-9.2, 123.5), (-8.5, 127.0), (-9.5, 126.2), (-10.2, 123.6)],
        // Kalimantan (Borneo)
        [(6.8, 116.8), (5.5, 118.8), (1.2, 118.9), (-3.5, 116.2), (-3.4, 111.8), (-1.0, 109.3), (1.8, 109.7), (4.5, 114.0)],
        // Sulawesi
        [(1.5, 124.8), (0.6, 120.8), (-1.5, 119.3), (-5.4, 119.5), (-5.0, 122.4), (-2.5, 121.6), (-0.8, 123.0), (1.2, 125.2)],
        // Papua / New Guinea
        [(-1.0, 131.0), (-1.5, 136.0), (-3.0, 141.0), (-6.0, 147.5), (-10.2, 150.5), (-9.0, 143.0), (-8.0, 138.0), (-4.5, 134.5), (-2.5, 132.0)],
        // Mainland Asia & Southeast Asia
        [(1.3, 103.8), (3.0, 101.4), (7.5, 99.5), (13.5, 100.5), (10.5, 104.5), (9.0, 105.8), (12.0, 109.2), (17.0, 107.2), (21.0, 108.0),
         (22.5, 114.2), (25.0, 119.5), (31.2, 121.8), (35.5, 119.8), (39.5, 118.0), (40.5, 124.0), (35.0, 129.0), (42.5, 131.0), (46.0, 138.0),
         (53.0, 141.0), (60.0, 165.0), (66.0, 179.0), (70.0, 160.0), (72.5, 125.0), (74.0, 100.0), (70.0, 68.0), (68.0, 42.0), (62.0, 30.0),
         (55.0, 21.0), (48.0, 15.0), (44.0, 28.0), (41.0, 29.0), (37.0, 27.0), (36.5, 36.0), (31.5, 34.5), (29.5, 35.0), (20.0, 40.5),
         (12.8, 43.5), (15.5, 52.0), (22.5, 59.8), (26.0, 56.0), (29.5, 48.5), (25.5, 57.5), (25.0, 66.5), (22.0, 69.0), (16.0, 73.5),
         (8.2, 77.5), (13.0, 80.3), (22.0, 89.0), (20.5, 92.8), (16.2, 95.0), (16.0, 97.6), (10.0, 98.5), (6.0, 100.3), (2.2, 102.2)],
        // Philippines
        [(18.4, 121.0), (14.5, 120.9), (12.8, 124.0), (9.5, 125.8), (6.5, 126.0), (7.0, 122.0), (10.5, 122.5), (14.0, 122.5)],
        // Taiwan & Japan
        [(25.2, 121.5), (22.0, 120.8), (22.5, 121.2)],
        [(31.5, 130.5), (34.0, 135.5), (35.7, 140.5), (40.5, 141.5), (44.5, 145.0), (43.0, 140.5), (38.0, 138.8), (35.0, 132.0)],
        // Sri Lanka
        [(9.6, 80.0), (6.0, 80.5), (7.5, 81.8)],
        // Australia & New Zealand
        [(-12.5, 131.0), (-12.5, 136.5), (-15.5, 136.0), (-11.0, 142.5), (-19.0, 146.8), (-27.5, 153.2), (-37.5, 150.0),
         (-38.0, 140.5), (-32.0, 132.5), (-34.8, 115.2), (-22.0, 114.0), (-16.0, 123.5)],
        [(-35.0, 173.5), (-41.3, 175.0), (-46.5, 167.5), (-41.5, 172.0)],
        // Africa
        [(37.0, 10.0), (32.5, 15.0), (31.2, 32.3), (22.0, 36.8), (11.5, 43.2), (11.8, 51.2), (2.0, 45.3), (-4.0, 39.7),
         (-15.0, 40.5), (-26.0, 32.8), (-34.5, 20.0), (-33.5, 18.0), (-17.5, 11.8), (-6.0, 12.2), (4.0, 9.5), (5.0, -4.0),
         (11.0, -15.5), (15.0, -17.4), (28.0, -13.0), (35.8, -5.8), (36.8, 3.0)],
        // Madagascar
        [(-12.5, 49.3), (-25.2, 47.0), (-25.0, 44.0), (-15.5, 46.5)],
        // Europe
        [(36.0, -5.5), (38.8, -9.3), (43.5, -9.0), (48.0, -4.5), (51.0, 2.0), (54.0, 8.5), (57.5, 10.5), (54.5, 18.5),
         (48.0, 16.0), (45.5, 13.5), (40.5, 18.0), (38.0, 15.5), (44.0, 8.5), (43.0, 3.0), (39.5, -0.3)],
        [(58.0, 5.5), (62.5, 6.0), (70.5, 24.0), (69.5, 31.0), (60.5, 28.0), (60.0, 19.0), (55.5, 13.0)],
        // Great Britain & Ireland
        [(50.2, -5.2), (51.5, 1.4), (55.8, -1.8), (58.6, -3.2), (57.0, -6.0), (53.3, -4.5)],
        [(51.5, -9.5), (55.2, -7.0), (53.4, -6.1), (52.0, -7.8)],
        // Greenland
        [(60.0, -44.0), (68.0, -28.0), (81.5, -18.0), (82.0, -48.0), (72.0, -56.0), (64.0, -52.0)],
        // North America
        [(70.0, -162.0), (60.0, -165.0), (59.0, -138.0), (49.0, -125.0), (32.5, -117.0), (23.0, -106.0), (16.0, -94.0),
         (8.5, -79.5), (15.5, -83.5), (21.0, -87.0), (21.5, -97.5), (29.5, -95.0), (30.0, -84.0), (25.2, -80.2),
         (35.0, -75.5), (41.0, -70.0), (47.0, -60.0), (53.0, -55.5), (60.0, -64.5), (64.0, -82.0), (70.0, -95.0), (70.5, -135.0)],
        // South America
        [(11.0, -75.0), (10.5, -62.0), (1.0, -50.0), (-5.8, -35.2), (-23.0, -43.0), (-35.0, -56.5), (-54.5, -68.0),
         (-46.0, -75.0), (-18.0, -70.5), (-5.0, -81.2), (5.0, -77.5)]
    ]

    // MARK: - Crisp Satellite City-Light Nodes (tight radii on 1024×512)

    private struct CityLight {
        let lat: Double
        let lon: Double
        let radius: CGFloat
        let intensity: CGFloat
    }

    private static let cityLightClusters: [CityLight] = [
        // Indonesia — Jabodetabek & Java
        CityLight(lat: -6.21, lon: 106.85, radius: 5.5, intensity: 1.0),
        CityLight(lat: -6.24, lon: 107.00, radius: 4.5, intensity: 0.95), // Bekasi
        CityLight(lat: -6.91, lon: 107.61, radius: 4.2, intensity: 0.85), // Bandung
        CityLight(lat: -6.72, lon: 108.55, radius: 3.0, intensity: 0.65), // Cirebon
        CityLight(lat: -6.97, lon: 110.42, radius: 4.0, intensity: 0.78), // Semarang
        CityLight(lat: -7.80, lon: 110.37, radius: 3.8, intensity: 0.80), // Yogyakarta
        CityLight(lat: -7.25, lon: 112.75, radius: 5.0, intensity: 0.92), // Surabaya
        CityLight(lat: -7.98, lon: 112.63, radius: 3.2, intensity: 0.70), // Malang
        CityLight(lat: -8.67, lon: 115.21, radius: 3.5, intensity: 0.76), // Denpasar
        // Sumatra, Kalimantan, Sulawesi
        CityLight(lat: 3.60, lon: 98.67, radius: 4.0, intensity: 0.80),   // Medan
        CityLight(lat: -2.99, lon: 104.76, radius: 3.2, intensity: 0.68), // Palembang
        CityLight(lat: -5.42, lon: 105.26, radius: 3.0, intensity: 0.64), // Lampung
        CityLight(lat: 0.51, lon: 101.45, radius: 3.0, intensity: 0.60),  // Pekanbaru
        CityLight(lat: -1.26, lon: 116.83, radius: 3.2, intensity: 0.66), // Balikpapan
        CityLight(lat: -3.32, lon: 114.59, radius: 3.2, intensity: 0.64), // Banjarmasin
        CityLight(lat: -5.14, lon: 119.43, radius: 3.8, intensity: 0.78), // Makassar
        CityLight(lat: 1.48, lon: 124.84, radius: 2.8, intensity: 0.56),  // Manado
        // Southeast Asia
        CityLight(lat: 1.35, lon: 103.82, radius: 5.2, intensity: 1.0),   // Singapore
        CityLight(lat: 3.14, lon: 101.69, radius: 4.8, intensity: 0.92),  // Kuala Lumpur
        CityLight(lat: 5.41, lon: 100.33, radius: 3.2, intensity: 0.70),  // Penang
        CityLight(lat: 13.75, lon: 100.50, radius: 5.5, intensity: 0.95), // Bangkok
        CityLight(lat: 10.82, lon: 106.63, radius: 4.8, intensity: 0.86), // Ho Chi Minh
        CityLight(lat: 21.03, lon: 105.85, radius: 4.2, intensity: 0.80), // Hanoi
        CityLight(lat: 14.60, lon: 120.98, radius: 5.0, intensity: 0.92), // Manila
        // East Asia
        CityLight(lat: 22.32, lon: 114.17, radius: 5.8, intensity: 1.0),  // Hong Kong / Shenzhen
        CityLight(lat: 25.03, lon: 121.56, radius: 4.5, intensity: 0.90), // Taipei
        CityLight(lat: 31.23, lon: 121.47, radius: 6.2, intensity: 1.0),  // Shanghai
        CityLight(lat: 39.90, lon: 116.40, radius: 6.2, intensity: 1.0),  // Beijing
        CityLight(lat: 37.56, lon: 126.97, radius: 5.5, intensity: 0.96), // Seoul
        CityLight(lat: 35.68, lon: 139.65, radius: 6.2, intensity: 1.0),  // Tokyo
        CityLight(lat: 34.69, lon: 135.50, radius: 5.0, intensity: 0.90), // Osaka
        // South Asia
        CityLight(lat: 28.61, lon: 77.21, radius: 6.2, intensity: 0.96),  // Delhi
        CityLight(lat: 19.08, lon: 72.88, radius: 5.5, intensity: 0.92),  // Mumbai
        CityLight(lat: 12.97, lon: 77.59, radius: 4.8, intensity: 0.86),  // Bengaluru
        CityLight(lat: 22.57, lon: 88.36, radius: 5.0, intensity: 0.88),  // Kolkata
        CityLight(lat: 24.86, lon: 67.00, radius: 4.6, intensity: 0.82),  // Karachi
        CityLight(lat: 31.52, lon: 74.36, radius: 4.8, intensity: 0.84),  // Lahore
        // Middle East
        CityLight(lat: 21.42, lon: 39.83, radius: 4.8, intensity: 0.96),  // Makkah / Jeddah
        CityLight(lat: 24.47, lon: 39.61, radius: 3.8, intensity: 0.84),  // Madinah
        CityLight(lat: 24.71, lon: 46.67, radius: 5.0, intensity: 0.92),  // Riyadh
        CityLight(lat: 25.20, lon: 55.27, radius: 5.5, intensity: 1.0),   // Dubai
        CityLight(lat: 25.29, lon: 51.53, radius: 4.0, intensity: 0.88),  // Doha
        CityLight(lat: 30.04, lon: 31.24, radius: 5.8, intensity: 0.98),  // Cairo
        CityLight(lat: 33.31, lon: 44.36, radius: 4.2, intensity: 0.80),  // Baghdad
        CityLight(lat: 35.69, lon: 51.39, radius: 4.8, intensity: 0.88),  // Tehran
        CityLight(lat: 41.01, lon: 28.98, radius: 5.2, intensity: 0.94),  // Istanbul
        // Europe
        CityLight(lat: 51.51, lon: -0.13, radius: 5.8, intensity: 1.0),   // London
        CityLight(lat: 48.86, lon: 2.35, radius: 5.5, intensity: 0.96),   // Paris
        CityLight(lat: 52.37, lon: 4.90, radius: 5.5, intensity: 0.95),   // Benelux
        CityLight(lat: 52.52, lon: 13.40, radius: 4.8, intensity: 0.88),  // Berlin
        CityLight(lat: 45.46, lon: 9.19, radius: 5.2, intensity: 0.92),   // Milan
        CityLight(lat: 40.42, lon: -3.70, radius: 4.8, intensity: 0.88),  // Madrid
        CityLight(lat: 55.75, lon: 37.62, radius: 5.8, intensity: 0.95),  // Moscow
        // Africa & Australia
        CityLight(lat: 6.52, lon: 3.38, radius: 4.2, intensity: 0.78),    // Lagos
        CityLight(lat: -26.20, lon: 28.05, radius: 4.8, intensity: 0.85), // Johannesburg
        CityLight(lat: -33.87, lon: 151.21, radius: 4.8, intensity: 0.90),// Sydney
        CityLight(lat: -37.81, lon: 144.96, radius: 4.5, intensity: 0.86),// Melbourne
        CityLight(lat: -31.95, lon: 115.86, radius: 3.5, intensity: 0.72),// Perth
        // Americas
        CityLight(lat: 40.71, lon: -74.01, radius: 6.5, intensity: 1.0),  // NYC
        CityLight(lat: 41.88, lon: -87.63, radius: 5.5, intensity: 0.90), // Chicago
        CityLight(lat: 34.05, lon: -118.24, radius: 5.8, intensity: 0.96),// Los Angeles
        CityLight(lat: 37.77, lon: -122.42, radius: 4.8, intensity: 0.88),// San Francisco
        CityLight(lat: 29.76, lon: -95.37, radius: 4.8, intensity: 0.88), // Houston
        CityLight(lat: 19.43, lon: -99.13, radius: 5.5, intensity: 0.92), // Mexico City
        CityLight(lat: -23.55, lon: -46.63, radius: 5.5, intensity: 0.92),// São Paulo
        CityLight(lat: -34.60, lon: -58.38, radius: 4.8, intensity: 0.88) // Buenos Aires
    ]
}
