import Foundation
import XCTest
@testable import PocketKit

final class FootageImportTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FootageImportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: temporaryDirectory)
    }

    func testCopiesVideosFromMountedVolumeRootAndIgnoresNonVideos() throws {
        let dcim = temporaryDirectory.appendingPathComponent("DCIM", isDirectory: true)
        let cameraFolder = dcim.appendingPathComponent("100MEDIA", isDirectory: true)
        let destination = temporaryDirectory.appendingPathComponent("Imported", isDirectory: true)
        try FileManager.default.createDirectory(at: cameraFolder, withIntermediateDirectories: true)
        try Data("mp4 data".utf8).write(to: cameraFolder.appendingPathComponent("DJI_0001.MP4"))
        try Data("mov data".utf8).write(to: cameraFolder.appendingPathComponent("DJI_0002.mov"))
        try Data("proxy data".utf8).write(to: cameraFolder.appendingPathComponent("DJI_0002.LRF"))
        try Data("photo data".utf8).write(to: cameraFolder.appendingPathComponent("DJI_0003.JPG"))

        let imported = try FootageImport.copy(from: temporaryDirectory, to: destination)

        XCTAssertEqual(imported.map(\.lastPathComponent), ["DJI_0001.MP4", "DJI_0002.LRF", "DJI_0002.mov"])
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("DJI_0001.MP4")), Data("mp4 data".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("DJI_0003.JPG").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: cameraFolder.appendingPathComponent("DJI_0001.MP4").path))
    }

    func testSkipsIdenticalExistingFileAndReportsDifferentNameConflictWithoutOverwriting() throws {
        let dcim = temporaryDirectory.appendingPathComponent("DCIM", isDirectory: true)
        let destination = temporaryDirectory.appendingPathComponent("Imported", isDirectory: true)
        try FileManager.default.createDirectory(at: dcim, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let sameSource = dcim.appendingPathComponent("same.mp4")
        let conflictSource = dcim.appendingPathComponent("conflict.mov")
        try Data("same bytes".utf8).write(to: sameSource)
        try Data("new bytes".utf8).write(to: conflictSource)
        try Data("same bytes".utf8).write(to: destination.appendingPathComponent("same.mp4"))
        let existingConflict = destination.appendingPathComponent("conflict.mov")
        try Data("keep these bytes".utf8).write(to: existingConflict)

        do {
            _ = try FootageImport.copy(from: dcim, to: destination)
            XCTFail("Expected a filename conflict")
        } catch FootageImportError.nameConflicts(let names) {
            XCTAssertEqual(names, ["conflict.mov"])
        }

        XCTAssertEqual(try Data(contentsOf: existingConflict), Data("keep these bytes".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sameSource.path))
        try FileManager.default.removeItem(at: existingConflict)
        XCTAssertEqual(try FootageImport.copy(from: dcim, to: destination).map(\.lastPathComponent), ["conflict.mov"])
    }

    func testDoesNotFollowSymbolicLinksInDCIM() throws {
        let dcim = temporaryDirectory.appendingPathComponent("DCIM", isDirectory: true)
        let outside = temporaryDirectory.appendingPathComponent("Outside", isDirectory: true)
        let destination = temporaryDirectory.appendingPathComponent("Imported", isDirectory: true)
        try FileManager.default.createDirectory(at: dcim, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let outsideVideo = outside.appendingPathComponent("outside.mp4")
        try Data("outside".utf8).write(to: outsideVideo)
        try FileManager.default.createSymbolicLink(at: dcim.appendingPathComponent("linked.mp4"), withDestinationURL: outsideVideo)
        try FileManager.default.createSymbolicLink(at: dcim.appendingPathComponent("LinkedFolder", isDirectory: true), withDestinationURL: outside)

        let imported = try FootageImport.copy(from: dcim, to: destination)

        XCTAssertTrue(imported.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("linked.mp4").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("outside.mp4").path))
        XCTAssertEqual(try Data(contentsOf: outsideVideo), Data("outside".utf8))
    }

    func testRejectsDestinationInsideSource() throws {
        let dcim = temporaryDirectory.appendingPathComponent("DCIM", isDirectory: true)
        let destination = dcim.appendingPathComponent("Imported", isDirectory: true)
        try FileManager.default.createDirectory(at: dcim, withIntermediateDirectories: true)

        XCTAssertThrowsError(try FootageImport.copy(from: dcim, to: destination)) { error in
            guard let importError = error as? FootageImportError,
                  case .sourceAndDestinationOverlap = importError else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }
}

extension FootageImportTests {
    func testTransmitterImportCopiesOnlyWAV() throws {
        let input = temporaryDirectory.appendingPathComponent("Mic")
        let out = temporaryDirectory.appendingPathComponent("Imports")
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try Data("fixture".utf8).write(to: input.appendingPathComponent("Take.WAV"))
        try Data().write(to: input.appendingPathComponent("Other.mov"))
        XCTAssertEqual(try FootageImport.copy(from: input, to: out, microphone:true).map(\.lastPathComponent),["Take.WAV"])
        XCTAssertTrue(try FootageImport.copy(from: input, to: out, microphone:true).isEmpty)
    }
}
