import Foundation

enum MiniSignalCompletionFlashTiming {
    static let gap: Duration = .milliseconds(140)
    static let green: Duration = .milliseconds(420)
}

enum MiniSignalLEDTest: String, CaseIterable, Identifiable {
    case statusColors, rgbChannels, agentTurn, dayNightBrightness

    enum Output: Equatable {
        case status(MiniSignalColor)
        case blue
    }

    struct Step {
        let output: Output
        let message: String
        var duration: Duration = .seconds(1)
        var brightness: UInt8?
    }

    var id: Self { self }

    var title: String {
        switch self {
        case .statusColors: "Status colors"
        case .rgbChannels: "RGB channels"
        case .agentTurn: "Agent turn"
        case .dayNightBrightness: "Day / night brightness"
        }
    }

    var summary: String {
        switch self {
        case .statusColors: "Check the red, yellow, and green signals used by Agent Light."
        case .rgbChannels: "Check the red, green, and blue channels one at a time."
        case .agentTurn: "Preview work, an input request, and the completion flash."
        case .dayNightBrightness: "Compare your usual brightness with the night level."
        }
    }

    func steps(brightness: UInt8) -> [Step] {
        switch self {
        case .statusColors:
            let cycle = [
                Step(output: .status(.red), message: "Red · Failed"),
                Step(output: .status(.yellow), message: "Yellow · Needs input"),
                Step(output: .status(.green), message: "Green · Working"),
            ]
            return cycle + cycle
        case .rgbChannels:
            return [
                Step(output: .status(.red), message: "Red channel"),
                Step(output: .status(.green), message: "Green channel"),
                Step(output: .blue, message: "Blue channel"),
            ]
        case .agentTurn:
            return [
                Step(output: .status(.green), message: "Working"),
                Step(output: .status(.yellow), message: "Waiting for input"),
                Step(output: .status(.green), message: "Working again"),
                Step(output: .status(.off), message: "Turn completed", duration: MiniSignalCompletionFlashTiming.gap),
                Step(output: .status(.green), message: "Completion flash", duration: MiniSignalCompletionFlashTiming.green),
            ]
        case .dayNightBrightness:
            return [
                Step(output: .status(.green), message: "Day brightness", duration: .seconds(2), brightness: brightness),
                Step(output: .status(.green), message: "Night brightness", duration: .seconds(2), brightness: MiniSignalModes.nightBrightness(brightness)),
            ]
        }
    }

    @MainActor
    func play(brightness: UInt8, show: (Step) throws -> Void) async throws {
        for step in steps(brightness: brightness) {
            try Task.checkCancellation()
            try show(step)
            try await Task.sleep(for: step.duration)
        }
    }
}
