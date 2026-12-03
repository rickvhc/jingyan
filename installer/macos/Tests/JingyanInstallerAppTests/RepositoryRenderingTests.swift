import AppKit
import SwiftUI
import XCTest
@testable import JingyanInstallerApp
@testable import JingyanInstallerCore

@MainActor
final class RepositoryRenderingTests: XCTestCase {
    func testFeedbackBackgroundHugsContentAndWrapsWithinAvailableWidth() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let bundle = try XCTUnwrap(Bundle(path: root.appendingPathComponent("Resources").path))
        let fixture = try LibraryBridgeFixture()
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        let failedFixture = try LibraryBridgeFixture(startupFails: true)
        defer { failedFixture.dispose() }
        let failedModel = RepositoryViewModel(bridge: failedFixture.bridge)
        await failedModel.startup()
        for language in [JingyanAppLanguage.english, .simplifiedChinese] {
            let suite = "feedback-render-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defaults.set(language.rawValue, forKey: JingyanAppLanguage.storageKey)
            defer { defaults.removePersistentDomain(forName: suite) }
            for scheme in [ColorScheme.light, .dark] {
                var shortHeight: CGFloat = 0
                for (name, payload, width) in [
                    ("short", #"{"pushed":true}"#, 800.0),
                    ("error", #"{"pushed":false}"#, 800.0),
                    ("long", #"{"pushed":false,"warning":"bridge_timeout"}"#, 800.0),
                    ("narrow", #"{"pushed":false,"warning":"bridge_timeout"}"#, 280.0)
                ] {
                    model.clearFeedback()
                    let receipt = try JSONDecoder().decode(PersonalLibraryReceipt.self, from: Data(payload.utf8))
                    await model.externalImportCompleted(receipt)
                    let view = Color(red: 1, green: 0, blue: 1)
                        .modifier(RepositoryFeedback(model: name == "error" ? failedModel : model,
                                                     show: true, localizationBundle: bundle))
                        .defaultAppStorage(defaults).environment(\.locale, language.locale)
                        .environment(\.colorScheme, scheme)
                    let suffix = "\(language.rawValue)-\(scheme == .light ? "light" : "dark")"
                    let bitmap = try await render(view, size: NSSize(width: width, height: 400),
                        scheme: scheme, name: "feedback-\(name)-\(suffix)")
                    let bounds = try feedbackBounds(bitmap, width: width)
                    XCTAssertEqual(bounds.minX, 16, accuracy: 2)
                    XCTAssertLessThanOrEqual(bounds.width, min(500, width - 32) + 2)
                    if name == "short" {
                        XCTAssertLessThan(bounds.width, 450, "Short feedback must not paint a 500pt card")
                        shortHeight = bounds.height
                    } else if name == "error" {
                        XCTAssertLessThan(bounds.width, 499, "Git error feedback must not fill unused width")
                    } else {
                        XCTAssertGreaterThan(bounds.height, shortHeight, "Long feedback must wrap")
                    }
                }
                model.clearFeedback()
                XCTAssertNil(model.error)
                XCTAssertNil(model.noticeKey)
            }
        }
    }

    private func feedbackBounds(_ bitmap: NSBitmapImageRep, width: CGFloat) throws -> CGRect {
        let baseline = try XCTUnwrap(bitmap.colorAt(x: 0, y: 0)?.usingColorSpace(.deviceRGB))
        var left = bitmap.pixelsWide
        var right = -1
        var top = bitmap.pixelsHigh
        var bottom = -1
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if abs(color.redComponent - baseline.redComponent) > 0.08
                    || abs(color.greenComponent - baseline.greenComponent) > 0.08
                    || abs(color.blueComponent - baseline.blueComponent) > 0.08 {
                    left = min(left, x); right = max(right, x)
                    top = min(top, y); bottom = max(bottom, y)
                }
            }
        }
        XCTAssertGreaterThan(right, left, "Feedback must be visible")
        let scale = CGFloat(bitmap.pixelsWide) / width
        return CGRect(x: CGFloat(left) / scale, y: CGFloat(top) / scale,
                      width: CGFloat(right - left + 1) / scale, height: CGFloat(bottom - top + 1) / scale)
    }

    func testRepositorySettingsAndConsentRenderInBothLanguagesAndAppearances() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let bundle = try XCTUnwrap(Bundle(path: root.appendingPathComponent("Resources").path))
        let fixture = try LibraryBridgeFixture()
        defer { fixture.dispose() }
        let model = RepositoryViewModel(bridge: fixture.bridge)
        await model.refresh()
        let review: PersonalLibraryPushPreview = try await fixture.bridge.call("push_preview")
        let request = RepositoryConsent(choice: .push(review, allowRemember: true))
        let browser = RepositoryBrowserModel(bridge: fixture.bridge)
        await browser.browse("https://example.invalid/personal-library.git")
        let package = try XCTUnwrap(browser.result?.packages.first)
        await browser.inspect(package)
        browser.selection = [package.path]
        for language in [JingyanAppLanguage.english, .simplifiedChinese] {
            let defaultsName = "repository-render-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
            defaults.set(language.rawValue, forKey: JingyanAppLanguage.storageKey)
            defer { defaults.removePersistentDomain(forName: defaultsName) }
            for scheme in [ColorScheme.light, .dark] {
                let suffix = "\(language.rawValue)-\(scheme == .light ? "light" : "dark")"
                let settings = RepositorySettingsView(model: model, localizationBundle: bundle)
                    .defaultAppStorage(defaults).environment(\.locale, language.locale)
                    .environment(\.colorScheme, scheme)
                    .background(JingyanSurfaceStyle.contentBackground)
                try await render(settings, size: NSSize(width: 360, height: 900),
                                 scheme: scheme, name: "repositories-" + suffix)
                let consent = RepositoryConsentSheet(request: request, model: model, localizationBundle: bundle)
                    .defaultAppStorage(defaults).environment(\.locale, language.locale)
                    .environment(\.colorScheme, scheme)
                try await render(consent, size: NSSize(width: 548, height: 520),
                                 scheme: scheme, name: "push-" + suffix)
                let disconnect = RepositoryConsentSheet(request: RepositoryConsent(choice: .disconnect),
                    model: model, localizationBundle: bundle)
                    .defaultAppStorage(defaults).environment(\.locale, language.locale)
                    .environment(\.colorScheme, scheme)
                try await render(disconnect, size: NSSize(width: 520, height: 280),
                                 scheme: scheme, name: "disconnect-" + suffix)
                let setup = RepositoryConsentSheet(request: RepositoryConsent(choice: .setup), model: model,
                    localizationBundle: bundle)
                    .defaultAppStorage(defaults).environment(\.locale, language.locale)
                    .environment(\.colorScheme, scheme)
                try await render(setup, size: NSSize(width: 520, height: 280), scheme: scheme,
                                 name: "setup-" + suffix)
                let browse = RepositoryBrowserView(model: browser, availableForImport: true,
                    onClose: {}, onImported: { _ in }, localizationBundle: bundle)
                    .defaultAppStorage(defaults).environment(\.locale, language.locale)
                    .environment(\.colorScheme, scheme)
                try await render(browse, size: NSSize(width: 780, height: 620), scheme: scheme,
                                 name: "browse-" + suffix)
                for key in ["settings.repositories.title", "repositories.privacy", "library.settings.auto_push",
                            "library.setup.title", "library.browse.title", "library.error.update_recovery_required",
                            "library.settings.disconnect", "library.disconnect.title", "library.disconnect.hint",
                            "library.disconnect.confirm", "library.disconnect.complete"] {
                    XCTAssertNotEqual(language.localized(key, bundle: bundle), key)
                }
            }
        }
    }

    @discardableResult
    private func render<Content: View>(_ content: Content, size: NSSize,
                                      scheme: ColorScheme, name: String) async throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: content.frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: size.width, height: size.height),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil); window.close() }
        try await Task.sleep(nanoseconds: 150_000_000)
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
        XCTAssertGreaterThanOrEqual(bitmap.pixelsHigh, Int(size.height))
        if let output = ProcessInfo.processInfo.environment["JINGYAN_REPOSITORY_SNAPSHOT_DIR"] {
            let url = URL(fileURLWithPath: output).appendingPathComponent("task-2-\(name).png")
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
        }
        return bitmap
    }
}
