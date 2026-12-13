import XCTest
@testable import Platine

@MainActor
final class GalleryTests: XCTestCase {
    func testEveryDeviceHasAThumbnail() throws {
        let renders = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("renders")
        for style in DesktopStyle.allCases where style.hasFinish {
            let image = try XCTUnwrap(DeviceThumbnails.image(style, finish: .walnut), style.rawValue)
            if FileManager.default.fileExists(atPath: renders.path), let data = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) {
                try png.write(to: renders.appendingPathComponent("vignette-\(style.rawValue).png"))
            }
        }
    }
}
