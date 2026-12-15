import Foundation
import PocketMCP

var session = ProtocolSession()
while let line = readLine() {
    autoreleasepool {
        if let result = session.receive(Data(line.utf8), call: LocalPort.send),
           var bytes = try? JSONSerialization.data(withJSONObject: result) {
            bytes.append(0x0a)
            FileHandle.standardOutput.write(bytes)
        }
    }
}
