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
}

/// Where the recording device was during the set. Raw values are written to CSV files.
public enum Placement: String, Codable, CaseIterable, Sendable {
    case wrist
    case phoneMachine = "phone_machine"
    case phonePocket = "phone_pocket"
}
