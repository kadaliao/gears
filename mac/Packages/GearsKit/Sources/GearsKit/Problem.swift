import Foundation

/// Everything that can go wrong, in words for the person looking at the window.
public enum Problem: LocalizedError, Equatable, Sendable {
    // The catalog
    case offline
    case unreachable
    case server(Int)
    case network(String)
    case catalogUnreadable
    case clientTooOld
    // The download
    case wrongSize
    case checksum
    case noSpace
    // What is inside it
    case diskImage(String)
    case noApp
    case wrongApp(String)
    case signature(String)
    case needsSystem(Version)
    case needsAppleSilicon
    // Putting it in place
    case stillRunning(String)
    case inTheWay(String)
    case notWritable(String)
    case fileSystem(String)
    case homebrew(command: String, why: String)

    public var errorDescription: String? {
        switch self {
        case .offline:
            L("这台 Mac 没有连上网络。", "This Mac isn't connected to the internet.")
        case .unreachable:
            L("连不上服务器，可能是网络不通。", "The server can't be reached. Your connection may be down.")
        case .server(let code):
            L("服务器回应了 HTTP \(code)。", "The server answered with HTTP \(code).")
        case .network(let why):
            L("网络出错：\(why)", "Network problem: \(why)")
        case .catalogUnreadable:
            L("读不懂收到的应用目录。", "The list of apps couldn't be read.")
        case .clientTooOld:
            L("应用目录换了新格式，需要更新 Gears 才能读。", "The list of apps has a new format. Update Gears to read it.")
        case .wrongSize:
            L("下载的文件大小和目录里写的不一样，已经丢掉。", "The download isn't the size the catalog says, so it was thrown away.")
        case .checksum:
            L("下载的文件和目录里的校验值对不上，已经丢掉。", "The download doesn't match the catalog's checksum, so it was thrown away.")
        case .noSpace:
            L("磁盘空间不够。", "There isn't enough disk space.")
        case .diskImage(let why):
            L("打不开下载的磁盘映像：\(why)", "The disk image didn't open: \(why)")
        case .noApp:
            L("磁盘映像里没有要装的 app。", "The disk image doesn't contain the app.")
        case .wrongApp(let what):
            L("下载到的不是预期的版本（\(what)），没有安装。", "The download isn't the expected version (\(what)). Nothing was installed.")
        case .signature(let why):
            L("签名核对没有通过（\(why)），没有安装。", "The signature check failed (\(why)). Nothing was installed.")
        case .needsSystem(let version):
            L("需要 macOS \(version) 或更新的系统。", "Needs macOS \(version) or later.")
        case .needsAppleSilicon:
            L("只能在 Apple 芯片的 Mac 上运行。", "Runs only on Macs with Apple silicon.")
        case .stillRunning(let name):
            L("\(name) 还没有退出。先退出它，再试一次。", "\(name) is still open. Quit it, then try again.")
        case .inTheWay(let path):
            L("\(path) 已经有一个别的 app，没有覆盖它。", "There is already a different app at \(path). It was left alone.")
        case .notWritable(let path):
            L("没有权限改动 \(path)。", "No permission to change \(path).")
        case .fileSystem(let why):
            why
        case .homebrew(let command, let why):
            L("app 已经移到废纸篓，但 Homebrew 的记录没清掉（\(why)）。请在终端里运行：\(command)",
              "The app is in the Trash, but Homebrew still lists it (\(why)). Run this in Terminal: \(command)")
        }
    }

    public static func from(_ error: any Error) -> Problem {
        if let problem = error as? Problem { return problem }
        if let error = error as? URLError {
            switch error.code {
            case .notConnectedToInternet, .dataNotAllowed: return .offline
            case .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .timedOut, .networkConnectionLost: return .unreachable
            default: return .network(error.localizedDescription)
            }
        }
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == NSFileWriteOutOfSpaceError { return .noSpace }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return .noSpace }
        return .fileSystem(error.localizedDescription)
    }
}
