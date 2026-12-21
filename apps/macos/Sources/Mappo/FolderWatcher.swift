import CoreServices
import Foundation

/// The stream and its context live on the main queue, including invalidation.
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let onEvents: ([String]?) -> Void

    init?(paths: [String], onEvents: @escaping ([String]?) -> Void) {
        self.onEvents = onEvents
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot
        guard let stream = FSEventStreamCreate(nil, { _, info, count, data, flags, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let rescan = UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged)
            if (0..<count).contains(where: { flags[$0] & rescan != 0 }) {
                watcher.onEvents(nil)
            } else {
                let events = Unmanaged<NSArray>.fromOpaque(data).takeUnretainedValue()
                watcher.onEvents(events as? [String])
            }
        }, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
        0.15, FSEventStreamCreateFlags(flags)) else { return nil }
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
        self.stream = stream
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
