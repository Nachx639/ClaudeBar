import SwiftUI
import Foundation
import Combine

// MARK: - Constants & Theme

struct Theme {
    static let bgMain = Color(red: 0.10, green: 0.10, blue: 0.12)
    static let cardBg = Color(red: 0.16, green: 0.16, blue: 0.18)
    static let accentBlue = Color(red: 0.2, green: 0.6, blue: 1.0)
    static let accentPurple = Color(red: 0.6, green: 0.4, blue: 0.9)
    static let textPrimary = Color.white
    static let textSecondary = Color.gray
    static let badgeBg = Color.green.opacity(0.2)
    static let badgeText = Color.green
    
    static let brandColor1 = Color(red: 0.9, green: 0.5, blue: 0.4)
    static let brandColor2 = Color(red: 0.8, green: 0.3, blue: 0.2)
    
    // Gradient for the header text/icon
    static let brandGradient = LinearGradient(
        colors: [brandColor1, brandColor2],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// MARK: - Data Models

class UsageViewModel: ObservableObject {
    @Published var last5hUsage: Int = 0
    @Published var last24hUsage: Int = 0
    @Published var sessionLimit: Int = 100_000 // TIER 4 assumption or similar
    @Published var dailyLimit: Int = 1_000_000 // Assumption
    @Published var isLoading: Bool = false
    @Published var lastUpdated: Date = Date()
    @Published var userEmail: String = "Claude User"
    
    private var timer: Timer?
    
    init() {
        self.userEmail = getGitEmail() ?? "Claude User"
        refresh()
        // Refresh every 5 minutes by default
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }
    
    private func getGitEmail() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["config", "user.email"]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !output.isEmpty {
                return output
            }
        } catch {
            return nil
        }
        return nil
    }
    
    func refresh() {
        /* UI State updates immediately */
        withAnimation { isLoading = true }
        
        DispatchQueue.global(qos: .userInitiated).async {
            let fileManager = FileManager.default
            let homeURL = fileManager.homeDirectoryForCurrentUser
            let projectsURL = homeURL.appendingPathComponent(".claude/projects")
            
            let now = Date()
            let fiveHoursAgo = now.addingTimeInterval(-5 * 3600)
            let twentyFourHoursAgo = now.addingTimeInterval(-24 * 3600)
            
            var tokens5h = 0
            var tokens24h = 0
            
            if let enumerator = fileManager.enumerator(at: projectsURL, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
                for case let fileURL as URL in enumerator {
                    guard fileURL.pathExtension == "jsonl" else { continue }
                    
                    // Quick check on date
                    if let res = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]),
                       let date = res.contentModificationDate, date < twentyFourHoursAgo {
                        continue
                    }
                    
                    // Parse
                    if let data = try? Data(contentsOf: fileURL),
                       let content = String(data: data, encoding: .utf8) {
                        content.enumerateLines { line, _ in
                            guard let lineData = line.data(using: .utf8),
                                  let json = try? JSONSerialization.jsonObject(with: lineData, options: []) as? [String: Any],
                                  let timestampStr = json["timestamp"] as? String else { return }
                            
                            let formatter = ISO8601DateFormatter()
                            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                            
                            // Fallback if fractional seconds are missing in some logs
                            var dateObj = formatter.date(from: timestampStr)
                            if dateObj == nil {
                                formatter.formatOptions = [.withInternetDateTime]
                                dateObj = formatter.date(from: timestampStr)
                            }

                            if let date = dateObj {
                                if date > twentyFourHoursAgo {
                                    if let msg = json["message"] as? [String: Any],
                                       let usage = msg["usage"] as? [String: Any] {
                                        let total = (usage["input_tokens"] as? Int ?? 0) + (usage["output_tokens"] as? Int ?? 0)
                                        tokens24h += total
                                        if date > fiveHoursAgo {
                                            tokens5h += total
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            
            DispatchQueue.main.async {
                withAnimation {
                    self.last5hUsage = tokens5h
                    self.last24hUsage = tokens24h
                    self.lastUpdated = Date()
                    self.isLoading = false
                }
            }
        }
    }
}

// MARK: - Components

struct ProgressBar: View {
    let value: Int
    let total: Int
    let color: Color
    
    var progress: Double {
        guard total > 0 else { return 0 }
        return min(Double(value) / Double(total), 1.0)
    }
    
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                // Track
                RoundedRectangle(cornerRadius: 3)
                    .frame(width: geometry.size.width, height: 6)
                    .foregroundColor(Color.gray.opacity(0.3))
                
                // Fill
                RoundedRectangle(cornerRadius: 3)
                    .frame(width: max(geometry.size.width * progress, 0), height: 6)
                    .foregroundColor(color)
                    .animation(.spring(), value: progress)
            }
        }
        .frame(height: 6)
    }
}

struct Card<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .padding(14)
        .background(Theme.cardBg)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.05), lineWidth: 1)
        )
    }
}

struct ClaudeLogo: View {
    var size: CGFloat = 24
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22)
                .fill(Theme.brandGradient)
                .frame(width: size, height: size)
            
            Text("C")
                .font(.system(size: size * 0.6, weight: .bold, design: .serif))
                .foregroundColor(.white)
                .shadow(color: Color.black.opacity(0.2), radius: 0, x: 0, y: 1)
        }
    }
}

// MARK: - Main View

struct ContentView: View {
    @StateObject var vm: UsageViewModel
    @State private var hoveredRefresh = false
    
