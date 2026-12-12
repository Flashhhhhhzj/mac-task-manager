import Foundation

@main
enum RuntimeFilesChecks {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("logs.zip")
        let original = Data("old".utf8)
        try original.write(to: destination)
        do {
            try AtomicArchive.write(to: destination) {
                try Data("partial".utf8).write(to: $0)
                throw CocoaError(.fileWriteOutOfSpace)
            }
            preconditionFailure("Expected an archive failure")
        } catch CocoaError.fileWriteOutOfSpace {}
        let retained = try Data(contentsOf: destination)
        let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
        precondition(retained == original && files == ["logs.zip"])
        let updated = Data("new".utf8)
        try AtomicArchive.write(to: destination) { try updated.write(to: $0) }
        let replaced = try Data(contentsOf: destination)
        precondition(replaced == updated)

        let path = root.appendingPathComponent("instance.lock")
        try withExtendedLifetime(InstanceLock(at: path)) {
            do {
                _ = try InstanceLock(at: path)
                preconditionFailure("Second writer must not acquire the lock")
            } catch let error as POSIXError where error.code == .EAGAIN {}
        }
        _ = try InstanceLock(at: path)
        print("RuntimeFilesChecks: failed export, atomic replacement and exclusive ownership passed")
    }
}
