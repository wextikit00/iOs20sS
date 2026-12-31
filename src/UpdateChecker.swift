import Foundation

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate(String)
    case updateAvailable(String)
    case failed
}

final class UpdateChecker {
    static let shared = UpdateChecker()
    static let didChangeNotification = Notification.Name("com.meow.ios20ss.update-status-changed")

    static let repoSourceURL = "https://wextikit00.github.io/ios20ss-repo/"
    static let sileoSourceURL = URL(string: "sileo://source/https://wextikit00.github.io/ios20ss-repo/")!
    static let latestReleaseURL = URL(string: "https://github.com/wextikit00/iOs20sS/releases/latest")!
    static let sourceCodeURL = URL(string: "https://github.com/wextikit00/iOs20sS")!
    static let issuesURL = URL(string: "https://github.com/wextikit00/iOs20sS/issues")!
    static let licenseURL = URL(string: "https://github.com/wextikit00/iOs20sS/blob/main/LICENSE")!

    private static let packagesBaseURL = "https://wextikit00.github.io/ios20ss-repo/Packages"
    private static let targetPackage = "com.meow.ios20ss"
    private static let lastCheckKey = "UpdateLastCheckedAt"
    private static let cachedLatestKey = "UpdateLatestVersion"
    private static let cachedStateKey = "UpdateLastState"
    private static let autoCheckInterval: TimeInterval = 24 * 60 * 60

    private(set) var state: UpdateState = .idle
    private var inFlight = false
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 12
        session = URLSession(configuration: config)
        loadCachedState()
    }

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    var lastCheckedDate: Date? {
        let ts = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    var availableVersion: String? {
        if case .updateAvailable(let ver) = state { return ver }
        return nil
    }

    private func loadCachedState() {
        let cachedState = UserDefaults.standard.string(forKey: Self.cachedStateKey) ?? ""
        let latest = UserDefaults.standard.string(forKey: Self.cachedLatestKey)
        switch cachedState {
        case "available", "up_to_date":
            if let latest, Self.isValidVersion(latest) {
                state = Self.compareVersions(latest, currentVersion) == .orderedDescending
                    ? .updateAvailable(latest)
                    : .upToDate(latest)
            }
        case "failed":
            state = .failed
        default:
            state = .idle
        }
    }

    private func persist(state: UpdateState, checkedAt: Date?) {
        self.state = state
        let defaults = UserDefaults.standard
        if let checkedAt {
            defaults.set(checkedAt.timeIntervalSince1970, forKey: Self.lastCheckKey)
        }
        switch state {
        case .updateAvailable(let ver):
            defaults.set("available", forKey: Self.cachedStateKey)
            defaults.set(ver, forKey: Self.cachedLatestKey)
        case .upToDate(let ver):
            defaults.set("up_to_date", forKey: Self.cachedStateKey)
            defaults.set(ver, forKey: Self.cachedLatestKey)
        case .failed:
            defaults.set("failed", forKey: Self.cachedStateKey)
        case .idle, .checking:
            break
        }
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    func checkIfNeeded() {
        if let last = lastCheckedDate, Date().timeIntervalSince(last) < Self.autoCheckInterval {
            return
        }
        checkNow()
    }

    func checkNow() {
        guard !inFlight else { return }
        inFlight = true
        state = .checking
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)

        let timestamp = Int(Date().timeIntervalSince1970)
        guard let url = URL(string: "\(Self.packagesBaseURL)?t=\(timestamp)") else {
            inFlight = false
            persist(state: .failed, checkedAt: Date())
            return
        }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        request.setValue("iOs20sS/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let task = session.dataTask(with: request) { [weak self] data, response, error in
            let nextState: UpdateState
            if error != nil {
                nextState = .failed
            } else if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                      let data, data.count <= 2 * 1024 * 1024,
                      let text = String(data: data, encoding: .utf8),
                      let latest = Self.extractLatestVersion(from: text, package: Self.targetPackage) {
                nextState = Self.compareVersions(latest, self?.currentVersion ?? "0.0.0") == .orderedDescending
                    ? .updateAvailable(latest)
                    : .upToDate(latest)
            } else {
                nextState = .failed
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.inFlight = false
                self.persist(state: nextState, checkedAt: Date())
            }
        }
        task.resume()
    }

    static func isValidVersion(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 32 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_+~"))
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        return trimmed.first?.isNumber == true
    }

    static func extractLatestVersion(from packagesText: String, package target: String) -> String? {
        let normalized = packagesText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var best: String?
        var currentPkg: String?
        var currentVer: String?

        func flush() {
            if currentPkg == target, let ver = currentVer, isValidVersion(ver) {
                if let existing = best {
                    if compareVersions(ver, existing) == .orderedDescending {
                        best = ver
                    }
                } else {
                    best = ver
                }
            }
            currentPkg = nil
            currentVer = nil
        }

        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flush()
                continue
            }
            if line.first == " " || line.first == "\t" {
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if key == "package" {
                currentPkg = value
            } else if key == "version" {
                currentVer = value
            }
        }
        flush()
        return best
    }

    static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let leftParts = tokenize(lhs)
        let rightParts = tokenize(rhs)
        let count = max(leftParts.count, rightParts.count)
        for i in 0..<count {
            let l = i < leftParts.count ? leftParts[i] : .number(0)
            let r = i < rightParts.count ? rightParts[i] : .number(0)
            switch (l, r) {
            case (.number(let a), .number(let b)):
                if a != b { return a < b ? .orderedAscending : .orderedDescending }
            case (.text(let a), .text(let b)):
                let cmp = a.compare(b, options: .caseInsensitive)
                if cmp != .orderedSame { return cmp }
            case (.number, .text):
                return .orderedDescending
            case (.text, .number):
                return .orderedAscending
            }
        }
        return .orderedSame
    }

    private enum VersionToken {
        case number(Int)
        case text(String)
    }

    private static func tokenize(_ raw: String) -> [VersionToken] {
        var tokens: [VersionToken] = []
        let chars = Array(raw)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "." || c == "-" || c == "+" || c == "_" || c == "~" {
                i += 1
                continue
            }
            if c.isASCII && c.isNumber {
                var num = ""
                while i < chars.count && chars[i].isASCII && chars[i].isNumber {
                    num.append(chars[i])
                    i += 1
                }
                tokens.append(.number(Int(num) ?? 0))
            } else {
                var str = ""
                while i < chars.count && !(chars[i].isASCII && chars[i].isNumber) &&
                        chars[i] != "." && chars[i] != "-" && chars[i] != "+" && chars[i] != "_" && chars[i] != "~" {
                    str.append(chars[i])
                    i += 1
                }
                tokens.append(.text(str))
            }
        }
        return tokens
    }
}
