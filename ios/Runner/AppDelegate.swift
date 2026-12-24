import AVFoundation
import AVKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private var audio: WaveAudio?
    private var scanner: FlutterMethodChannel?
    private var outputs: FlutterMethodChannel?

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        audio = WaveAudio(messenger: engineBridge.applicationRegistrar.messenger())
        outputs = FlutterMethodChannel(name: "syncwave/outputs", binaryMessenger: engineBridge.applicationRegistrar.messenger())
        outputs?.setMethodCallHandler { call, result in
            switch call.method {
            case "list":
                let ports = AVAudioSession.sharedInstance().currentRoute.outputs
                let routes: [[String: Any]] = ports.map { port in
                    let kind: String
                    switch port.portType {
                    case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE: kind = "bluetooth"
                    case .builtInSpeaker: kind = "speaker"
                    case .headphones, .lineOut, .usbAudio, .HDMI: kind = "wired"
                    case .airPlay: kind = "airplay"
                    default: kind = "other"
                    }
                    return ["id": port.uid, "name": port.portName, "kind": kind,
                            "active": true, "selectable": false]
                }
                // A system group may appear as a single port. Never infer how many speakers it contains.
                result(["outputs": routes, "direct": false, "systemPicker": true,
                        "message": "iOS controls which speakers can play together. If only one Bluetooth speaker plays, pair each speaker with a separate phone and join the same party."])
            case "pick":
                let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                let window = scenes.filter { $0.activationState == .foregroundActive }
                    .flatMap { $0.windows }.first { $0.isKeyWindow }
                guard let presenter = window?.rootViewController, presenter.presentedViewController == nil,
                      presenter.viewIfLoaded?.window != nil, !presenter.isBeingDismissed else {
                    result(false)
                    return
                }
                let sheet = UINavigationController(rootViewController: OutputRouteSheet())
                sheet.modalPresentationStyle = .pageSheet
                sheet.sheetPresentationController?.detents = [.medium(), .large()]
                sheet.sheetPresentationController?.prefersGrabberVisible = true
                presenter.present(sheet, animated: true) { result(true) }
            default:
                result(FlutterMethodNotImplemented)
            }
        }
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

// The user taps Apple's own route control. This leaves the playback session and its audio graph intact.
private final class OutputRouteSheet: UIViewController {
    private let route = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Audio output"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done,
            target: self, action: #selector(closeSheet))
        view.backgroundColor = .systemBackground
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        picker.tintColor = .systemBlue
        picker.activeTintColor = .systemGreen
        let prompt = UILabel()
        prompt.text = "Tap the output icon to choose speakers. Connect Bluetooth speakers in Settings first."
        prompt.font = .preferredFont(forTextStyle: .body)
        route.font = .preferredFont(forTextStyle: .headline)
        for label in [route, prompt] {
            label.textAlignment = .center
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
        }
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        let stack = UIStackView(arrangedSubviews: [route, picker, prompt])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        scroll.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        let content = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
            picker.widthAnchor.constraint(equalToConstant: 64),
            picker.heightAnchor.constraint(equalToConstant: 64)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(routeChanged(_:)),
            name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance())
        updateRoute()
    }

    @objc private func routeChanged(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.updateRoute() }
    }

    private func updateRoute() {
        let names = AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portName }
        route.text = names.isEmpty ? "No active output" : names.joined(separator: ", ")
    }

    @objc private func closeSheet() { dismiss(animated: true) }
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
