import CoreServices
import Foundation

/// N5: watches a folder tree with FSEvents and reports changed file paths on the main queue.
/// Paths, not file descriptors: an editor's or iCloud's atomic replace of Tasks.md and appends
/// to Logs/<team>.md both show up, and Logs/ may not exist yet. The stream latency (0.3 s)
/// coalesces bursts, so it is also the debounce. iCloud does not always fire events, so the
/// Store keeps a slow fallback poll as well.
final class FileWatch {
    let root: String
    private var stream: FSEventStreamRef?
    private let box: Box

    private final class Box {
        let onChange: ([String]) -> Void
        init(_ onChange: @escaping ([String]) -> Void) { self.onChange = onChange }
    }

    init?(root: String, onChange: @escaping ([String]) -> Void) {
        precondition(root.hasPrefix("/"))
        self.root = root
        box = Box(onChange)
        // The box outlives the stream: this object holds it and stops the stream in deinit.
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(box).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let box = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            assert(list.count == count)
            box.onChange(list)
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)
        guard let s = FSEventStreamCreate(nil, callback, &ctx, [root] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, flags) else { return nil }
        FSEventStreamSetDispatchQueue(s, .main)
        guard FSEventStreamStart(s) else { FSEventStreamInvalidate(s); FSEventStreamRelease(s); return nil }
        stream = s
    }

    deinit {
        guard let s = stream else { return }
        FSEventStreamStop(s)
        FSEventStreamInvalidate(s)
        FSEventStreamRelease(s)
    }
}
