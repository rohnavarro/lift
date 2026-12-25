import ARKit
import AVFoundation
import Core
import SwiftUI

/// Where the user is looking, from the front camera. Delegate callbacks arrive on the main queue.
@MainActor
final class GazeTracker: NSObject, ARSessionDelegate {
    private let session = ARSession()
    private(set) var isLooking = false
    private(set) var failed = false

    var isSupported: Bool { ARFaceTrackingConfiguration.isSupported }

    func start() {
        guard isSupported else { return }
        session.delegate = self
        session.run(ARFaceTrackingConfiguration(), options: [.resetTracking, .removeExistingAnchors])
    }

    func stop() { session.pause() }

    nonisolated func session(_ session: ARSession, didFailWithError error: Error) {
        MainActor.assumeIsolated { failed = true }
    }

    nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let anchor = frame.anchors.compactMap { $0 as? ARFaceAnchor }.first
        var head = (yaw: Float(0), pitch: Float(0))
        var eyes = (yaw: Float(0), pitch: Float(0))
        if let anchor {
            // The face looks along its +z; in camera space that is +z too when it faces the screen.
            let z = (frame.camera.transform.inverse * anchor.transform).columns.2
            head = (atan2(z.x, z.z), asin(max(-1, min(1, z.y))))
            let p = anchor.lookAtPoint
            eyes = (atan2(p.x, p.z), atan2(p.y, p.z))
        }
        let looking = Gaze.isLooking(
            faceFound: anchor?.isTracked ?? false, headYaw: head.yaw, headPitch: head.pitch,
            eyeYaw: eyes.yaw, eyePitch: eyes.pitch)
        MainActor.assumeIsolated { isLooking = looking }
    }
}

/// The morning oath: it only moves while the camera sees you looking at it, or by time when it can't.
/// The oath has no skip; "Not going today" only unlocks the apps, through the report.
struct OathView: View {
    let onDone: () -> Void

    @State private var reader = OathReader(text: WakeShared.oath ?? Self.provisional)
    @State private var tracker = GazeTracker()
    @State private var mode = OathMode.gaze
    @State private var justifies = false
    @State private var looking = false
    @State private var last = Date.now
    @State private var finished = false
    @State private var position = ScrollPosition()
    @Environment(\.dynamicTypeSize) private var typeSize

    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    /// Until the coach writes one, in Oath.txt of the user's language.
    static let provisional = Bundle.main.url(forResource: "Oath", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Morning oath").font(.headline)
                Group {
                    switch mode {
                    case .gaze: Text("Read it to the end. It only moves while you look at the screen.")
                    case .cameraOff: Text("Camera access is off, so the oath passes by time.")
                    case .noFaceTracking: Text("This device can't follow your eyes, so the oath passes by time.")
                    }
                }
                .font(.footnote).foregroundStyle(.secondary)
            }
            let penalty = WakeShared.penalty()
            if !penalty.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Penalty day", systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(Color.partial)
                    ForEach(penalty, id: \.self) { reason in
                        switch reason {
                        case .twoInARow: Text("Two misses in a row.")
                        case .weekLost: Text("The week can no longer reach its goal.")
                        }
                    }
                    Text("Only the gym unlocks the apps today. An accepted report unlocks them 60 minutes later.")
                        .foregroundStyle(.secondary)
                    TestNote()
                }
                .font(.subheadline)
            }
            if let plan = WakeShared.store.lastPlan(before: WakeShared.today()) {
                Text("Your plan: \(plan)").font(.subheadline).foregroundStyle(.secondary)
            }
            if typeSize.isAccessibilitySize {
                words
            } else {
                ScrollView { words }.followingNewWords()
            }
            switch mode {
            case .gaze:
                Label {
                    if looking { Text("The camera sees you reading") } else { Text("Look at the screen to continue") }
                } icon: {
                    Image(systemName: looking ? "eye.fill" : "eye.slash.fill")
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(looking ? Color.primary : .secondary)
                .accessibilityElement(children: .combine)
            case .cameraOff:
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(PillButtonStyle(fills: true))
            case .noFaceTracking:
                EmptyView()
            }
            ProgressView(value: reader.progress).tint(.plate)
                .accessibilityLabel(Text("Oath progress"))
        }
        .padding()
    }

    /// The paragraph being read is bright, the ones already read are dim.
    private var words: some View {
        let visible = reader.visible
        let start = visible.lastIndex(of: "\n").map { visible.index(after: $0) } ?? visible.startIndex
        var read = AttributedString(visible[..<start])
        read.foregroundColor = .primary.opacity(0.3)
        return Text(read + AttributedString(visible[start...]))
            .font(.largeTitle.bold()).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        Group {
            // Large text takes more than the screen: then everything scrolls, not just the oath.
            if typeSize.isAccessibilitySize {
                ScrollView { content }.followingNewWords()
                    .scrollPosition($position)
                    // The anchor only follows from the bottom, and here the words start below the screen. A user who scrolls takes over.
                    .onChange(of: reader.visibleWords) {
                        if !position.isPositionedByUser { position.scrollTo(edge: .bottom) }
                    }
            } else {
                content
            }
        }
        // The lock strip is under this screen.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if WakeShared.releasedDay != WakeShared.today() {
                Button("Not going today") { justifies = true }
                    .buttonStyle(PillButtonStyle(fills: true))
                    .padding([.horizontal, .bottom]).padding(.top, 4)
                    .background(Color.screen)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screen()
        .interactiveDismissDisabled()
        .sheet(isPresented: $justifies) {
            MissReviewView(day: WakeShared.today(), purpose: .unlockToday) { justifies = false }
        }
        .task { await begin() }
        .onDisappear { tracker.stop() }
        .onReceive(tick) { now in
            // Capped: coming back from the background must not read the oath by itself.
            let dt = min(now.timeIntervalSince(last), 0.5)
            last = now
            // Paused under the report: finishing would close it while it is being written.
            guard !finished, !justifies else { return }
            if tracker.failed { mode = .noFaceTracking }
            #if targetEnvironment(simulator)
            looking = true
            #else
            looking = mode != .gaze || tracker.isLooking
            #endif
            reader.advance(by: dt, looking: looking)
            if reader.isDone { finish() }
        }
    }

    private func begin() async {
        // The simulator has no camera: the face counts as found, so the oath reads at its normal pace.
        #if !targetEnvironment(simulator)
        var denied = false
        if tracker.isSupported {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .denied, .restricted: denied = true
            case .notDetermined: denied = !(await AVCaptureDevice.requestAccess(for: .video))
            default: break
            }
        }
        mode = OathMode(faceTracking: tracker.isSupported, cameraDenied: denied)
        last = .now
        if mode == .gaze { tracker.start() }
        #endif
    }

    private func finish() {
        finished = true
        WakeShared.oathDay = WakeShared.today()
        tracker.stop()
        onDone()
    }
}

private extension View {
    /// Starts at the top, then follows the newest words.
    func followingNewWords() -> some View {
        defaultScrollAnchor(.top, for: .alignment).defaultScrollAnchor(.bottom, for: .sizeChanges)
    }
}
