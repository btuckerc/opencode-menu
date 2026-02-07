import Cocoa
import ServiceManagement

// MARK: - App Delegate
class AppDelegate: NSObject, NSApplicationDelegate, ServerMonitorDelegate, IdleWatcherDelegate, UpdateCheckerDelegate {
    var statusItem: NSStatusItem!
    var monitor: ServerMonitor!
    var idleWatcher: IdleWatcher?
    var updateChecker: UpdateChecker!
    var config: ServerConfig!
    var serverProcess: Process?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Load config
        config = ServerConfig.load()
        
        // Setup menu bar
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.font = NSFont.systemFont(ofSize: 14)
        statusItem.button?.title = "○"
        statusItem.menu = createMenu()
        
        // Start health-check monitoring
        monitor = ServerMonitor(config: config, delegate: self)
        monitor.start()
        
        // Start idle watcher if configured
        if config.idleTimeoutMinutes > 0 {
            idleWatcher = IdleWatcher(config: config, delegate: self)
        }
        
        // Setup update checker
        updateChecker = UpdateChecker(delegate: self)
        
        Log.info("Monitor launched (port=\(config.port), idleTimeout=\(config.idleTimeoutMinutes)m, autoStart=\(config.autoStart))")
        
        // Auto-start server if configured
        if config.autoStart {
            startServer()
        }
    }
    
    func createMenu() -> NSMenu {
        let menu = NSMenu()
        
        // Status item
        let statusItem = NSMenuItem(title: "OpenCode: Checking...", action: nil, keyEquivalent: "")
        statusItem.tag = 1
        menu.addItem(statusItem)
        
        // Idle status item (tag 3)
        if config.idleTimeoutMinutes > 0 {
            let idleItem = NSMenuItem(title: "Auto-stop: idle 0m / \(config.idleTimeoutMinutes)m", action: nil, keyEquivalent: "")
            idleItem.tag = 3
            idleItem.isHidden = true  // shown only when server is running
            menu.addItem(idleItem)
        }
        
        menu.addItem(NSMenuItem.separator())
        
        // Actions
        menu.addItem(NSMenuItem(title: "Open Web UI", action: #selector(openWebUI), keyEquivalent: "o"))
        
        let toggleItem = NSMenuItem(title: "Start Server", action: #selector(toggleServer), keyEquivalent: "s")
        toggleItem.tag = 2
        menu.addItem(toggleItem)
        
        menu.addItem(NSMenuItem(title: "Restart Server", action: #selector(restartServer), keyEquivalent: "r"))
        menu.addItem(NSMenuItem.separator())
        
        // Utils
        menu.addItem(NSMenuItem(title: "View Logs", action: #selector(viewLogs), keyEquivalent: "l"))
        menu.addItem(NSMenuItem(title: "Edit Config", action: #selector(editConfig), keyEquivalent: "e"))
        menu.addItem(NSMenuItem.separator())
        
        // Update section
        menu.addItem(NSMenuItem(title: "Check for Updates", action: #selector(checkForUpdates), keyEquivalent: "u"))
        
        // Version/update status (tag 4) -- hidden until first check
        let updateItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        updateItem.tag = 4
        updateItem.isHidden = true
        menu.addItem(updateItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Login item toggle
        let loginItem = NSMenuItem(title: "Start at Login", action: #selector(toggleLoginItem), keyEquivalent: "")
        loginItem.state = isLoginItemEnabled() ? .on : .off
        menu.addItem(loginItem)
        menu.addItem(NSMenuItem.separator())
        
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))
        
        return menu
    }
    
    func updateStatus(running: Bool, port: Int) {
        DispatchQueue.main.async {
            self.statusItem.button?.title = running ? "○" : "✕"
            
            if let statusMenuItem = self.statusItem.menu?.item(withTag: 1) {
                statusMenuItem.title = running ? "OpenCode: Running on port \(port)" : "OpenCode: Stopped"
            }
            
            if let toggleItem = self.statusItem.menu?.item(withTag: 2) {
                toggleItem.title = running ? "Stop Server" : "Start Server"
            }
            
            // Manage idle watcher lifecycle based on server state
            if running {
                self.idleWatcher?.serverDidStart()
            } else {
                self.idleWatcher?.serverDidStop()
                if let idleItem = self.statusItem.menu?.item(withTag: 3) {
                    idleItem.isHidden = true
                }
            }
        }
    }
    
    // MARK: - IdleWatcherDelegate
    
    func idleWatcherDidTriggerTimeout() {
        Log.info("Idle timeout reached (\(config.idleTimeoutMinutes)m) -- auto-stopping server")
        DispatchQueue.main.async {
            self.stopServer()
            if let statusMenuItem = self.statusItem.menu?.item(withTag: 1) {
                statusMenuItem.title = "OpenCode: Stopped (idle timeout)"
            }
        }
    }
    
    func idleWatcherDidUpdateIdleTime(minutes: Int, timeout: Int) {
        DispatchQueue.main.async {
            if let idleItem = self.statusItem.menu?.item(withTag: 3) {
                idleItem.title = "Auto-stop: idle \(minutes)m / \(timeout)m"
                idleItem.isHidden = !self.monitor.isRunning
            }
        }
    }
    
    // MARK: - UpdateCheckerDelegate
    
    func updateCheckerDidFinish(result: UpdateCheckResult) {
        DispatchQueue.main.async {
            guard let updateItem = self.statusItem.menu?.item(withTag: 4) else { return }
            
            switch result {
            case .upToDate(let version):
                Log.info("Version check: v\(version) is latest")
                updateItem.title = "OpenCode v\(version) (latest)"
                updateItem.action = nil
                updateItem.isHidden = false
                
            case .updateAvailable(let current, let latest):
                Log.info("Update available: v\(current) -> v\(latest)")
                updateItem.title = "Update Available: v\(current) -> v\(latest)"
                updateItem.action = #selector(self.performUpgrade)
                updateItem.target = self
                updateItem.isHidden = false
                
            case .error(let message):
                Log.error("Update check failed: \(message)")
                updateItem.title = "Update check failed: \(message)"
                updateItem.action = nil
                updateItem.isHidden = false
            }
            
            // Re-enable the check button
            if let checkItem = self.statusItem.menu?.items.first(where: { $0.action == #selector(self.checkForUpdates) || $0.title == "Checking..." }) {
                checkItem.title = "Check for Updates"
                checkItem.action = #selector(self.checkForUpdates)
            }
        }
    }
    
    func updateCheckerDidFinishUpgrade(result: UpgradeResult) {
        DispatchQueue.main.async {
            guard let updateItem = self.statusItem.menu?.item(withTag: 4) else { return }
            
            // Re-enable the check button
            if let checkItem = self.statusItem.menu?.items.first(where: { $0.title == "Upgrading..." || $0.title == "Check for Updates" }) {
                if checkItem.tag != 4 {
                    checkItem.title = "Check for Updates"
                    checkItem.action = #selector(self.checkForUpdates)
                }
            }
            
            switch result {
            case .success(let oldVersion, let newVersion):
                Log.info("Upgrade succeeded: v\(oldVersion) -> v\(newVersion)")
                updateItem.title = "Updated: v\(oldVersion) -> v\(newVersion)"
                updateItem.action = nil
                updateItem.isHidden = false
                
                // Server needs restart to pick up the new binary
                if self.monitor.isRunning {
                    self.promptServerRestart(newVersion: newVersion)
                }
                
            case .alreadyCurrent(let version):
                Log.info("Upgrade: already at latest v\(version)")
                updateItem.title = "OpenCode v\(version) (latest)"
                updateItem.action = nil
                updateItem.isHidden = false
                
            case .failed(let output):
                Log.error("Upgrade failed: \(output)")
                let short = output.components(separatedBy: "\n").first ?? "Unknown error"
                updateItem.title = "Upgrade failed: \(short)"
                updateItem.action = #selector(self.performUpgrade)
                updateItem.target = self
                updateItem.isHidden = false
                self.showAlert(message: "Upgrade failed:\n\(output)")
                
            case .timeout:
                Log.error("Upgrade timed out after 120s")
                updateItem.title = "Upgrade timed out"
                updateItem.action = #selector(self.performUpgrade)
                updateItem.target = self
                updateItem.isHidden = false
                self.showAlert(message: "Upgrade timed out after 2 minutes.\nThe upgrade process may still be running in the background.\nTry again or run 'opencode upgrade' manually in a terminal.")
            }
        }
    }
    
    private func promptServerRestart(newVersion: String) {
        let alert = NSAlert()
        alert.messageText = "OpenCode updated to v\(newVersion)"
        alert.informativeText = "The server is still running the old version. Restart the server now to use the new version?"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Restart Server")
        alert.addButton(withTitle: "Later")
        
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            restartServer()
        }
    }
    
    @objc func checkForUpdates() {
        // Disable button while checking
        if let checkItem = statusItem.menu?.items.first(where: { $0.action == #selector(checkForUpdates) }) {
            checkItem.title = "Checking..."
            checkItem.action = nil
        }
        updateChecker.check()
    }
    
    @objc func performUpgrade() {
        if let updateItem = statusItem.menu?.item(withTag: 4) {
            updateItem.title = "Upgrading... (may take a minute)"
            updateItem.action = nil
        }
        updateChecker.upgrade()
    }
    
    @objc func openWebUI() {
        let url = URL(string: "http://\(config.hostname):\(config.port)/")!
        NSWorkspace.shared.open(url)
    }
    
    @objc func toggleServer() {
        if monitor.isRunning {
            stopServer()
        } else {
            startServer()
        }
    }
    
    @objc func restartServer() {
        stopServer()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            self.startServer()
        }
    }
    
    func startServer() {
        Log.info("Starting server on \(config.hostname):\(config.port)")
        let task = Process()
        task.launchPath = "/usr/bin/env"
        task.arguments = ["opencode", "serve", "--hostname", config.hostname, "--port", String(config.port)]
        task.currentDirectoryPath = config.workingDirectory
        
        do {
            try task.run()
            serverProcess = task
            Log.info("Server process launched (pid=\(task.processIdentifier))")
        } catch {
            Log.error("Failed to start server: \(error)")
            showAlert(message: "Failed to start server: \(error)")
        }
    }
    
    func stopServer() {
        // Strategy: find the PID actually listening on our port and kill it.
        // This works regardless of how the server was started (monitor, launchd,
        // manual) and regardless of what flags it was launched with.
        
        Log.info("Stopping server on port \(config.port)")
        
        // 1. Try the retained process reference first (if we started it)
        if let proc = serverProcess, proc.isRunning {
            Log.info("Terminating retained process (pid=\(proc.processIdentifier))")
            proc.terminate()
            serverProcess = nil
        }
        
        // 2. Find and kill the process listening on our port.
        //    `lsof -ti TCP:<port> -sTCP:LISTEN` outputs just the PID(s),
        //    one per line. -t = terse (PID only), -n -P = skip DNS/port name resolution.
        let findTask = Process()
        let pipe = Pipe()
        findTask.launchPath = "/usr/sbin/lsof"
        findTask.arguments = ["-ti", "TCP:\(config.port)", "-sTCP:LISTEN", "-n", "-P"]
        findTask.standardOutput = pipe
        findTask.standardError = FileHandle.nullDevice
        
        do {
            try findTask.run()
            findTask.waitUntilExit()
            
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            
            for pidString in output.components(separatedBy: "\n") {
                if let pid = Int32(pidString.trimmingCharacters(in: .whitespaces)), pid > 0 {
                    Log.info("Sending SIGTERM to server process (pid=\(pid))")
                    kill(pid, SIGTERM)
                }
            }
            if output.isEmpty {
                Log.warn("No process found listening on port \(config.port)")
            }
        } catch {
            Log.warn("lsof failed, falling back to pkill: \(error)")
            let fallback = Process()
            fallback.launchPath = "/bin/sh"
            fallback.arguments = ["-c", "pkill -f 'opencode serve'"]
            try? fallback.run()
        }
        
        idleWatcher?.serverDidStop()
    }
    
    @objc func viewLogs() {
        let logPath = "\(NSHomeDirectory())/Library/Logs/opencode/monitor.log"
        let url = URL(fileURLWithPath: logPath)
        NSWorkspace.shared.open(url)
    }
    
    @objc func editConfig() {
        let configPath = "\(NSHomeDirectory())/.config/opencode/server.json"
        let url = URL(fileURLWithPath: configPath)
        NSWorkspace.shared.open(url)
    }
    
    @objc func toggleLoginItem() {
        let service = SMAppService.mainApp
        let enabled = service.status == .enabled
        
        do {
            if enabled {
                try service.unregister()
            } else {
                try service.register()
            }
            
            if let item = statusItem.menu?.items.first(where: { $0.title == "Start at Login" }) {
                item.state = enabled ? .off : .on
            }
        } catch {
            showAlert(message: "Failed to toggle login item: \(error)")
        }
    }
    
    func isLoginItemEnabled() -> Bool {
        return SMAppService.mainApp.status == .enabled
    }
    
    @objc func quit() {
        idleWatcher?.stop()
        monitor.stop()
        NSApplication.shared.terminate(nil)
    }
    
    func showAlert(message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}

// MARK: - Protocols

protocol ServerMonitorDelegate: AnyObject {
    func updateStatus(running: Bool, port: Int)
}

protocol IdleWatcherDelegate: AnyObject {
    func idleWatcherDidTriggerTimeout()
    func idleWatcherDidUpdateIdleTime(minutes: Int, timeout: Int)
}

enum UpdateCheckResult {
    case upToDate(version: String)
    case updateAvailable(current: String, latest: String)
    case error(message: String)
}

protocol UpdateCheckerDelegate: AnyObject {
    func updateCheckerDidFinish(result: UpdateCheckResult)
    func updateCheckerDidFinishUpgrade(result: UpgradeResult)
}

enum UpgradeResult {
    case success(oldVersion: String, newVersion: String)
    case alreadyCurrent(version: String)
    case failed(output: String)
    case timeout
}

// MARK: - Server Monitor
class ServerMonitor {
    let config: ServerConfig
    weak var delegate: ServerMonitorDelegate?
    var timer: Timer?
    var isRunning = false
    
    init(config: ServerConfig, delegate: ServerMonitorDelegate) {
        self.config = config
        self.delegate = delegate
    }
    
    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { _ in
            self.checkStatus()
        }
        timer?.fire()
    }
    
    func stop() {
        timer?.invalidate()
        timer = nil
    }
    
    func checkStatus() {
        guard let url = URL(string: "http://\(config.hostname):\(config.port)/") else { return }
        
        var request = URLRequest(url: url)
        request.timeoutInterval = 2
        
        let task = URLSession.shared.dataTask(with: request) { _, response, error in
            let running = (response as? HTTPURLResponse)?.statusCode == 200
            self.isRunning = running
            self.delegate?.updateStatus(running: running, port: self.config.port)
        }
        task.resume()
    }
}

// MARK: - Update Checker (GitHub API + opencode --version)
class UpdateChecker {
    weak var delegate: UpdateCheckerDelegate?
    
    private static let releasesURL = "https://api.github.com/repos/anomalyco/opencode/releases/latest"
    
    init(delegate: UpdateCheckerDelegate) {
        self.delegate = delegate
    }
    
    /// Check for updates: get local version via `opencode --version`, then
    /// compare against the latest GitHub release. Total cost: ~250ms (one HTTP GET).
    func check() {
        // Step 1: Get local version (instant, in-process fork)
        getLocalVersion { localVersion in
            guard let local = localVersion else {
                self.delegate?.updateCheckerDidFinish(result: .error(message: "Could not get local version"))
                return
            }
            
            // Step 2: Get latest release from GitHub API (~250ms)
            self.getLatestRelease { latestVersion in
                guard let latest = latestVersion else {
                    self.delegate?.updateCheckerDidFinish(result: .error(message: "Could not reach GitHub"))
                    return
                }
                
                // Step 3: Compare versions
                if Self.isNewerVersion(latest: latest, current: local) {
                    self.delegate?.updateCheckerDidFinish(result: .updateAvailable(current: local, latest: latest))
                } else {
                    self.delegate?.updateCheckerDidFinish(result: .upToDate(version: local))
                }
            }
        }
    }
    
    /// Run the appropriate upgrade command based on how opencode was installed.
    ///
    /// Auto-detects install method from the binary path:
    ///   - mise shim  -> `mise upgrade aqua:anomalyco/opencode`
    ///   - homebrew   -> `brew upgrade anomalyco/tap/opencode`
    ///   - anything else -> `opencode upgrade --method curl`
    ///
    /// Flow: detect method -> get current version -> run upgrade (120s timeout) -> verify new version.
    func upgrade() {
        getLocalVersion { [weak self] preVersion in
            guard let self = self else { return }
            let oldVersion = preVersion ?? "unknown"
            
            DispatchQueue.global(qos: .userInitiated).async {
                let method = Self.detectInstallMethod()
                Log.info("Upgrade: detected install method: \(method)")
                
                let task = Process()
                let pipe = Pipe()
                let errPipe = Pipe()
                task.standardOutput = pipe
                task.standardError = errPipe
                
                switch method {
                case .mise(let misePath):
                    task.launchPath = misePath
                    task.arguments = ["upgrade", "aqua:anomalyco/opencode"]
                    
                case .brew(let brewPath):
                    task.launchPath = brewPath
                    task.arguments = ["upgrade", "anomalyco/tap/opencode"]
                    
                case .direct:
                    task.launchPath = "/usr/bin/env"
                    task.arguments = ["opencode", "upgrade", "--method", "curl"]
                }
                
                do {
                    try task.run()
                } catch {
                    self.delegate?.updateCheckerDidFinishUpgrade(result: .failed(output: "\(method) failed to launch: \(error.localizedDescription)"))
                    return
                }
                
                // Wait with a timeout (120s) so we don't hang forever
                let deadline = DispatchTime.now() + 120.0
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async {
                    task.waitUntilExit()
                    group.leave()
                }
                
                if group.wait(timeout: deadline) == .timedOut {
                    task.terminate()
                    self.delegate?.updateCheckerDidFinishUpgrade(result: .timeout)
                    return
                }
                
                let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                
                guard task.terminationStatus == 0 else {
                    self.delegate?.updateCheckerDidFinishUpgrade(result: .failed(output: stderr.isEmpty ? "Exit code \(task.terminationStatus)" : stderr))
                    return
                }
                
                // Verify the new version on disk
                let semaphore = DispatchSemaphore(value: 0)
                var newVersion: String?
                self.getLocalVersion { v in
                    newVersion = v
                    semaphore.signal()
                }
                semaphore.wait()
                
                let postVersion = newVersion ?? oldVersion
                
                if postVersion == oldVersion {
                    self.delegate?.updateCheckerDidFinishUpgrade(result: .alreadyCurrent(version: postVersion))
                } else {
                    self.delegate?.updateCheckerDidFinishUpgrade(result: .success(oldVersion: oldVersion, newVersion: postVersion))
                }
            }
        }
    }
    
    // MARK: - Install method detection
    
    private enum InstallMethod: CustomStringConvertible {
        case mise(path: String)    // mise manages the binary
        case brew(path: String)    // homebrew manages the binary
        case direct                // curl install, npm, or unknown -- use opencode upgrade --method curl
        
        var description: String {
            switch self {
            case .mise: return "mise"
            case .brew: return "brew"
            case .direct: return "opencode upgrade --method curl"
            }
        }
    }
    
    /// Detect how opencode was installed by checking `which opencode` path.
    ///
    /// - mise shim:  /Users/.../.local/share/mise/shims/opencode
    /// - brew:       /opt/homebrew/bin/opencode or /usr/local/bin/opencode (symlink into Cellar)
    /// - direct:     ~/.opencode/bin/opencode or anything else
    private static func detectInstallMethod() -> InstallMethod {
        // Resolve `which opencode`
        let whichTask = Process()
        let whichPipe = Pipe()
        whichTask.launchPath = "/usr/bin/which"
        whichTask.arguments = ["opencode"]
        whichTask.standardOutput = whichPipe
        whichTask.standardError = FileHandle.nullDevice
        
        guard (try? whichTask.run()) != nil else { return .direct }
        whichTask.waitUntilExit()
        
        let path = (String(data: whichPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Check for mise shim
        if path.contains("mise/shims") || path.contains("mise/installs") {
            // Find the mise binary -- check common locations
            let miseCandidates = [
                "/opt/homebrew/bin/mise",
                "/usr/local/bin/mise",
                "\(NSHomeDirectory())/.local/bin/mise",
                "/usr/bin/mise",
            ]
            for candidate in miseCandidates {
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    return .mise(path: candidate)
                }
            }
            // mise shim exists but can't find mise binary -- fall through to direct
            return .direct
        }
        
        // Check for homebrew
        if path.contains("/homebrew/") || path.contains("/Cellar/") || path.contains("/usr/local/bin/opencode") {
            // Find the brew binary
            let brewCandidates = [
                "/opt/homebrew/bin/brew",
                "/usr/local/bin/brew",
            ]
            for candidate in brewCandidates {
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    return .brew(path: candidate)
                }
            }
        }
        
        return .direct
    }
    
    // MARK: - Private
    
    private func getLocalVersion(completion: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let task = Process()
            let pipe = Pipe()
            
            task.launchPath = "/usr/bin/env"
            task.arguments = ["opencode", "--version"]
            task.standardOutput = pipe
            task.standardError = FileHandle.nullDevice
            
            do {
                try task.run()
                task.waitUntilExit()
            } catch {
                completion(nil)
                return
            }
            
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            completion(output?.isEmpty == false ? output : nil)
        }
    }
    
    private func getLatestRelease(completion: @escaping (String?) -> Void) {
        guard let url = URL(string: Self.releasesURL) else {
            completion(nil)
            return
        }
        
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        // GitHub API requires a User-Agent header
        request.setValue("OpenCodeMonitor", forHTTPHeaderField: "User-Agent")
        
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            guard let data = data, error == nil,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tagName = json["tag_name"] as? String else {
                completion(nil)
                return
            }
            
            // Strip leading "v" prefix (GitHub tags are "v1.2.3", opencode --version is "1.2.3")
            let version = tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName
            completion(version)
        }
        task.resume()
    }
    
    /// Numeric semver comparison. Returns true if `latest` is strictly newer than `current`.
    /// Handles cases like 1.9.0 vs 1.10.0 correctly (string comparison would fail).
    static func isNewerVersion(latest: String, current: String) -> Bool {
        let latestParts = latest.split(separator: ".").compactMap { Int($0) }
        let currentParts = current.split(separator: ".").compactMap { Int($0) }
        
        let count = max(latestParts.count, currentParts.count)
        for i in 0..<count {
            let l = i < latestParts.count ? latestParts[i] : 0
            let c = i < currentParts.count ? currentParts[i] : 0
            if l > c { return true }
            if l < c { return false }
        }
        return false  // equal
    }
}

// MARK: - Idle Watcher (SSE event stream listener)
//
// Subscribes to the opencode server's global SSE event stream (GET /global/event)
// and tracks the last time a meaningful event occurred. Events like message.created,
// message.part.updated, session.updated indicate real user/LLM activity. Heartbeats
// and connection events are filtered out as noise.
//
// Performance: single persistent HTTP connection, fully event-driven. Zero CPU
// between events -- the OS wakes the process only when SSE data arrives.
// A 30s Timer checks elapsed idle time and updates the menu.
class IdleWatcher: NSObject, URLSessionDataDelegate {
    let config: ServerConfig
    weak var delegate: IdleWatcherDelegate?
    
    private var idleTimer: Timer?
    private var lastActivityTime: Date = Date()
    private var isActive = false
    
    // SSE connection state
    private var sseSession: URLSession?
    private var sseTask: URLSessionDataTask?
    private var sseBuffer = Data()
    private var reconnectDelay: TimeInterval = 2.0
    
    // Events that do NOT count as user activity (noise)
    private static let noiseEvents: Set<String> = [
        "server.heartbeat",
        "server.connected",
    ]
    
    private let checkInterval: TimeInterval = 30.0
    
    init(config: ServerConfig, delegate: IdleWatcherDelegate) {
        self.config = config
        self.delegate = delegate
        super.init()
    }
    
    /// Called when the health check detects the server is running.
    func serverDidStart() {
        guard !isActive else { return }
        isActive = true
        lastActivityTime = Date()
        Log.info("Idle watcher: starting (timeout=\(config.idleTimeoutMinutes)m)")
        
        connectSSE()
        
        // Timer to periodically check elapsed idle time and update the menu
        idleTimer = Timer.scheduledTimer(withTimeInterval: checkInterval, repeats: true) { [weak self] _ in
            self?.checkIdleTimeout()
        }
    }
    
    /// Called when the server stops (manually, crash, or idle timeout).
    func serverDidStop() {
        guard isActive else { return }
        Log.info("Idle watcher: stopped")
        isActive = false
        disconnectSSE()
        idleTimer?.invalidate()
        idleTimer = nil
    }
    
    func stop() {
        serverDidStop()
    }
    
    // MARK: - SSE Connection
    
    private func connectSSE() {
        guard isActive else { return }
        
        guard let url = URL(string: "http://\(config.hostname):\(config.port)/global/event") else { return }
        
        // Use a dedicated URLSession with this object as the delegate so we
        // receive data incrementally via urlSession(_:dataTask:didReceive:)
        let sessionConfig = URLSessionConfiguration.default
        sessionConfig.timeoutIntervalForRequest = .infinity  // SSE streams are long-lived
        sessionConfig.timeoutIntervalForResource = .infinity
        
        sseSession = URLSession(configuration: sessionConfig, delegate: self, delegateQueue: nil)
        
        var request = URLRequest(url: url)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        
        sseBuffer = Data()
        sseTask = sseSession?.dataTask(with: request)
        sseTask?.resume()
        Log.info("Idle watcher: SSE connected to /global/event")
    }
    
    private func disconnectSSE() {
        sseTask?.cancel()
        sseTask = nil
        sseSession?.invalidateAndCancel()
        sseSession = nil
        sseBuffer = Data()
    }
    
    private func scheduleReconnect() {
        guard isActive else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + reconnectDelay) { [weak self] in
            self?.connectSSE()
        }
    }
    
    // MARK: - URLSessionDataDelegate (incremental SSE parsing)
    
    /// Called each time data arrives on the SSE stream.
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        sseBuffer.append(data)
        processSSEBuffer()
    }
    
    /// Called when the SSE connection completes (server closed it or error).
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error as? NSError, !(error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled) {
            Log.warn("Idle watcher: SSE disconnected (\(error.localizedDescription))")
        }
        // Connection dropped -- reconnect if we're still supposed to be active
        if isActive {
            scheduleReconnect()
        }
    }
    
    /// Parse complete SSE frames from the buffer.
    /// SSE format: "data: {json}\n\n" -- each frame ends with a double newline.
    private func processSSEBuffer() {
        guard let bufferString = String(data: sseBuffer, encoding: .utf8) else { return }
        
        // Split on double-newline (SSE frame delimiter)
        let frames = bufferString.components(separatedBy: "\n\n")
        
        // The last element is either empty (buffer ended with \n\n) or an
        // incomplete frame. Keep it in the buffer for the next data arrival.
        if frames.count > 1 {
            let lastFragment = frames.last ?? ""
            sseBuffer = lastFragment.data(using: .utf8) ?? Data()
            
            // Process all complete frames (everything except the last fragment)
            for i in 0..<(frames.count - 1) {
                handleSSEFrame(frames[i])
            }
        }
    }
    
    /// Extract the event type from an SSE frame and decide if it's activity.
    private func handleSSEFrame(_ frame: String) {
        // SSE frames look like:
        //   data: {"payload":{"type":"message.updated","properties":{...}}}
        //
        // /global/event wraps events in a "payload" object (may also include "directory").
        // /event uses the flat structure. We handle both for robustness.
        for line in frame.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("data:") else { continue }
            
            let jsonString = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            guard let jsonData = jsonString.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                continue
            }
            
            // Extract event type -- try nested "payload.type" first (global/event format),
            // then fall back to top-level "type" (per-instance /event format)
            let eventType: String?
            if let payload = json["payload"] as? [String: Any] {
                eventType = payload["type"] as? String
            } else {
                eventType = json["type"] as? String
            }
            
            guard let type = eventType else { continue }
            
            // Filter out noise events -- only real activity resets the timer
            if !Self.noiseEvents.contains(type) {
                lastActivityTime = Date()
            }
        }
    }
    
    // MARK: - Idle timeout check
    
    private func checkIdleTimeout() {
        guard isActive, config.idleTimeoutMinutes > 0 else { return }
        
        let idleMinutes = Int(Date().timeIntervalSince(lastActivityTime) / 60.0)
        delegate?.idleWatcherDidUpdateIdleTime(minutes: idleMinutes, timeout: config.idleTimeoutMinutes)
        
        if idleMinutes >= config.idleTimeoutMinutes {
            isActive = false
            disconnectSSE()
            idleTimer?.invalidate()
            idleTimer = nil
            delegate?.idleWatcherDidTriggerTimeout()
        }
    }
}

// MARK: - Config
struct ServerConfig {
    let port: Int
    let hostname: String
    let workingDirectory: String
    let autoStart: Bool
    let idleTimeoutMinutes: Int  // 0 = disabled
    
    static func load() -> ServerConfig {
        let configPath = "\(NSHomeDirectory())/.config/opencode/server.json"
        
        if let data = try? Data(contentsOf: URL(fileURLWithPath: configPath)),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return ServerConfig(
                port: json["port"] as? Int ?? 4096,
                hostname: json["hostname"] as? String ?? "127.0.0.1",
                workingDirectory: (json["workingDirectory"] as? String ?? "~/Documents").replacingOccurrences(of: "~", with: NSHomeDirectory()),
                autoStart: json["autoStart"] as? Bool ?? true,
                idleTimeoutMinutes: json["idleTimeoutMinutes"] as? Int ?? 20
            )
        }
        
        // Default config
        return ServerConfig(
            port: 4096,
            hostname: "127.0.0.1",
            workingDirectory: "\(NSHomeDirectory())/Documents",
            autoStart: true,
            idleTimeoutMinutes: 20
        )
    }
}

// MARK: - Logger
//
// Single-file structured log. Writes to ~/Library/Logs/opencode/monitor.log.
// Rotates when the file exceeds 512 KB (keeps one .old backup).
// Only logs events that matter: server lifecycle, idle watcher, updates, errors.
enum Log {
    private static let maxSize: UInt64 = 512 * 1024  // 512 KB
    private static let logDir = "\(NSHomeDirectory())/Library/Logs/opencode"
    private static let logPath = "\(logDir)/monitor.log"
    private static let oldPath = "\(logDir)/monitor.log.old"
    private static let fm = FileManager.default
    
    static func info(_ message: String) { write("INFO", message) }
    static func warn(_ message: String) { write("WARN", message) }
    static func error(_ message: String) { write("ERR ", message) }
    
    private static func write(_ level: String, _ message: String) {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "\(timestamp) [\(level)] \(message)\n"
        
        // Ensure directory exists
        try? fm.createDirectory(atPath: logDir, withIntermediateDirectories: true)
        
        // Create file if it doesn't exist
        if !fm.fileExists(atPath: logPath) {
            fm.createFile(atPath: logPath, contents: nil)
        }
        
        // Append
        if let handle = FileHandle(forWritingAtPath: logPath) {
            handle.seekToEndOfFile()
            handle.write(line.data(using: .utf8) ?? Data())
            handle.closeFile()
        }
        
        // Rotate if too large
        if let attrs = try? fm.attributesOfItem(atPath: logPath),
           let size = attrs[.size] as? UInt64, size > maxSize {
            try? fm.removeItem(atPath: oldPath)
            try? fm.moveItem(atPath: logPath, toPath: oldPath)
        }
    }
}

// MARK: - Main
let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
