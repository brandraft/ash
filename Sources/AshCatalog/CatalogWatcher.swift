import CoreServices
import Foundation

/// Own on the main actor. FSEvents and the trailing callback use the main queue.
@MainActor public final class CatalogWatcher {
    private final class Context: Sendable {
        @MainActor weak var watcher: CatalogWatcher?
        @MainActor init(_ watcher: CatalogWatcher) { self.watcher = watcher }
    }
    private var stream: FSEventStreamRef?
    private var pending: Task<Void, Never>?
    private let changed: @MainActor @Sendable () -> Void

    public static let defaultRoots = Catalog.roots + ["/System/Library/CoreServices"]

    public init?(roots: [String] = CatalogWatcher.defaultRoots,
                 changed: @escaping @MainActor @Sendable () -> Void) {
        self.changed = changed
        let owner = Context(self)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(owner).toOpaque(),
                                           retain: { pointer in
                                               if let pointer { _ = Unmanaged<Context>.fromOpaque(pointer).retain() }
                                               return pointer
                                           }, release: { pointer in
                                               if let pointer { Unmanaged<Context>.fromOpaque(pointer).release() }
                                           }, copyDescription: nil)
        defer { withExtendedLifetime(owner) {} }
        let flags = kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagFileEvents
        guard let stream = FSEventStreamCreate(nil, { _, info, _, _, _, _ in
            guard let info else { return }
            let context = Unmanaged<Context>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { context.watcher?.debounce() }
        }, &context, roots as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2,
                                               FSEventStreamCreateFlags(flags)) else { return nil }
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
        self.stream = stream
    }

    private func debounce() {
        pending?.cancel()
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            self?.changed()
        }
    }

    isolated deinit {
        pending?.cancel()
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
