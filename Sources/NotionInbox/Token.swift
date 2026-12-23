import Foundation

/// Keychain에서 Notion 공식 API 토큰을 읽는다. 값은 메모리에만 두고 저장하거나 기록하지 않는다.
enum Token {
    static let registerCommand = "security add-generic-password -U -a \"$USER\" -s notion-api-token -w"

    static func load() async -> String? {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
            process.arguments = ["find-generic-password", "-a", NSUserName(), "-s", "notion-api-token", "-w"]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let token = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return process.terminationStatus == 0 && !token.isEmpty ? token : nil
        }.value
    }
}
