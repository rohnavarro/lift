import AVFoundation
import PhotosUI
import SwiftUI
import Vision
import VisionKit

// MARK: - Barcode

/// Full-screen live barcode scanner. Calls onFound once per distinct code.
struct BarcodeScannerView: View {
    let onFound: (String) -> Void

    init(onFound: @escaping (String) -> Void) { self.onFound = onFound }

    @Environment(\.dismiss) private var dismiss
    /// isAvailable is false until the camera is allowed, so it is read again after asking.
    @State private var available = DataScannerViewController.isAvailable

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if !DataScannerViewController.isSupported {
                message("This iPhone can't read barcodes.", settings: false)
            } else if !available {
                message("Kilo needs the camera to read barcodes. Allow it in Settings.", settings: true)
            } else {
                Scanner(onFound: onFound).ignoresSafeArea()
                VStack {
                    Spacer()
                    Hint(text: "Point at the barcode")
                }
                .padding(.bottom, 40)
            }
            CloseButton { dismiss() }
        }
        .task {
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .video)
            }
            available = DataScannerViewController.isAvailable
        }
    }

    private func message(_ text: LocalizedStringKey, settings: Bool) -> some View {
        VStack(spacing: 20) {
            Text(text).font(.title3).multilineTextAlignment(.center).foregroundStyle(.white)
            if settings { SettingsButton() }
        }
        .padding()
    }

    private struct Scanner: UIViewControllerRepresentable {
        let onFound: (String) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let scanner = DataScannerViewController(
                recognizedDataTypes: [.barcode(symbologies: [.ean8, .ean13, .upce, .code128])],
                qualityLevel: .balanced, isHighlightingEnabled: true)
            scanner.delegate = context.coordinator
            return scanner
        }

        func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
            if !scanner.isScanning { try? scanner.startScanning() }
        }

        static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
            scanner.stopScanning()
        }

        @MainActor
        final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            let onFound: (String) -> Void
            private var seen: Set<String> = []

            init(onFound: @escaping (String) -> Void) { self.onFound = onFound }

            func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
                for case .barcode(let barcode) in addedItems {
                    guard let code = barcode.payloadStringValue, seen.insert(code).inserted else { continue }
                    onFound(code)
                }
            }
        }
    }
}

// MARK: - Plate photo

/// Full-screen camera to photograph a plate, or pick a photo from the library.
struct MealCameraView: View {
    let onPhoto: (UIImage) -> Void
    let onClose: () -> Void

    init(onPhoto: @escaping (UIImage) -> Void, onClose: @escaping () -> Void) {
        self.onPhoto = onPhoto
        self.onClose = onClose
    }

    @State private var camera = PlateCamera()
    @State private var denied = false
    @State private var capturing = false
    @State private var pick: PhotosPickerItem?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if denied {
                VStack(spacing: 20) {
                    Text("Kilo needs the camera to see your plate. Allow it in Settings, or pick a photo.")
                        .font(.title3).multilineTextAlignment(.center).foregroundStyle(.white)
                    SettingsButton()
                }
                .padding()
            } else {
                CameraPreview(session: camera.session).ignoresSafeArea()
                Corners()
                    .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .aspectRatio(1, contentMode: .fit)
                    .padding(40)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 24) {
                Spacer()
                if !denied { Hint(text: "Center the plate") }
                HStack {
                    PhotosPicker(selection: $pick, matching: .images) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.title2).foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .background(.black.opacity(0.4), in: Circle())
                    }
                    .accessibilityLabel(Text("Photo library"))
                    Spacer()
                    Button(action: shoot) {
                        Circle().fill(.white).frame(width: 66, height: 66)
                            .padding(6)
                            .overlay(Circle().stroke(.white, lineWidth: 4))
                    }
                    .disabled(denied || capturing)
                    .opacity(denied ? 0.3 : 1)
                    .accessibilityLabel(Text("Take photo"))
                    Spacer()
                    Color.clear.frame(width: 56, height: 56)
                }
                .padding(.horizontal, 32)
            }
            .padding(.bottom, 24)
            CloseButton(action: onClose)
        }
        .task { await begin() }
        .onDisappear { camera.stop() }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { onPhoto(image) }
            }
        }
    }

    private func begin() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted: denied = true; return
        case .notDetermined: if !(await AVCaptureDevice.requestAccess(for: .video)) { denied = true; return }
        default: break
        }
        camera.start()
    }

    private func shoot() {
        capturing = true
        camera.capture { image in
            capturing = false
            if let image { onPhoto(image) }
        }
    }
}

/// The back camera. Session work runs on its own queue (startRunning blocks); the photo comes back on the main queue.
private final class PlateCamera: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "plate-camera")
    private var configured = false
    private var onPhoto: ((UIImage?) -> Void)?

    func start() {
        queue.async { [self] in
            if !configured {
                configured = true
                session.beginConfiguration()
                session.sessionPreset = .photo
                if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                   let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                    session.addInput(input)
                }
                if session.canAddOutput(output) { session.addOutput(output) }
                session.commitConfiguration()
            }
            if !session.isRunning { session.startRunning() }
        }
    }

    func stop() {
        queue.async { [self] in if session.isRunning { session.stopRunning() } }
    }

    /// Called on the main queue, and calls back there, with nil when there was no photo.
    func capture(_ done: @escaping (UIImage?) -> Void) {
        onPhoto = done
        queue.async { [self] in
            guard let connection = output.connection(with: .video) else { return DispatchQueue.main.async { done(nil) } }
            // The app is portrait only; without this the photo comes out sideways.
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = photo.fileDataRepresentation().flatMap(UIImage.init(data:))
        DispatchQueue.main.async { [self] in
            onPhoto?(image)
            onPhoto = nil
        }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}

/// The four corners of a square, framing the plate.
private struct Corners: Shape {
    func path(in rect: CGRect) -> Path {
        let length = min(rect.width, rect.height) * 0.12
        let corners: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (rect.minX, rect.minY, 1, 1), (rect.maxX, rect.minY, -1, 1),
            (rect.minX, rect.maxY, 1, -1), (rect.maxX, rect.maxY, -1, -1),
        ]
        var path = Path()
        for (x, y, dx, dy) in corners {
            path.move(to: CGPoint(x: x + dx * length, y: y))
            path.addLine(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x, y: y + dy * length))
        }
        return path
    }
}

// MARK: - Shared pieces

private struct Hint: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(.black.opacity(0.5), in: Capsule())
    }
}

private struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        VStack {
            HStack {
                Button(action: action) {
                    Image(systemName: "xmark").font(.title3.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.4), in: Circle())
                }
                .accessibilityLabel(Text("Close"))
                Spacer()
            }
            Spacer()
        }
        .padding()
    }
}

private struct SettingsButton: View {
    var body: some View {
        Button("Open Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
        .buttonStyle(PillButtonStyle(isPrimary: true, fills: true))
    }
}
