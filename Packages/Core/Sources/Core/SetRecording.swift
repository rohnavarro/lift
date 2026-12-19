import Foundation

public struct MotionSample: Equatable, Sendable {
    /// Seconds since the start of the recording.
    public var t: Double
    /// User acceleration x, y, z (g); rotation rate x, y, z (rad/s);
    /// gravity x, y, z (g); attitude quaternion w, x, y, z.
    public var values: [Double]

    public init(t: Double, values: [Double]) {
        self.t = t
        self.values = values
    }
}

public struct HeartRateSample: Equatable, Sendable {
    public var t: Double
    public var bpm: Double

    public init(t: Double, bpm: Double) {
        self.t = t
        self.bpm = bpm
    }
}

/// One labeled set. The file is a `# {json}` line, a column header, then one row per motion sample.
public struct SetRecording: Sendable {
    public struct Info: Codable, Equatable, Sendable {
        public var schema = 1
        public var id: UUID
        public var exercise: Exercise
        public var reps: Int
        public var placement: Placement
        public var startedAt: Date
        public var device: String
        /// "left" or "right"; nil when recorded by the iPhone.
        public var wrist: String?

        public init(
            id: UUID = UUID(), exercise: Exercise, reps: Int, placement: Placement,
            startedAt: Date, device: String, wrist: String? = nil
        ) {
            self.id = id
            self.exercise = exercise
            self.reps = reps
            self.placement = placement
            self.startedAt = startedAt
            self.device = device
            self.wrist = wrist
        }
    }

    public static let columns = "t,ax,ay,az,rx,ry,rz,gx,gy,gz,qw,qx,qy,qz,hr"

    public var info: Info
    public var motion: [MotionSample]
    public var heartRate: [HeartRateSample]

    public init(info: Info, motion: [MotionSample], heartRate: [HeartRateSample]) {
        self.info = info
        self.motion = motion
        self.heartRate = heartRate
    }

    public var fileName: String {
        "\(info.exercise.rawValue)_\(info.reps)reps_\(info.placement.rawValue)_\(info.id.uuidString.prefix(8)).csv"
    }

    /// `hr` is filled only on the first row at or after each heart rate reading.
    public func csv() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        var lines = ["# " + String(decoding: try encoder.encode(info), as: UTF8.self), Self.columns]
        lines.reserveCapacity(motion.count + 2)

        var pending = heartRate.sorted { $0.t < $1.t }[...]
        for sample in motion {
            var bpm = ""
            while let next = pending.first, next.t <= sample.t {
                bpm = String(format: "%.0f", next.bpm)
                pending.removeFirst()
            }
            let values = sample.values.map { String(format: "%.5f", $0) }
            lines.append(([String(format: "%.4f", sample.t)] + values + [bpm]).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Reads the metadata without loading the samples.
    public static func info(ofFileAt url: URL) throws -> Info {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let head = try handle.read(upToCount: 4096) ?? Data()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Info.self, from: head.prefix { $0 != UInt8(ascii: "\n") }.dropFirst(2))
    }
}
