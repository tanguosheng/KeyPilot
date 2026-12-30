import CryptoKit
import Foundation

/// Numeric dot-separated version used for comparing release tags.
struct SemanticVersion: Comparable, Equatable {
    private let components: [Int]

    init?(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        guard !text.isEmpty else { return nil }
        let buildStripped = text.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let core = buildStripped.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        guard !core.isEmpty else { return nil }
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard let value = Int(part), value >= 0 else { return nil }
            numbers.append(value)
        }
        while numbers.count > 1, numbers.last == 0 {
            numbers.removeLast()
        }
        components = numbers
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        return false
    }
}

struct UpdateRelease: Codable, Equatable {
    let version: String
    let tagName: String
    let notes: String
    let releasePageURL: URL?
    let pkgURL: URL?
    let pkgFileName: String?
    let checksumsURL: URL?

    func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }

    static func decode(from data: Data) -> UpdateRelease? {
        try? JSONDecoder().decode(UpdateRelease.self, from: data)
    }

    /// Picks the highest version from the GitHub releases Atom feed
    /// (`https://github.com/<owner>/<repo>/releases.atom`).
    static func latest(fromFeedData data: Data) -> UpdateRelease? {
        let parser = XMLParser(data: data)
        let delegate = UpdateFeedParser()
        parser.delegate = delegate
        guard parser.parse() else { return nil }

        var best: (release: UpdateRelease, semver: SemanticVersion)?
        for entry in delegate.entries {
            guard let release = makeRelease(from: entry),
                  let semver = SemanticVersion(release.version) else { continue }
            if let current = best, !(semver > current.semver) { continue }
            best = (release, semver)
        }
        return best?.release
    }

    static func summarizedNotes(_ notes: String, maxLength: Int = 900) -> String {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else { return trimmed }
        let end = trimmed.index(trimmed.startIndex, offsetBy: maxLength)
        return trimmed[..<end].trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    private static func makeRelease(from entry: UpdateFeedEntry) -> UpdateRelease? {
        guard let href = entry.linkHref,
              let tagRange = href.range(of: "/releases/tag/") else { return nil }
        let tagName = String(href[tagRange.upperBound...])
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !tagName.isEmpty else { return nil }
        var version = tagName
        if version.hasPrefix("v") || version.hasPrefix("V") {
            version.removeFirst()
        }
        guard SemanticVersion(version) != nil else { return nil }

        // CI uploads deterministic asset names for every release tag:
        // KeyPilot-<version>.pkg and SHA256SUMS.txt.
        let downloadBase = String(href[..<tagRange.lowerBound]) + "/releases/download/" + tagName
        let pkgFileName = "KeyPilot-\(version).pkg"
        return UpdateRelease(
            version: version,
            tagName: tagName,
            notes: UpdateHTML.plainText(fromHTML: entry.htmlContent),
            releasePageURL: URL(string: href),
            pkgURL: URL(string: "\(downloadBase)/\(pkgFileName)"),
            pkgFileName: pkgFileName,
            checksumsURL: URL(string: "\(downloadBase)/SHA256SUMS.txt")
        )
    }
}

struct UpdateFeedEntry {
    let title: String
    let linkHref: String?
    let htmlContent: String
}

