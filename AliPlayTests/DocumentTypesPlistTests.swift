import Foundation
import UniformTypeIdentifiers
import XCTest
@testable import AliPlay

final class DocumentTypesPlistTests: XCTestCase {
    private func appInfoDictionary() throws -> [String: Any] {
        // When running hosted unit tests, Bundle.main is the AliPlay app bundle.
        guard let info = Bundle.main.infoDictionary else {
            throw XCTSkip("App Info.plist unavailable in this test host")
        }
        return info
    }

    func testRequiredAppIdentityAndFilesSupportKeys() throws {
        let info = try appInfoDictionary()
        XCTAssertEqual(info["CFBundleIdentifier"] as? String, "com.ali.aliplay")
        XCTAssertEqual(info["LSSupportsOpeningDocumentsInPlace"] as? Bool, true)
        XCTAssertEqual(info["UIFileSharingEnabled"] as? Bool, true)

        let bgModes = info["UIBackgroundModes"] as? [String] ?? []
        XCTAssertTrue(bgModes.contains("audio"), "UIBackgroundModes must include audio")
    }

    func testAllRequiredVideoAndSubtitleExtensionsAreRegistered() throws {
        let info = try appInfoDictionary()
        let documentTypes = info["CFBundleDocumentTypes"] as? [[String: Any]] ?? []
        let importedTypes = info["UTImportedTypeDeclarations"] as? [[String: Any]] ?? []

        var registeredUTIs = Set<String>()
        for docType in documentTypes {
            XCTAssertEqual(docType["CFBundleTypeRole"] as? String, "Viewer")
            XCTAssertNotNil(docType["LSHandlerRank"] as? String)
            let contentTypes = docType["LSItemContentTypes"] as? [String] ?? []
            registeredUTIs.formUnion(contentTypes)
        }

        // Map imported UTI -> extensions
        var importedUTIExtensions: [String: [String]] = [:]
        for decl in importedTypes {
            guard let id = decl["UTTypeIdentifier"] as? String,
                  let tagSpec = decl["UTTypeTagSpecification"] as? [String: Any],
                  let exts = tagSpec["public.filename-extension"] as? [String] else {
                continue
            }
            importedUTIExtensions[id] = exts.map { $0.lowercased() }
        }

        // Collect every registered extension across both imported UTIs and system UTIs
        var registeredExtensions = Set<String>()
        for uti in registeredUTIs {
            if let exts = importedUTIExtensions[uti] {
                registeredExtensions.formUnion(exts)
            }
            if let sysType = UTType(uti),
               let tags = sysType.tags[.filenameExtension] {
                registeredExtensions.formUnion(tags.map { $0.lowercased() })
            }
        }

        // Explicit system UTI extension mappings guaranteed by iOS CoreTypes
        let knownSystemUTIExtensions: [String: [String]] = [
            "public.mpeg-4": ["mp4"],
            "com.apple.m4v-video": ["m4v"],
            "com.apple.quicktime-movie": ["mov"],
            "public.avi": ["avi"],
            "public.mpeg": ["mpg", "mpeg"],
            "public.3gpp": ["3gp"],
            "public.3gpp2": ["3g2"],
            "public.mpeg-2-transport-stream": ["ts"],
            "public.iso-image": ["iso"],
        ]
        for (uti, exts) in knownSystemUTIExtensions where registeredUTIs.contains(uti) {
            registeredExtensions.formUnion(exts)
        }

        for ext in MediaFormatRegistry.requiredVideoExtensions {
            XCTAssertTrue(
                registeredExtensions.contains(ext),
                "Required video extension .\(ext) is missing from CFBundleDocumentTypes/UTImportedTypeDeclarations"
            )
        }

        for ext in MediaFormatRegistry.subtitleExtensions {
            XCTAssertTrue(
                registeredExtensions.contains(ext),
                "Subtitle extension .\(ext) is missing from CFBundleDocumentTypes/UTImportedTypeDeclarations"
            )
        }
    }
}
