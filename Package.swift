// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Waqtu",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "ShalatCore", targets: ["ShalatCore"]),
        .executable(name: "Waqtu", targets: ["Waqtu"])
    ],
    dependencies: [
        .package(url: "https://github.com/batoulapps/adhan-swift.git", exact: "1.5.0")
    ],
    targets: [
        .target(
            name: "ShalatCore",
            dependencies: [
                .product(name: "Adhan", package: "adhan-swift")
            ],
            path: "ShalatCore/Sources/ShalatCore"
        ),
        .executableTarget(
            name: "Waqtu",
            dependencies: ["ShalatCore"],
            path: "Waqtu",
            exclude: [
                "Waqtu.entitlements",
                "Info.plist",
                "PrivacyInfo.xcprivacy"
            ],
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("MapKit"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Carbon"),
                .linkedFramework("Metal"),
                .linkedFramework("QuartzCore")
            ]
        ),
        .executableTarget(
            name: "ShalatCoreTestRunner",
            dependencies: ["ShalatCore"],
            path: "ShalatCore/Tests/ShalatCoreTestRunner"
        ),
        .testTarget(
            name: "ShalatCoreTests",
            dependencies: ["ShalatCore"],
            path: "ShalatCore/Tests/ShalatCoreTests"
        )
    ]
)
