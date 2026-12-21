import ARKit
import AVFoundation
import Core
import SwiftUI

/// Where the user is looking, from the front camera. Delegate callbacks arrive on the main queue.
@MainActor
final class GazeTracker: NSObject, ARSessionDelegate {
    private let session = ARSession()
    private(set) var isLooking = false

    var isSupported: Bool { ARFaceTrackingConfiguration.isSupported }

    func start() {
        guard isSupported else { return }
        session.delegate = self
        session.run(ARFaceTrackingConfiguration(), options: [.resetTracking, .removeExistingAnchors])
    }

    func stop() { session.pause() }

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

/// The morning oath: it only moves while the camera sees you looking at it. No way out but to finish.
struct OathView: View {
    let onDone: () -> Void

    @State private var reader = OathReader(text: WakeShared.oath ?? Self.provisional)
    @State private var tracker = GazeTracker()
    @State private var denied = false
    @State private var looking = false
    @State private var last = Date.now
    @State private var finished = false

    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    /// Until the coach writes one, in Oath.txt of the user's language.
    static let provisional = Bundle.main.url(forResource: "Oath", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if denied {
                Spacer()
                Text("Kilo needs the camera to check you're reading. Allow it in Settings.").font(.title3)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
                Spacer()
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Morning oath").font(.largeTitle.bold())
                    Text("Read it to the end. It only moves while you look at the screen.").foregroundStyle(.secondary)
                }
                let penalty = WakeShared.penalty()
                if !penalty.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Penalty day", systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(.orange)
                        ForEach(penalty, id: \.self) { reason in
                            switch reason {
                            case .twoInARow: Text("Two misses in a row.")
                            case .weekLost: Text("The week can no longer reach its goal.")
                            }
                        }
                        Text("Only the gym unlocks the apps today. An accepted report unlocks them 60 minutes later.")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
                if let plan = WakeShared.store.lastPlan(before: WakeShared.today()) {
                    Text("Your plan: \(plan)").font(.headline).card()
                }
                HStack(spacing: 12) {
                    Image(systemName: looking ? "eye.fill" : "eye.slash.fill")
                        .font(.title2)
                        .foregroundStyle(looking ? Color.onPlate : .secondary)
                        .frame(width: 52, height: 52)
                        .background(looking ? Color.plate : Color.raised, in: .circle)
                    if looking { Text("The camera sees you reading") } else { Text("Look at the screen to continue") }
                }
                .font(.headline)
                .accessibilityElement(children: .combine)
                ScrollView {
                    Text(reader.visible).font(.title3).lineSpacing(6).frame(maxWidth: .infinity, alignment: .leading)
                }
                // Starts at the top, then follows the newest words.
                .defaultScrollAnchor(.top, for: .alignment)
                .defaultScrollAnchor(.bottom, for: .sizeChanges)
                ProgressView(value: reader.progress).tint(.plate)
                    .accessibilityLabel(Text("Oath progress"))
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.screen.ignoresSafeArea())
        .interactiveDismissDisabled()
        .task { await begin() }
        .onDisappear { tracker.stop() }
        .onReceive(tick) { now in
            let dt = now.timeIntervalSince(last)
            last = now
            guard !denied, !finished else { return }
            // shortcut: no face tracking on this device (TrueDepth only), so it just counts time; revisit if an iPad without it matters.
            looking = tracker.isSupported ? tracker.isLooking : true
            reader.advance(by: dt, looking: looking)
            if reader.isDone { finish() }
        }
    }

    private func begin() async {
        #if targetEnvironment(simulator)
        // No camera here: the face counts as found, so the oath reads at its normal pace.
        last = .now
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted: denied = true; return
        case .notDetermined: if !(await AVCaptureDevice.requestAccess(for: .video)) { denied = true; return }
        default: break
        }
        last = .now
        tracker.start()
        #endif
    }

    private func finish() {
        finished = true
        WakeShared.oathDay = WakeShared.today()
        tracker.stop()
        onDone()
    }
}
