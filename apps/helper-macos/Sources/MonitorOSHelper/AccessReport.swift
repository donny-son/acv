#if MONITOROS_VIDEO_ONLY
import Foundation
import InputLink

enum AccessReport {
    // Retain the original pipe before TimestampedStdio redirects stdout to the log.
    static let pipe: FileHandle? = {
        guard ProcessInfo.processInfo.environment["ACV_ACCESS_PIPE"] == "1" else { return nil }
        let fd = dup(STDOUT_FILENO)
        guard fd >= 0 else { return nil }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }()

    static func send(_ event: AccessEvent) {
        try? pipe?.write(contentsOf: Data([event.rawValue]))
    }
}
#endif
