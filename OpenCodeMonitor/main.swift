import Cocoa
import ServiceManagement

// MARK: - App Delegate
class AppDelegate: NSObject, NSApplicationDelegate, ServerMonitorDelegate {
    var statusItem: NSStatusItem!
    var monitor: ServerMonitor!
    var config: ServerConfig!
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Load config
        config = ServerConfig.load()
        
        // Setup menu bar
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.font = NSFont.systemFont(ofSize: 14)
        statusItem.button?.title = "○"
        statusItem.menu = createMenu()
        
        // Start monitoring
        monitor = ServerMonitor(config: config, delegate: self)
        monitor.start()
    }
    
    func createMenu() -> NSMenu {
        let menu = NSMenu()
        
        // Status item
        let statusItem = NSMenuItem(title: "OpenCode: Checking...", action: nil, keyEquivalent: "")
        statusItem.tag = 1
        menu.addItem(statusItem)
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
            
            if let statusItem = self.statusItem.menu?.item(withTag: 1) {
                statusItem.title = running ? "OpenCode: Running on port \(port)" : "OpenCode: Stopped"
            }
            
            if let toggleItem = self.statusItem.menu?.item(withTag: 2) {
                toggleItem.title = running ? "Stop Server" : "Start Server"
            }
        }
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
        let task = Process()
        task.launchPath = "/usr/bin/env"
        task.arguments = ["opencode", "serve", "--hostname", config.hostname, "--port", String(config.port)]
        task.currentDirectoryPath = config.workingDirectory
        
        do {
            try task.run()
        } catch {
            showAlert(message: "Failed to start server: \(error)")
        }
    }
    
    func stopServer() {
        let task = Process()
        task.launchPath = "/bin/sh"
        task.arguments = ["-c", "pkill -f 'opencode serve'"]
        try? task.run()
    }
    
    @objc func viewLogs() {
        let logPath = "\(NSHomeDirectory())/Library/Logs/opencode/server.log"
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
        NSApplication.shared.terminate(nil)
    }
    
    func showAlert(message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}

// MARK: - Protocol
protocol ServerMonitorDelegate: AnyObject {
    func updateStatus(running: Bool, port: Int)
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

// MARK: - Config
struct ServerConfig {
    let port: Int
    let hostname: String
    let workingDirectory: String
    
    static func load() -> ServerConfig {
        let configPath = "\(NSHomeDirectory())/.config/opencode/server.json"
        
        if let data = try? Data(contentsOf: URL(fileURLWithPath: configPath)),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return ServerConfig(
                port: json["port"] as? Int ?? 4096,
                hostname: json["hostname"] as? String ?? "127.0.0.1",
                workingDirectory: (json["workingDirectory"] as? String ?? "~/Documents").replacingOccurrences(of: "~", with: NSHomeDirectory())
            )
        }
        
        // Default config
        return ServerConfig(
            port: 4096,
            hostname: "127.0.0.1",
            workingDirectory: "\(NSHomeDirectory())/Documents"
        )
    }
}

// MARK: - Main
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
