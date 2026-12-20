/// Raw values are written to CSV files: never rename one.
public enum Exercise: String, Codable, CaseIterable, Identifiable, Sendable {
    case benchPress = "bench_press"
    case overheadPress = "overhead_press"
    case latPulldown = "lat_pulldown"
    case seatedRow = "seated_row"
    case bicepsCurl = "biceps_curl"
    case tricepsPushdown = "triceps_pushdown"
    case legPress = "leg_press"
    case legExtension = "leg_extension"
    case legCurl = "leg_curl"
    case squat

    public var id: String { rawValue }

    public var pattern: MovementPattern {
        switch self {
        case .benchPress, .overheadPress, .tricepsPushdown: .push
        case .latPulldown, .seatedRow, .bicepsCurl: .pull
        case .legPress, .legExtension, .legCurl: .legMachine
        case .squat: .squat
        }
    }
}

/// Groups exercises that share detection parameters. Raw values are written to plan files.
public enum MovementPattern: String, Codable, CaseIterable, Sendable {
    case push, pull
    case legMachine = "leg_machine"
    case squat
}

/// Where the recording device was during the set. Raw values are written to CSV files.
public enum Placement: String, Codable, CaseIterable, Sendable {
    case wrist
    case phoneMachine = "phone_machine"
    case phonePocket = "phone_pocket"

    /// The wrist barely moves on leg machines and squats.
    public init(for pattern: MovementPattern?) {
        self = switch pattern {
        case .legMachine: .phoneMachine
        case .squat: .phonePocket
        case .push, .pull, nil: .wrist
        }
    }
}
