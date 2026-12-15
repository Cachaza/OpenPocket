import Foundation
import AVFoundation

// One newest SD entry only. No playback mode switch or delete requests.
// See Osmo Client §9 for the manifest, and docs/standalone.md for receipts.
public struct PocketClip: Sendable {
    public let name: String
    public let size: Int64
    let path: String
    public let duration: Int

    static func request(counter: UInt16) -> [UInt8] {
        let le = [UInt8(truncatingIfNeeded: counter), UInt8(counter >> 8)]
        // Cursor 1 selects microSD, page size 1 selects the last take.
        var request: [UInt8] = [0x4a,0,0x2a,0x10] + le + [0,0,0,0,1,0,0,0,1,0,13,1,0]
        request += Array(repeating: 255, count: 8)
        return request + [0,1] + Array(repeating: 0, count: 9)
    }

    init?(manifest: [UInt8]) {
        let data = Data(manifest)
        guard data.starts(with: [1,0,0,0]), let tag = data.range(of: Data([25,6]))?.lowerBound,
              tag >= 18, data[tag-2] == 3 else { return nil }
        let shortSize = data[(tag-14)..<(tag-10)].reversed().reduce(0) { ($0 << 8) | Int64($1) }
        // The 7,630,883,639-byte Pocket 3 take had a zero short size and
        // a 0x14 u64 followed by 0x17,0,0x18. Require an unambiguous
        // extension and an independent file-server match for large files.
        if shortSize == 0 {
            let extended = data.indices.compactMap { i -> Int64? in
                guard i > tag, i + 12 <= data.count, data[i] == 0x14,
                      data[(i+9)..<(i+12)].elementsEqual([0x17,0,0x18]) else { return nil }
                let n = data[(i+1)..<(i+9)].reversed().reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
                guard n > UInt32.max else { return nil }
                return Int64(exactly: n)
            }
            guard extended.count == 1, let length = extended.first else { return nil }
            size = length
        } else { size = shortSize }
        duration = Int(data[tag-6]) | Int(data[tag-5]) << 8
        // Only accept the camera's ASCII DCIM path and its matching MP4 name.
        for i in data.indices where i >= tag && data[i] == 0x1a && i+6 < data.count {
            // Pocket 3 path length includes the TLV header. Filename length excludes it.
            let end = i+Int(data[i+1])
            guard end <= data.count, end > i+6, data[(i+2)..<(i+6)].elementsEqual([0,0,0,1]),
                  let stem = String(data: data[(i+6)..<end], encoding: .ascii),
                  stem.range(of: #"^DCIM/DJI_[0-9]+/DJI_[0-9]+_[0-9]+_[A-Za-z0-9_]+$"#, options: .regularExpression) != nil,
                  let file = stem.split(separator: "/").last else { continue }
            let filename = String(file) + ".MP4"
            guard data.range(of: Data([13, UInt8(filename.utf8.count)] + filename.utf8)) != nil else { continue }
            name = filename
            path = stem + ".MP4"
            return
        }
        return nil
    }

    static func transferSize(listed: Int64, total: Int64) throws -> Int64 {
        guard total > 0, listed == total else {
            throw PocketError("SD listing reports \(listed) bytes, file server reports \(total). Refresh the listing or use mounted card import.")
        }
        return total
    }

    public func download(into folder: URL,
                         onProgress: @escaping @MainActor @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> URL {
        guard PocketWiFi.onCameraSubnet else { throw PocketError("Reconnect to the Pocket network to import.") }
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(name)
        guard !files.fileExists(atPath: target.path) else {
            throw PocketError("\(name) already exists. Move it before importing again.")
        }
        let session = URLSession(configuration: .ephemeral, delegate: LocalDownload(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        guard let url = URL(string: "http://192.168.2.1/v2?storage=0&path=" + path) else { throw PocketError("Invalid Pocket path.") }
        var probe = URLRequest(url: url)
        probe.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let (stream, header) = try await session.bytes(for: probe)
        stream.task.cancel()
        guard let header = header as? HTTPURLResponse else { throw PocketError("Missing SD file response.") }
        let length: Int64
        if header.statusCode == 206, let range = header.value(forHTTPHeaderField: "Content-Range"),
           range.hasPrefix("bytes 0-0/"), let count = Int64(range.dropFirst("bytes 0-0/".count)) {
            length = count
        } else if header.statusCode == 200 {
            length = header.expectedContentLength
        } else { throw PocketError("Unable to verify SD file size (HTTP \(header.statusCode)). Use mounted card import.") }
        let expected = try Self.transferSize(listed: size, total: length)
        if let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity, free < expected {
            throw PocketError("Only \(free) bytes free. The original needs \(expected) bytes. Free space and try again.")
        }
        await onProgress(0, expected)
        try Task.checkCancellation()
        let transfer = LocalDownload(total: expected, report: onProgress)
        let (temp, response) = try await session.download(from: url, delegate: transfer)
        defer { try? files.removeItem(at: temp) }
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            throw PocketError("Pocket file server refused the download. Check the Wi-Fi connection.")
        }
        let actual = try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard actual == expected else { throw PocketError("Received \(actual) of \(expected) bytes. Retry the import.") }
        // AVFoundation could not open URLSession's extensionless temporary
        // download. Keep a private MP4 until validation and the final rename.
        let staged = folder.appendingPathComponent("." + UUID().uuidString + ".MP4")
        try files.moveItem(at: temp, to: staged)
        defer { try? files.removeItem(at: staged) }
        let asset = AVURLAsset(url: staged)
        guard try await !asset.loadTracks(withMediaType: .video).isEmpty else {
            throw PocketError("The downloaded file contains no readable video track.")
        }
        try Task.checkCancellation()
        try files.moveItem(at: staged, to: target)
        return target
    }
}

// One task per delegate. The observation is installed on URLSession's
// serial delegate queue and lives until this task's delegate is released.
private final class LocalDownload: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let total: Int64
    private let report: (@MainActor @Sendable (Int64, Int64) -> Void)?
    private var observation: NSKeyValueObservation?

    init(total: Int64 = 0, report: (@MainActor @Sendable (Int64, Int64) -> Void)? = nil) {
        self.total = total
        self.report = report
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        guard let report, task is URLSessionDownloadTask else { return }
        observation = task.progress.observe(\.fractionCompleted) { [weak task, total] _, _ in
            guard let count = task?.countOfBytesReceived else { return }
            Task { @MainActor in report(count, total) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
