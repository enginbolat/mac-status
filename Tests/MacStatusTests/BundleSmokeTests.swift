import AppKit
import Foundation
import ImageIO
import Testing

private struct ProcessOutput {
    let status: Int32
    let stdout: String
    let stderr: String
}

private func runSubprocess(
    executableURL: URL,
    arguments: [String],
    environment: [String: String]? = nil
) throws -> ProcessOutput {
    let process = Process()
    process.executableURL = executableURL
    process.arguments = arguments
    if let environment {
        var merged = ProcessInfo.processInfo.environment
        for (key, value) in environment {
            merged[key] = value
        }
        process.environment = merged
    }

    let outPipe = Pipe()
    let errPipe = Pipe()
    process.standardOutput = outPipe
    process.standardError = errPipe

    try process.run()
    process.waitUntilExit()

    let stdoutData = outPipe.fileHandleForReading.readDataToEndOfFile()
    let stderrData = errPipe.fileHandleForReading.readDataToEndOfFile()

    return ProcessOutput(
        status: process.terminationStatus,
        stdout: String(decoding: stdoutData, as: UTF8.self),
        stderr: String(decoding: stderrData, as: UTF8.self)
    )
}

private func repoRootURL() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // MacStatusTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // repo root
}

@Suite("App Icon & Bundle Smoke Verification")
struct BundleSmokeTests {
    @Test("Headless icon generator renders all 10 PNGs and valid ICNS")
    func headlessIconGenerationProducesValidIconsetAndICNS() throws {
        let root = repoRootURL()
        let scriptURL = root.appending(path: "scripts/generate_icon.swift")
        #expect(FileManager.default.fileExists(atPath: scriptURL.path))

        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "MacStatusIconTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        let iconsetURL = tempDir.appending(path: "AppIcon.iconset", directoryHint: .isDirectory)
        let directICNSURL = tempDir.appending(path: "AppIcon-direct.icns")
        let iconutilICNSURL = tempDir.appending(path: "AppIcon-iconutil.icns")
        let swiftCacheURL = tempDir.appending(path: "swift-module-cache", directoryHint: .isDirectory)
        let clangCacheURL = tempDir.appending(path: "clang-module-cache", directoryHint: .isDirectory)

        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: swiftCacheURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: clangCacheURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let genResult = try runSubprocess(
            executableURL: URL(fileURLWithPath: "/usr/bin/swift"),
            arguments: [
                "-module-cache-path", swiftCacheURL.path,
                scriptURL.path,
                iconsetURL.path,
                "--icns", directICNSURL.path,
            ],
            environment: ["CLANG_MODULE_CACHE_PATH": clangCacheURL.path]
        )
        #expect(genResult.status == 0, "generate_icon.swift failed: \(genResult.stderr)")

        let expectedDimensions: [(String, Int)] = [
            ("icon_16x16.png", 16),
            ("icon_16x16@2x.png", 32),
            ("icon_32x32.png", 32),
            ("icon_32x32@2x.png", 64),
            ("icon_128x128.png", 128),
            ("icon_128x128@2x.png", 256),
            ("icon_256x256.png", 256),
            ("icon_256x256@2x.png", 512),
            ("icon_512x512.png", 512),
            ("icon_512x512@2x.png", 1024),
        ]

        for (filename, expectedPx) in expectedDimensions {
            let pngURL = iconsetURL.appending(path: filename)
            #expect(FileManager.default.fileExists(atPath: pngURL.path), "Missing \(filename)")

            let source = CGImageSourceCreateWithURL(pngURL as CFURL, nil)
            #expect(source != nil, "Unreadable PNG \(filename)")
            if let source,
               let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                let width = props[kCGImagePropertyPixelWidth] as? Int
                let height = props[kCGImagePropertyPixelHeight] as? Int
                #expect(width == expectedPx, "\(filename) width \(String(describing: width)) != \(expectedPx)")
                #expect(height == expectedPx, "\(filename) height \(String(describing: height)) != \(expectedPx)")
            } else {
                Issue.record("Missing image properties for \(filename)")
            }
        }

