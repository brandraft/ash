import Foundation

/// Where this copy of Ash lives. Only a copy in an Applications folder opens
/// at login: one run from the disk image or a download folder would leave a
/// login item pointing at something that goes away.
public enum Installation {
    public static func isInApplications(_ bundle: URL, home: String = NSHomeDirectory()) -> Bool {
        let path = bundle.resolvingSymlinksInPath().standardizedFileURL.path
        return [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: home).appendingPathComponent("Applications")]
            .map { $0.resolvingSymlinksInPath().path + "/" }
            .contains { path.hasPrefix($0) }
    }
}