private final class UpdateFeedParser: NSObject, XMLParserDelegate {
    private(set) var entries: [UpdateFeedEntry] = []
    private var inEntry = false
    private var currentElement = ""
    private var currentTitle = ""
    private var currentLinkHref: String?
    private var currentContent = ""

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        if elementName == "entry" {
            inEntry = true
            currentTitle = ""
            currentLinkHref = nil
            currentContent = ""
        } else if inEntry, elementName == "link", currentLinkHref == nil {
            if let href = attributeDict["href"], href.contains("/releases/tag/") {
                currentLinkHref = href
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inEntry else { return }
        switch currentElement {
        case "title":
            currentTitle += string
        case "content":
            currentContent += string
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard inEntry, let text = String(data: CDATABlock, encoding: .utf8) else { return }
        switch currentElement {
        case "title":
            currentTitle += text
        case "content":
            currentContent += text
        default:
            break
        }
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        if elementName == "entry" {
            inEntry = false
            entries.append(UpdateFeedEntry(
                title: currentTitle,
                linkHref: currentLinkHref,
                htmlContent: currentContent
            ))
        }
        currentElement = ""
    }
}

enum UpdateHTML {
    /// Converts the rendered release notes HTML from the Atom feed into compact plain text.
    static func plainText(fromHTML html: String) -> String {
        var text = html
        if let hrRange = text.range(of: "<hr", options: .caseInsensitive) {
            text = String(text[..<hrRange.lowerBound])
        }
        let replacements: [(String, String)] = [
            ("<br>", "\n"), ("<br/>", "\n"), ("<br />", "\n"),
            ("<li>", "• "), ("</li>", "\n"),
            ("</p>", "\n"), ("</h1>", "\n"), ("</h2>", "\n"), ("</h3>", "\n"),
            ("</ul>", "\n"), ("</ol>", "\n"), ("</blockquote>", "\n"),
        ]
        for (tag, replacement) in replacements {
            text = text.replacingOccurrences(of: tag, with: replacement, options: .caseInsensitive)
        }
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = decodeEntities(text)

        var lines: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            lines.append(line)
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ text: String) -> String {
        var result = text
        let entities = [
            ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
            ("&#39;", "'"), ("&#x27;", "'"), ("&nbsp;", " "),
            ("&amp;", "&"),
        ]
        for (entity, replacement) in entities {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        return result
    }
}

enum UpdateChecksum {
    static func expectedSHA256(forFileName fileName: String, in checksumsText: String) -> String? {
        let target = normalizedName(fileName)
        for line in checksumsText.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { continue }
            let hash = parts[0].lowercased()
            guard hash.count == 64, hash.allSatisfy({ $0.isHexDigit }) else { continue }
            var name = String(parts[1])
            if name.hasPrefix("*") {
                name.removeFirst()
            }
            if normalizedName(name) == target {
                return hash
            }
        }
        return nil
    }

    static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(ofFileAt url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return sha256Hex(of: data)
    }

    private static func normalizedName(_ name: String) -> String {
        var result = name
        while result.hasPrefix("./") {
            result.removeFirst(2)
        }
        return result
    }
}

enum UpdateCheckOutcome {
    case upToDate(currentVersion: String)
    case available(UpdateRelease)
    case failed(message: String)
}

enum UpdateInstallPhase {
    case fetchingChecksums
    case downloading
    case verifying
    case installing
}

enum UpdateInstallOutcome: Equatable {
    case installed
    case cancelled
    case failed(message: String)
}

enum UpdateInstaller {
    static let installedAppPath = "/Applications/KeyPilot.app"

    static func installedAppVersion() -> String? {
        Bundle(path: installedAppPath)?.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    static func installBlockedMessage(installedVersion: String?, targetVersion: String) -> String? {
        guard let installedVersion,
              let installed = SemanticVersion(installedVersion),
              let target = SemanticVersion(targetVersion),
              installed > target else {
            return nil
        }
        return "无法安装：/Applications 中已安装的 KeyPilot v\(installedVersion) 高于更新包 v\(targetVersion)，系统安装器会跳过该版本。请等待更高版本发布，或先移除已安装的版本。"
    }

    static func verifiedOutcome(_ outcome: UpdateInstallOutcome,
                                expectedVersion: String,
                                installedVersion: String?) -> UpdateInstallOutcome {
        guard case .installed = outcome else { return outcome }
        guard let installedVersion else {
            return .failed(message: "安装进程已完成，但无法确认 /Applications/KeyPilot.app 的版本，请手动检查是否安装成功。")
        }
        guard let installed = SemanticVersion(installedVersion),
              let expected = SemanticVersion(expectedVersion),
              installed == expected else {
            return .failed(message: "安装未生效：/Applications 中的 KeyPilot 版本为 v\(installedVersion)，与更新包 v\(expectedVersion) 不一致（系统安装器可能跳过了安装）。")
        }
        return .installed
    }

    static func appleScript(forPackageAtPath path: String) -> String {
        let shellCommand = "/usr/sbin/installer -pkg \(shellSingleQuoted(path)) -target /"
        return "do shell script \(appleScriptStringLiteral(shellCommand)) with administrator privileges"
    }

    static func run(appleScript: String) -> UpdateInstallOutcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", appleScript]
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = FileHandle.nullDevice
        guard (try? process.run()) != nil else {
            return .failed(message: "无法启动安装进程。")
        }
        process.waitUntilExit()

        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let message = String(data: errorData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if process.terminationStatus == 0 {
            return .installed
        }
        let lowered = message.lowercased()
        if message.contains("(-128)") || lowered.contains("user canceled") || lowered.contains("user cancelled") {
            return .cancelled
        }
        if message.isEmpty {
            return .failed(message: "安装进程退出码 \(process.terminationStatus)。")
        }
        return .failed(message: message)
    }

    static func shellSingleQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptStringLiteral(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}

final class UpdateService {
    static let shared = UpdateService()

    private static let tempDirectoryPrefix = "keypilot-update-"

    private let session: URLSession
    private var isChecking = false
    private var activeRequestTask: URLSessionDataTask?
    private var installGeneration = 0

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 300
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    // MARK: - Checking for Updates

    func checkForUpdates(completion: @escaping (UpdateCheckOutcome) -> Void) {
        guard !isChecking else {
            DispatchQueue.main.async {
                completion(.failed(message: "正在检查更新，请稍候。"))
            }
            return
        }
        isChecking = true
        performCheck(allowConditional: true, completion: completion)
    }

    private func performCheck(allowConditional: Bool, completion: @escaping (UpdateCheckOutcome) -> Void) {
        guard let url = URL(string: AppMetadata.githubReleasesFeedURLString) else {
            isChecking = false
            DispatchQueue.main.async {
                completion(.failed(message: "更新地址无效。"))
            }
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("KeyPilot-UpdateChecker", forHTTPHeaderField: "User-Agent")
        request.setValue("application/atom+xml", forHTTPHeaderField: "Accept")
        if allowConditional,
           let etag = AppSettings.updateETag,
           AppSettings.updateCachedReleaseJSON != nil {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let task = session.dataTask(with: request) { [weak self] data, response, error in
            let processed = Self.evaluateFeedResponse(data: data, response: response, error: error)
            DispatchQueue.main.async {
                guard let self else { return }
                switch processed {
                case .failure(let message):
                    self.isChecking = false
                    completion(.failed(message: message))
                case .fresh(let release, let cacheData, let etag):
                    AppSettings.setUpdateCachedReleaseJSON(cacheData)
                    AppSettings.setUpdateETag(etag)
                    self.finishCheck(with: release, completion: completion)
                case .notModified:
                    if let cachedData = AppSettings.updateCachedReleaseJSON,
                       let release = UpdateRelease.decode(from: cachedData) {
                        self.finishCheck(with: release, completion: completion)
                    } else if allowConditional {
                        AppSettings.setUpdateCachedReleaseJSON(nil)
                        AppSettings.setUpdateETag(nil)
                        self.performCheck(allowConditional: false, completion: completion)
                    } else {
                        self.isChecking = false
                        completion(.failed(message: "无法解析更新信息。"))
                    }
                }
            }
        }
        activeRequestTask = task
        task.resume()
    }

    private func finishCheck(with release: UpdateRelease, completion: @escaping (UpdateCheckOutcome) -> Void) {
        isChecking = false
        if let latest = SemanticVersion(release.version),
           let current = SemanticVersion(AppMetadata.versionString),
           latest > current {
            completion(.available(release))
        } else {
            completion(.upToDate(currentVersion: AppMetadata.versionString))
        }
    }

    private enum ProcessedResponse {
        case fresh(release: UpdateRelease, cacheData: Data?, etag: String?)
        case notModified
        case failure(message: String)
    }

    private static func evaluateFeedResponse(data: Data?, response: URLResponse?, error: Error?) -> ProcessedResponse {
        if let error {
            return .failure(message: networkErrorMessage(error))
        }
        guard let http = response as? HTTPURLResponse else {
            return .failure(message: "更新服务器返回了无效响应。")
        }
        switch http.statusCode {
        case 200:
            guard let data, let release = UpdateRelease.latest(fromFeedData: data) else {
                return .failure(message: "无法解析更新信息。")
            }
            return .fresh(release: release, cacheData: release.encoded(), etag: http.value(forHTTPHeaderField: "Etag"))
        case 304:
            return .notModified
        case 403, 429:
            return .failure(message: "更新检查请求过于频繁，请稍后重试。")
        default:
            return .failure(message: "更新服务器返回错误（HTTP \(http.statusCode)）。")
        }
    }

    private static func networkErrorMessage(_ error: Error) -> String {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet:
            return "当前网络不可用，请检查网络连接后重试。"
        case .timedOut:
            return "连接更新服务器超时，请稍后重试。"
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "无法连接更新服务器，请稍后重试。"
        case .secureConnectionFailed, .serverCertificateUntrusted:
            return "与更新服务器的安全连接失败。"
        default:
            return "检查更新失败：\(error.localizedDescription)"
        }
    }

    // MARK: - Downloading & Installing

    func downloadAndInstall(_ release: UpdateRelease,
                            status: @escaping (UpdateInstallPhase) -> Void,
                            completion: @escaping (UpdateInstallOutcome) -> Void) {
        guard let pkgURL = release.pkgURL, let checksumsURL = release.checksumsURL else {
            completion(.failed(message: "该版本未提供可自动安装的安装包，请前往发布页面手动下载。"))
            return
        }
        if let blockedMessage = UpdateInstaller.installBlockedMessage(
            installedVersion: UpdateInstaller.installedAppVersion(),
            targetVersion: release.version
        ) {
            completion(.failed(message: blockedMessage))
            return
        }

        cleanupTempDirectories()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(Self.tempDirectoryPrefix)\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)) != nil else {
            completion(.failed(message: "无法创建临时目录。"))
            return
        }

        installGeneration += 1
        let generation = installGeneration
        let pkgName = release.pkgFileName ?? pkgURL.lastPathComponent
        let pkgFileURL = tempDir.appendingPathComponent(pkgName)

        status(.fetchingChecksums)
        activeRequestTask = fetchData(from: checksumsURL) { [weak self] checksumOutcome in
            DispatchQueue.main.async {
                guard let self, self.installGeneration == generation else { return }
                switch checksumOutcome {
                case .failure(let message):
                    self.finishInstall(with: .failed(message: message), completion: completion)
                case .success(let checksumsData):
                    guard let text = String(data: checksumsData, encoding: .utf8),
                          let expected = UpdateChecksum.expectedSHA256(forFileName: pkgName, in: text) else {
                        self.finishInstall(with: .failed(message: "无法获取安装包校验信息。"), completion: completion)
                        return
                    }
                    status(.downloading)
                    self.activeRequestTask = self.fetchData(from: pkgURL) { [weak self] pkgOutcome in
                        DispatchQueue.main.async {
                            guard let self, self.installGeneration == generation else { return }
                            switch pkgOutcome {
                            case .failure(let message):
                                self.finishInstall(with: .failed(message: message), completion: completion)
                            case .success(let pkgData):
                                guard (try? pkgData.write(to: pkgFileURL, options: .atomic)) != nil else {
                                    self.finishInstall(with: .failed(message: "无法写入安装包。"), completion: completion)
                                    return
                                }
                                status(.verifying)
                                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                                    let actual = UpdateChecksum.sha256Hex(ofFileAt: pkgFileURL)
                                    DispatchQueue.main.async {
                                        guard let self, self.installGeneration == generation else { return }
                                        guard let actual, actual == expected else {
                                            self.finishInstall(with: .failed(message: "安装包校验失败，已取消安装。"), completion: completion)
                                            return
                                        }
                                        self.runInstaller(
                                            pkgFileURL: pkgFileURL,
                                            expectedVersion: release.version,
                                            generation: generation,
                                            status: status,
                                            completion: completion
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    func cancelInstall() {
        installGeneration += 1
        activeRequestTask?.cancel()
        activeRequestTask = nil
        cleanupTempDirectories()
    }

    func cleanupTempDirectories() {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil) else {
            return
        }
        for url in contents where url.lastPathComponent.hasPrefix(Self.tempDirectoryPrefix) {
            try? fm.removeItem(at: url)
        }
    }

    private func fetchData(from url: URL,
                           completion: @escaping (Outcome<Data>) -> Void) -> URLSessionDataTask {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("KeyPilot-UpdateChecker", forHTTPHeaderField: "User-Agent")
        let task = session.dataTask(with: request) { data, response, error in
            if let error {
                completion(.failure(message: Self.networkErrorMessage(error)))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                completion(.failure(message: "更新服务器返回了无效响应。"))
                return
            }
            guard http.statusCode == 200, let data else {
                completion(.failure(message: "下载失败（HTTP \(http.statusCode)）。"))
                return
            }
            completion(.success(data))
        }
        task.resume()
        return task
    }

    private func runInstaller(pkgFileURL: URL,
                              expectedVersion: String,
                              generation: Int,
                              status: @escaping (UpdateInstallPhase) -> Void,
                              completion: @escaping (UpdateInstallOutcome) -> Void) {
        status(.installing)
        activeRequestTask = nil
        let script = UpdateInstaller.appleScript(forPackageAtPath: pkgFileURL.path)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = UpdateInstaller.run(appleScript: script)
            let installedVersion = UpdateInstaller.installedAppVersion()
            DispatchQueue.main.async {
                guard let self, self.installGeneration == generation else { return }
                let verified = UpdateInstaller.verifiedOutcome(
                    outcome,
                    expectedVersion: expectedVersion,
                    installedVersion: installedVersion
                )
                self.finishInstall(with: verified, completion: completion)
            }
        }
    }

    private func finishInstall(with outcome: UpdateInstallOutcome,
                               completion: @escaping (UpdateInstallOutcome) -> Void) {
        activeRequestTask = nil
        cleanupTempDirectories()
        completion(outcome)
    }

    private enum Outcome<Value> {
        case success(Value)
        case failure(message: String)
    }
}
