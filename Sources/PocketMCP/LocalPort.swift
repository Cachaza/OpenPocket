import Foundation

// An opt-in per-login Mach port, never a network listener. Rotate the address
// on every enable. The discovery file is private to the current macOS user.
public final class LocalPort {
    private static let folder = URL.applicationSupportDirectory.appending(path: "OpenPocket/Automation")
    private static let file = folder.appending(path: "port")
    private let address = "org.openpocket.mac." + UUID().uuidString
    private var port: CFMessagePort?
    private var source: CFRunLoopSource?
    private let handler: (String, Object) throws -> Object
    public init(handler: @escaping (String, Object) throws -> Object) throws {
        self.handler = handler
        var context = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        guard let port = CFMessagePortCreateLocal(nil, address as CFString, { _,_,data,info in
            guard let data, let info else { return nil }
            let server = Unmanaged<LocalPort>.fromOpaque(info).takeUnretainedValue()
            let reply: Object
            do {
                guard let payload = try JSONSerialization.jsonObject(with: data as Data) as? Object,
                      let name = payload["name"] as? String, let args = payload["arguments"] as? Object
                else { throw CommandError("Invalid local request") }
                try Tool.validate(name,args)
                reply = ["state":try server.handler(name,args)]
            } catch { reply = ["error":error.localizedDescription] }
            guard let encoded = try? JSONSerialization.data(withJSONObject: reply) else { return nil }
            return .passRetained(encoded as CFData)
        }, &context, nil), let source = CFMessagePortCreateRunLoopSource(nil, port, 0)
        else { throw CommandError("Could not open a local MCP port.") }
        self.port = port; self.source = source
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions:0o700])
        try Data(address.utf8).write(to: Self.file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600], ofItemAtPath: Self.file.path)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }
    deinit {
        if let source { CFRunLoopSourceInvalidate(source) }
        if let port { CFMessagePortInvalidate(port) }
        if (try? String(contentsOf: Self.file, encoding: .utf8)) == address { try? FileManager.default.removeItem(at: Self.file) }
    }
    public static func send(_ name: String, _ arguments: Object) throws -> Object {
        guard let address = try? String(contentsOf: file, encoding: .utf8),
              let remote = CFMessagePortCreateRemote(nil, address as CFString)
        else { throw CommandError("Open OpenPocket and enable Local MCP in Capture.") }
        let data = try JSONSerialization.data(withJSONObject:["name":name,"arguments":arguments])
        var response: Unmanaged<CFData>?
        // The MCP TypeScript SDK default request deadline is 60 s. Local
        // delivery must be immediate, leaving the full deadline for a reply.
        let code = CFMessagePortSendRequest(remote, 0, data as CFData, 0, 60, CFRunLoopMode.defaultMode.rawValue, &response)
        guard code == kCFMessagePortSuccess, let bytes = response?.takeRetainedValue(),
              let reply = try JSONSerialization.jsonObject(with: bytes as Data) as? Object
        else { throw CommandError("No OpenPocket reply (\(code), 60 s reply deadline). Check status before repeating an action.") }
        guard let state = reply["state"] as? Object else { throw CommandError(reply["error"] as? String ?? "Missing state") }
        return state
    }
}
