import Foundation

/// What this Mac can run.
public struct Machine: Sendable, Equatable {
    public var system: Version
    public var isAppleSilicon: Bool

    public init(system: Version, isAppleSilicon: Bool) {
        self.system = system
        self.isAppleSilicon = isAppleSilicon
    }

    public static let current: Machine = {
        // The chip itself, not how this process runs: under Rosetta the two differ.
        var flag: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let found = sysctlbyname("hw.optional.arm64", &flag, &size, nil, 0) == 0
        return Machine(system: Version(ProcessInfo.processInfo.operatingSystemVersion), isAppleSilicon: found && flag == 1)
    }()
}
