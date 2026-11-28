// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Gauge",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Gauge",
            path: "Sources/Gauge",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
