import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private var audio: WaveAudio?
    private var scanner: FlutterMethodChannel?

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        audio = WaveAudio(messenger: engineBridge.applicationRegistrar.messenger())
        scanner = FlutterMethodChannel(name: "syncwave/qr", binaryMessenger: engineBridge.applicationRegistrar.messenger())
        scanner?.setMethodCallHandler { call, result in
            guard call.method == "scan" else { result(FlutterMethodNotImplemented); return }
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let root = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow })?.rootViewController
            guard let presenter = root, presenter.presentedViewController == nil,
                  AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
                result(FlutterError(code: "camera", message: "Camera unavailable", details: nil))
                return
            }
            let camera = PartyCodeCamera()
            camera.modalPresentationStyle = .fullScreen
            camera.reply = result
            presenter.present(camera, animated: true)
        }
    }
}

// Only QR text crosses the channel. Camera frames are neither saved nor uploaded.
private final class PartyCodeCamera: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var reply: FlutterResult?
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "io.syncwave.qr")
    private lazy var preview = AVCaptureVideoPreviewLayer(session: session)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)
        let cancel = UIButton(type: .system)
        cancel.configuration = .filled()
        cancel.setTitle("Cancel", for: .normal)
        cancel.addTarget(self, action: #selector(cancelScan), for: .touchUpInside)
        let prompt = UILabel()
        prompt.text = "Scan the QR code on the host’s Devices screen"
        prompt.textColor = .white
        prompt.backgroundColor = UIColor.black.withAlphaComponent(0.72)
        prompt.textAlignment = .center
        prompt.numberOfLines = 0
        prompt.font = .preferredFont(forTextStyle: .headline)
        prompt.adjustsFontForContentSizeCategory = true
        for control in [cancel as UIView, prompt] {
            control.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(control)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            cancel.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            cancel.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            cancel.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            prompt.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 20),
            prompt.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -20),
            prompt.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -28),
            prompt.heightAnchor.constraint(greaterThanOrEqualToConstant: 56)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(cancelScan),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(cameraFailed),
            name: AVCaptureSession.runtimeErrorNotification, object: session)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview.frame = view.bounds
        guard let connection = preview.connection, connection.isVideoOrientationSupported else { return }
        switch view.window?.windowScene?.interfaceOrientation {
        case .landscapeLeft: connection.videoOrientation = .landscapeLeft
        case .landscapeRight: connection.videoOrientation = .landscapeRight
        case .portraitUpsideDown: connection.videoOrientation = .portraitUpsideDown
        default: connection.videoOrientation = .portrait
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        queue.async { [weak self] in
            guard let self else { return }
            let output = AVCaptureMetadataOutput()
            guard let camera = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: camera),
                  self.session.canAddInput(input) else { self.cameraFailed(); return }
            self.session.addInput(input)
            guard self.session.canAddOutput(output) else { self.cameraFailed(); return }
            self.session.addOutput(output)
            guard output.availableMetadataObjectTypes.contains(.qr) else { self.cameraFailed(); return }
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            self.session.startRunning()
            DispatchQueue.main.async { [weak self] in self?.view.setNeedsLayout() }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let capture = session
        queue.async { capture.stopRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        if let code = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue {
            finish(code)
        }
    }

    @objc private func cancelScan() { finish(nil) }

    @objc private func cameraFailed() {
        DispatchQueue.main.async { [weak self] in
            self?.finish(FlutterError(code: "camera", message: "Camera unavailable", details: nil))
        }
    }

    private func finish(_ value: Any?) {
        guard let respond = reply else { return }
        reply = nil
        dismiss(animated: true) { respond(value) }
    }
}
