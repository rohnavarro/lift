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
        /// nil when recorded during a workout, where an exercise only has a name.
        public var exercise: Exercise?
        public var name: String?
        /// During a workout this is the count of the app until the user has confirmed or corrected it (`confirmed`).
        public var reps: Int
        public var placement: Placement
        public var startedAt: Date
        public var device: String
        /// "left" or "right"; nil when recorded by the iPhone.
        public var wrist: String?
        /// The set of the workout this records. nil for a recording made on its own, or in a workout done only on the watch.
        public var setID: UUID?
        /// How a set of a workout is counted. nil when unknown.
        public var pattern: MovementPattern?
        /// The user said `reps` is right, or corrected it, in a workout.
        public var confirmed: Bool?

        /// Under which movement calibration learns from it. nil while `reps` is only what the app counted, or the movement is unknown.
        public var calibrationPattern: MovementPattern? {
            exercise?.pattern ?? (confirmed == true ? pattern : nil)
        }

        public init(
            id: UUID = UUID(), exercise: Exercise?, name: String? = nil, reps: Int, placement: Placement,
            startedAt: Date, device: String, wrist: String? = nil
        ) {
            self.id = id
            self.exercise = exercise
            self.name = name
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
        let words = (info.name ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let exercise = info.exercise?.rawValue ?? (words.isEmpty ? "set" : words.joined(separator: "_"))
        return "\(exercise)_\(info.reps)reps_\(info.placement.rawValue)_\(info.id.uuidString.prefix(8)).csv"
    }

    private static func head(_ info: Info) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return "# " + String(decoding: try encoder.encode(info), as: UTF8.self)
    }

    /// The file with this metadata instead of its own. The samples are kept byte for byte.
    public static func relabel(_ file: Data, as info: Info) throws -> Data {
        guard let end = file.firstIndex(of: UInt8(ascii: "\n")) else { throw CSVError(line: 1, reason: "no metadata") }
        return Data(try head(info).utf8) + file[end...]
    }

    /// `hr` is filled only on the first row at or after each heart rate reading.
    public func csv() throws -> String {
        var lines = [try Self.head(info), Self.columns]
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

extension [CompletedWorkout] {
    /// The recordings whose label differs from what the user said in these workouts, as they should be.
    /// Only the newest recording of a set can be confirmed: those before it were marked "Not a set".
    public func relabeled(_ recordings: [SetRecording.Info]) -> [SetRecording.Info] {
        let sets = Dictionary(
            flatMap(\.exercises).flatMap(\.sets).compactMap { set in set.id.map { ($0, set) } },
            uniquingKeysWith: { first, _ in first })
        let newest = Dictionary(
            recordings.compactMap { info in info.setID.map { ($0, info) } },
            uniquingKeysWith: { $0.startedAt >= $1.startedAt ? $0 : $1 })
        return recordings.compactMap { old in
            guard let setID = old.setID, let set = sets[setID] else { return nil }
            var new = old
            new.confirmed = nil
            if newest[setID]?.id == old.id, set.confirmed == true, set.reps > 0 { (new.reps, new.confirmed) = (set.reps, true) }
            return new == old ? nil : new
        }
    }
}

/// The line (counting non-empty lines from 1) that `SetRecording(csv:)` could not read.
public struct CSVError: Error, Equatable {
    public var line: Int
    public var reason: String
}

extension SetRecording {
    /// The inverse of `csv()`. A heart rate lands on the row that carried it.
    public init(csv: String) throws {
        let lines = csv.split(whereSeparator: \.isNewline)
        guard let head = lines.first, head.hasPrefix("# ") else { throw CSVError(line: 1, reason: "no metadata") }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let info = try? decoder.decode(Info.self, from: Data(head.dropFirst(2).utf8)), info.schema == 1 else {
            throw CSVError(line: 1, reason: "unreadable metadata")
        }
        guard lines.count >= 2, lines[1] == Self.columns else { throw CSVError(line: 2, reason: "unexpected columns") }

        var motion: [MotionSample] = []
        var heartRate: [HeartRateSample] = []
        for (index, line) in lines.dropFirst(2).enumerated() {
            let fail = CSVError(line: index + 3, reason: "bad row")
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count == 15 else { throw fail }
            let numbers = fields.dropLast().compactMap { Double($0) }
            guard numbers.count == 14, numbers.allSatisfy(\.isFinite) else { throw fail }
            motion.append(MotionSample(t: numbers[0], values: Array(numbers.dropFirst())))
            if !fields[14].isEmpty {
                guard let bpm = Double(fields[14]), bpm.isFinite else { throw fail }
                heartRate.append(HeartRateSample(t: numbers[0], bpm: bpm))
            }
        }
        self.init(info: info, motion: motion, heartRate: heartRate)
    }
}