        // Try iconutil when permitted; otherwise validate direct ICNS container
        let iconutilResult = try runSubprocess(
            executableURL: URL(fileURLWithPath: "/usr/bin/iconutil"),
            arguments: ["-c", "icns", iconsetURL.path, "-o", iconutilICNSURL.path]
        )
        let icnsToVerify = iconutilResult.status == 0 ? iconutilICNSURL : directICNSURL
        let icnsData = try Data(contentsOf: icnsToVerify)
        #expect(icnsData.count > 1024)
        #expect(Array(icnsData.prefix(4)) == [0x69, 0x63, 0x6E, 0x73]) // "icns"

        let decodedIcon = NSImage(contentsOf: icnsToVerify)
        #expect(decodedIcon != nil)
        #expect((decodedIcon?.representations.isEmpty == false))
    }

    @Test("Assembled MacStatus.app passes Info.plist, icon, codesign, and --smoke-test checks")
    func assembledAppBundleMatchesContractAndPassesSmokeTest() throws {
        let root = repoRootURL()
        let appURL = root.appending(path: "build/MacStatus.app", directoryHint: .isDirectory)
        let requireBundle = ProcessInfo.processInfo.environment["MACSTATUS_REQUIRE_BUNDLE"] == "1"
        let bundleExists = FileManager.default.fileExists(atPath: appURL.path)

        if !requireBundle && !bundleExists {
            return
        }

        #expect(bundleExists, "Expected assembled bundle at \(appURL.path)")

        let contentsURL = appURL.appending(path: "Contents", directoryHint: .isDirectory)
        let plistURL = contentsURL.appending(path: "Info.plist")
        let executableURL = contentsURL.appending(path: "MacOS/MacStatus")
        let icnsURL = contentsURL.appending(path: "Resources/AppIcon.icns")

        #expect(FileManager.default.fileExists(atPath: plistURL.path))
        #expect(FileManager.default.isExecutableFile(atPath: executableURL.path))
        #expect(FileManager.default.fileExists(atPath: icnsURL.path))

        let plistData = try Data(contentsOf: plistURL)
        let plist = try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        #expect(plist != nil)
        #expect(plist?["CFBundleExecutable"] as? String == "MacStatus")
        #expect(plist?["CFBundleIdentifier"] as? String == "com.enginbolat.macstatus")
        #expect(plist?["CFBundleName"] as? String == "MacStatus")
        #expect(plist?["CFBundlePackageType"] as? String == "APPL")
        #expect(plist?["CFBundleIconFile"] as? String == "AppIcon")
        #expect(plist?["LSUIElement"] as? Bool == true)
        #expect(plist?["NSHighResolutionCapable"] as? Bool == true)

        let icnsData = try Data(contentsOf: icnsURL)
        #expect(icnsData.count > 1024)
        #expect(Array(icnsData.prefix(4)) == [0x69, 0x63, 0x6E, 0x73])
        let decodedIcon = NSImage(contentsOf: icnsURL)
        #expect(decodedIcon != nil)
        #expect((decodedIcon?.representations.isEmpty == false))

        let codesignResult = try runSubprocess(
            executableURL: URL(fileURLWithPath: "/usr/bin/codesign"),
            arguments: ["--verify", "--verbose", appURL.path]
        )
        #expect(
            codesignResult.status == 0,
            "codesign --verify failed: \(codesignResult.stderr)"
        )

        let smokeResult = try runSubprocess(
            executableURL: executableURL,
            arguments: ["--smoke-test"]
        )
        #expect(
            smokeResult.status == 0,
            "MacStatus --smoke-test failed (status \(smokeResult.status)): \(smokeResult.stderr)"
        )
    }
}
