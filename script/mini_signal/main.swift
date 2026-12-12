import Darwin
import Foundation

let arguments = CommandLine.arguments.dropFirst()
let colors = arguments.compactMap(MiniSignalColor.init(rawValue:))
guard !colors.isEmpty, colors.count == arguments.count else {
    FileHandle.standardError.write(Data("Usage: ./script/mini_signal.sh {red|yellow|green|off} [...]\n".utf8))
    exit(2)
}

guard let port = MiniSignalPort.connected().first else {
    FileHandle.standardError.write(Data("No Mini Signal CDC device found. Check the USB data cable and firmware.\n".utf8))
    exit(1)
}

do {
    let serial = try MiniSignalSerial(port: port)
    while try !serial.pollHandshake() {
        Thread.sleep(forTimeInterval: 0.05)
    }
    print("Mini Signal v1 at \(port.path)")
    for (index, color) in colors.enumerated() {
        try serial.set(color)
        print("Sent \(color.rawValue)")
        let last = index == colors.count - 1
        // Keep the port open to show the last active color expiring without a heartbeat.
        Thread.sleep(forTimeInterval: last ? (color == .off ? 0.15 : 4) : 1)
    }
} catch {
    FileHandle.standardError.write(Data("Mini Signal: \(error.localizedDescription)\n".utf8))
    exit(1)
}