    var timeAgo: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: vm.lastUpdated, relativeTo: Date())
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                ClaudeLogo(size: 26)
                Text("ClaudeBar")
                    .font(.headline)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                Spacer()
            }
            .padding([.horizontal, .top], 16)
            .padding(.bottom, 12)
            
            ScrollView {
                VStack(spacing: 12) {
                    // Account Card
                    Card {
                        HStack(alignment: .top) {
                            Image(systemName: "person.circle.fill")
                                .font(.system(size: 24))
                                .foregroundColor(Color.gray)
                                .padding(.top, 2)
                            
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Account")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                                
                                Text(vm.userEmail)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundColor(.white)
                                
                                HStack(spacing: 8) {
                                    Text("Pro Plan")
                                        .font(.caption2)
                                        .fontWeight(.bold)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.blue.opacity(0.2))
                                        .foregroundColor(Color.blue)
                                        .cornerRadius(4)
                                    
                                    Text("CLI v2.0") // Assuming latest
                                        .font(.caption2)
                                        .fontWeight(.bold)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Theme.badgeBg)
                                        .foregroundColor(Theme.badgeText)
                                        .cornerRadius(4)
                                }
                                .padding(.top, 4)
                            }
                        }
                    }
                    
                    // Usage Stats Card
                    Card {
                        HStack {
                            Image(systemName: "chart.bar.xaxis")
                                .foregroundColor(Theme.textSecondary)
                            Text("Usage Stats")
                                .font(.subheadline)
                                .foregroundColor(Theme.textSecondary)
                        }
                        
                        // 24h Limits
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.caption)
                                    .foregroundColor(.gray)
                                Text("Daily Token Usage")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                Spacer()
                                Text("\(vm.last24hUsage) / \(vm.dailyLimit)")
                                    .font(.caption)
                                    .foregroundColor(.gray)
                            }
                            ProgressBar(value: vm.last24hUsage, total: vm.dailyLimit, color: Theme.accentBlue)
                        }
                        .padding(.top, 4)
                        
                        // 5h Limits
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "bolt.fill")
                                    .font(.caption)
                                    .foregroundColor(.yellow)
                                Text("Session Load (5h)")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                Spacer()
                                Text("\(vm.last5hUsage) / \(vm.sessionLimit)")
                                    .font(.caption)
                                    .foregroundColor(.gray)
                            }
                            ProgressBar(value: vm.last5hUsage, total: vm.sessionLimit, color: Theme.brandColor1)
                        }
                    }
                    
                    // Time updated
                    HStack {
                        Image(systemName: "clock")
                            .font(.caption)
                        Text("Updated \(timeAgo)")
                            .font(.caption)
                        Spacer()
                    }
                    .foregroundColor(Theme.textSecondary)
                    .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
            }
            
            // Footer
            VStack(spacing: 0) {
                Divider()
                    .background(Color.white.opacity(0.1))
                
                HStack {
                    Menu {
                        Button("1 min") {}
                        Button("5 min") {}
                        Button("15 min") {}
                    } label: {
                        HStack(spacing: 4) {
                            Text("Refresh every")
                            Text("5 min").padding(4).background(Color.black.opacity(0.2)).cornerRadius(4)
                        }
                        .font(.caption)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    
                    Spacer()
                    
                    Button(action: {
                        vm.refresh()
                    }) {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                                .rotationEffect(.degrees(vm.isLoading ? 360 : 0))
                                .animation(vm.isLoading ? Animation.linear(duration: 1).repeatForever(autoreverses: false) : .default, value: vm.isLoading)
                            Text("Refresh")
                        }
                        .font(.caption)
                        .fontWeight(.medium)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.1))
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    
                    Button(action: {
                        NSApplication.shared.terminate(nil)
                    }) {
                        Image(systemName: "power")
                            .font(.caption)
                            .padding(6)
                            .background(Color.red.opacity(0.1))
                            .foregroundColor(.red)
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(Theme.bgMain.opacity(0.5))
            }
        }
        .background(Theme.bgMain)
        .frame(width: 320, height: 420)
        .cornerRadius(0) // Window takes care of corners usually
    }
}

// MARK: - App Entry

@main
struct ClaudeBarApp: App {
    @StateObject private var vm = UsageViewModel()
    
    func getIcon() -> Image {
        let size = NSSize(width: 20, height: 20)
        let image = NSImage(size: size, flipped: false) { rect in
            // Define Gradient (Claude Brand Colors)
            let color1 = NSColor(red: 0.9, green: 0.5, blue: 0.35, alpha: 1.0) // Lighter Orange
            let color2 = NSColor(red: 0.8, green: 0.3, blue: 0.2, alpha: 1.0)  // Darker Terra
            let gradient = NSGradient(starting: color1, ending: color2)
            
            // Draw Background (Rounded Rect with Gradient)
            let bgPath = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 20, height: 20), xRadius: 5, yRadius: 5)
            gradient?.draw(in: bgPath, angle: -45)
            
            // Draw "C" (White, Crisp)
            let text = "C" as NSString
            let font = NSFont(name: "Georgia-Bold", size: 13) ?? NSFont.boldSystemFont(ofSize: 13)
            let textColor = NSColor.white
            
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: textColor,
                // Add subtle shadow for depth
                .shadow: {
                    let s = NSShadow()
                    s.shadowOffset = NSSize(width: 0, height: -1)
                    s.shadowBlurRadius = 0
                    s.shadowColor = NSColor.black.withAlphaComponent(0.2)
                    return s
                }()
            ]
            
            let stringSize = text.size(withAttributes: attrs)
            let x = (20 - stringSize.width) / 2
            let y = (20 - stringSize.height) / 2 - 0.5
            
            text.draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
            
            return true
        }
        image.isTemplate = false
        return Image(nsImage: image)
    }

    var body: some Scene {
        MenuBarExtra {
            ContentView(vm: vm)
        } label: {
            getIcon()
        }
        .menuBarExtraStyle(.window) // Requires macOS 13.0+
    }
}
