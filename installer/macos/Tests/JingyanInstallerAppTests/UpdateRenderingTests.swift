import AppKit
import JingyanInstallerCore
import SwiftUI
import XCTest
@testable import JingyanInstallerApp

@MainActor
final class UpdateRenderingTests: XCTestCase {
    func testAvailableAndDownloadingSettingsRenderBilinguallyInLightAndDark() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let bundle = try XCTUnwrap(Bundle(path: root.appendingPathComponent("Resources").path))
        let json = #"""
        {"tag_name":"v1.2.0","draft":false,"prerelease":false,
        "body":"Release notes are plain text.\nThis update improves repository support.","assets":[
        {"name":"Jingyan-1.2.0-macOS-universal.dmg","state":"uploaded","size":4,
        "browser_download_url":"https://github.com/rickvhc/jingyan/releases/download/v1.2.0/Jingyan-1.2.0-macOS-universal.dmg"}]}
        """#
        let release = try XCTUnwrap(ReleaseUpdate.available(data: Data(json.utf8), currentVersion: "0.1.0"))
        for language in [JingyanAppLanguage.english, .simplifiedChinese] {
            let defaultsName = "update-render-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
            defaults.set(language.rawValue, forKey: JingyanAppLanguage.storageKey)
            defer { defaults.removePersistentDomain(forName: defaultsName) }
            var continuation: CheckedContinuation<URL, Error>?
            let model = UpdateViewModel(currentVersion: "0.1.0", defaults: defaults,
                operations: UpdateOperations(check: { _ in release },
                download: { _, _, progress in
                    progress(0.45)
                    return try await withCheckedThrowingContinuation { continuation = $0 }
                }))
            await model.check()
            for state in ["available", "downloading"] {
                var download: Task<Void, Never>?
                if state == "downloading" {
                    download = Task { await model.download() }
                    while continuation == nil { await Task.yield() }
                }
                for scheme in [ColorScheme.light, .dark] {
                    let view = UpdateSettingsView(model: model, localizationBundle: bundle)
                        .defaultAppStorage(defaults).environment(\.locale, language.locale)
                        .environment(\.colorScheme, scheme)
                    try await render(view, scheme: scheme,
                                     name: "\(state)-\(language.rawValue)-\(scheme == .light ? "light" : "dark")")
                }
                if let download {
                    model.cancelDownload()
                    continuation?.resume(throwing: CancellationError())
                    await download.value
                }
            }
            for key in ["updates.install.hint", "updates.error.http", "updates.download", "updates.open",
                        "updates.available", "menu.check_updates", "settings.updates.title"] {
                XCTAssertNotEqual(language.localized(key, bundle: bundle), key)
            }
        }
    }

    private func render<Content: View>(_ content: Content, scheme: ColorScheme, name: String) async throws {
        let size = NSSize(width: 420, height: 900)
        let host = NSHostingView(rootView: content.frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: size.width, height: size.height),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil); window.close() }
        for _ in 0..<8 {
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
            window.layoutIfNeeded()
            host.layoutSubtreeIfNeeded()
        }
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertGreaterThanOrEqual(bitmap.pixelsWide, Int(size.width))
        if let output = ProcessInfo.processInfo.environment["JINGYAN_UPDATE_SNAPSHOT_DIR"] {
            let url = URL(fileURLWithPath: output).appendingPathComponent("task-4-\(name).png")
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
        }
    }
}
