import AVFoundation
import Flutter
import MediaPlayer
import UIKit

private enum WaveFailure: LocalizedError {
    case invalidFile, noTrack, unsupportedRoute, calibration
    var errorDescription: String? {
        switch self {
        case .invalidFile: return "This audio file is empty or unsupported."
        case .noTrack: return "Choose a recording before playback."
        case .unsupportedRoute: return "No usable audio output. Check your audio route."
        case .calibration: return "The reference recording could not be decoded."
        }
    }
}

final class WaveAudio: NSObject {
    private let channel: FlutterMethodChannel
    private let worker = DispatchQueue(label: "io.syncwave.decode", qos: .userInitiated)
    private let session = AVAudioSession.sharedInstance()
    private let outputs = ["full","left","right","center","rearLeft","rearRight","sub"]
    private var graph: AVAudioEngine?
    private var renderer: SyncRenderer?
    private var file: AVAudioFile?
    private var page: AVAudioPCMBuffer?
    private var generation = 0
    private var action = 0
    private var metadata: [String: Any] = [:]
    private var interrupted = false
    private var wantsPlayback = false
    private var errorMessage: String?
    private var remoteTokens: [(MPRemoteCommand, Any)] = []

    init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(name: "syncwave/audio", binaryMessenger: messenger)
        super.init()
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self else { result(FlutterMethodNotImplemented); return }
            if call.method == "now" { result(SyncRenderer.nowUs()); return }
            self.worker.async {
                do {
                    let value = try self.execute(call)
                    DispatchQueue.main.async { result(value) }
                } catch {
                    if call.method == "prepare" { self.releaseAudio() }
                    let message = error.localizedDescription
                    DispatchQueue.main.async {
                        result(FlutterError(code: "audio", message: message, details: nil))
                    }
                }
            }
        }
        let events = NotificationCenter.default
        events.addObserver(self, selector: #selector(routeChanged(_:)),
                           name: AVAudioSession.routeChangeNotification, object: session)
        events.addObserver(self, selector: #selector(interruption(_:)),
                           name: AVAudioSession.interruptionNotification, object: session)
        events.addObserver(self, selector: #selector(graphChanged(_:)),
                           name: .AVAudioEngineConfigurationChange, object: nil)
        let commands = MPRemoteCommandCenter.shared()
        for (command, name) in [(commands.playCommand, "play"), (commands.pauseCommand, "pause"),
                                (commands.stopCommand, "stop"), (commands.nextTrackCommand, "next"),
                                (commands.previousTrackCommand, "previous")] {
            let token = command.addTarget { [weak self] _ in
                self?.control(name)
                return .success
            }
            remoteTokens.append((command, token))
        }
    }

    deinit {
        graph?.stop()
        for (command, token) in remoteTokens { command.removeTarget(token) }
        NotificationCenter.default.removeObserver(self)
    }

    private func control(_ name: String) {
        DispatchQueue.main.async { [weak self] in self?.channel.invokeMethod("control", arguments: name) }
    }

    @objc private func routeChanged(_ note: Notification) {
        let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue
        worker.async {
            guard let graph = self.graph else { return }
            if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                self.interruptPlayback()
            }
            self.updateLatency()
            if self.wantsPlayback && !self.interrupted && !graph.isRunning {
                do { try graph.start() } catch { self.interruptPlayback() }
            }
            self.control("route")
        }
    }

    @objc private func graphChanged(_ note: Notification) {
        guard let changed = note.object as? AVAudioEngine else { return }
        worker.async {
            guard changed === self.graph, self.wantsPlayback,
                  !self.interrupted, !changed.isRunning else { return }
            do {
                try changed.start()
                self.updateLatency()
                self.control("route")
            } catch {
                self.interruptPlayback()
            }
        }
    }

    @objc private func interruption(_ note: Notification) {
        let kind = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
        worker.async {
            self.interrupted = kind == AVAudioSession.InterruptionType.began.rawValue
            if self.interrupted { self.interruptPlayback() }
        }
    }

    private func interruptPlayback() {
        guard let renderer else { return }
        wantsPlayback = false
        let position = renderer.snapshot()["positionUs"]?.int64Value ?? 0
        renderer.schedule(SyncRenderer.nowUs(), position: position, playing: false)
        graph?.pause()
        action += 1
        publish(position, false)
        control("pause")
    }

    private func execute(_ call: FlutterMethodCall) throws -> Any? {
        let args = call.arguments as? [String: Any] ?? [:]
        func number(_ name: String, _ fallback: NSNumber = 0) -> NSNumber {
            (args[name] as? NSNumber) ?? fallback
        }
        switch call.method {
        case "prepare", "reference":
            guard let path = args["path"] as? String else { throw WaveFailure.invalidFile }
            let url = URL(fileURLWithPath: path)
            if call.method == "prepare" {
                return try prepare(url, title: args["title"] as? String, artist: args["artist"] as? String)
            }
            return try reference(url)
        case "status":
            if let errorMessage {
                throw NSError(domain: "SyncWave", code: 1, userInfo: [NSLocalizedDescriptionKey: errorMessage])
            }
            let route = session.currentRoute.outputs.first
            var status: [String: Any] = renderer?.snapshot() ?? [
                "playing": false, "ended": false, "positionUs": 0,
                "latencyUs": 0, "bufferUs": 0, "underruns": 0
            ]
            let bluetooth: [AVAudioSession.Port] = [.bluetoothA2DP,.bluetoothLE,.bluetoothHFP]
            let prefix = route.map { bluetooth.contains($0.portType) } == true ? "Bluetooth · " : ""
            status["route"] = prefix + (route?.portName ?? "System output")
            return status
        case "schedule":
            guard let graph, let renderer else { throw WaveFailure.noTrack }
            let playing = number("playing").boolValue
            if playing && interrupted { throw WaveFailure.unsupportedRoute }
            if !graph.isRunning && !interrupted {
                try session.setActive(true)
                try graph.start()
                updateLatency()
            }
            let at = number("atUs").int64Value
            let position = number("positionUs").int64Value
            wantsPlayback = playing
            renderer.schedule(at, position: position, playing: playing)
            action += 1
            let token = action
            // This task only updates lock-screen state and suspends idle audio.
            // The C++ callback above owns the exact transition frame.
            let delay = Double(max(0, at-SyncRenderer.nowUs())) / 1_000_000
            worker.asyncAfter(deadline: .now()+delay) {
                guard self.action == token else { return }
                self.publish(position, playing)
                if !playing { self.sleepWhenPaused(token) }
            }
            return nil
        case "mix":
            let channel = outputs.firstIndex(of: args["channel"] as? String ?? "full") ?? 0
            renderer?.mix(number("gain", 1).floatValue, channel: Int32(channel),
                bass: number("bass").floatValue, mid: number("mid").floatValue,
                treble: number("treble").floatValue, rate: number("rate", 1).floatValue,
                fade: number("fadeMs",5).int32Value)
            return nil
        case "dispose":
            releaseAudio()
            return nil
        default: return FlutterMethodNotImplemented
        }
    }

    private func prepare(_ url: URL, title: String?, artist: String?) throws -> [String: Any] {
        releaseAudio()
        errorMessage = nil
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: true)
        let format = file.processingFormat
        guard file.length > 0, (8000...384000).contains(format.sampleRate),
              (1...8).contains(format.channelCount),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)
        else { throw WaveFailure.invalidFile }

        // Recording starts after preparation and temporarily manages
        // playAndRecord while capturing a calibration pass.
        try session.setCategory(.playback, mode: .default)
        try? session.setPreferredIOBufferDuration(0.005)
        try session.setActive(true)
        let graph = AVAudioEngine()
        let rate = graph.outputNode.outputFormat(forBus: 0).sampleRate
        guard rate > 0, let out = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)
        else { throw WaveFailure.unsupportedRoute }
        let renderer = SyncRenderer(rate: Int32(format.sampleRate),
            channels: Int32(format.channelCount), frames: file.length, output: Int32(rate))
        self.file = file
        self.page = buffer
        self.graph = graph
        self.renderer = renderer
        let source = renderer.makeNode(out)
        graph.attach(source)
        graph.connect(source, to: graph.mainMixerNode, format: out)
        for _ in 0..<4 { if try !fill() { break } }
        guard (renderer.snapshot()["bufferUs"]?.int64Value ?? 0) > 0 else { throw WaveFailure.invalidFile }
        graph.prepare()
        try graph.start()
        updateLatency()
        let duration = Double(file.length)/format.sampleRate
        var data: [String: Any] = ["durationUs": Int64(duration*1_000_000),
                                   "channels": Int(format.channelCount),
                                   "title": title ?? url.deletingPathExtension().lastPathComponent,
                                   "artist": artist ?? ""]
        for item in AVURLAsset(url: url).commonMetadata {
            if item.commonKey == .commonKeyTitle, let title = item.stringValue { data["title"] = title }
            if item.commonKey == .commonKeyArtist, let artist = item.stringValue { data["artist"] = artist }
            if item.commonKey == .commonKeyArtwork, let art = item.dataValue, art.count <= 4*1024*1024 {
                data["art"] = FlutterStandardTypedData(bytes: art)
            }
        }
        metadata = [MPMediaItemPropertyTitle: data["title"] as? String ?? "SyncWave",
                    MPMediaItemPropertyArtist: data["artist"] as? String ?? "",
                    MPMediaItemPropertyPlaybackDuration: duration]
        pump(generation)
        sleepWhenPaused(action)
        return data
    }

    private func fill() throws -> Bool {
        guard let renderer, let file, let page else { return false }
        let frame = renderer.demand()
        if frame < 0 { return false }
        if file.framePosition != frame { file.framePosition = frame }
        page.frameLength = 0
        try file.read(into: page, frameCount: page.frameCapacity)
        return renderer.supply(frame, buffer: page)
    }

    private func pump(_ version: Int) {
        guard generation == version, graph != nil else { return }
        do {
            let wait = try fill() ? 0 : 30
            worker.asyncAfter(deadline: .now() + .milliseconds(wait)) { [weak self] in
                self?.pump(version)
            }
        } catch {
            errorMessage = error.localizedDescription
            releaseAudio()
            control("pause")
        }
    }

    private func sleepWhenPaused(_ token: Int) {
        worker.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.action == token else { return }
            self.graph?.pause()
            if self.session.category == .playback {
                try? self.session.setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    private func publish(_ position: Int64, _ playing: Bool) {
        var info = metadata
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(position)/1_000_000
        info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? 1.0 : 0.0
        DispatchQueue.main.async { MPNowPlayingInfoCenter.default().nowPlayingInfo = info }
    }

    private func updateLatency() {
        let route = max(session.outputLatency, graph?.outputNode.presentationLatency ?? 0)
        renderer?.setOutputLatency(Int64(route * 1_000_000),
            fallback: Int64((route + session.ioBufferDuration) * 1_000_000))
    }

    private func releaseAudio() {
        action += 1
        generation += 1
        wantsPlayback = false
        graph?.stop()
        graph = nil
        renderer = nil
        file = nil
        page = nil
        if session.category == .playback { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
        DispatchQueue.main.async { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
    }

    // Render only the first two seconds of a user-provided calibration
    // recording to 16 kHz mono in memory. This graph has no hardware output.
    private func reference(_ url: URL) throws -> FlutterStandardTypedData {
        let src = try AVAudioFile(forReading: url)
        let graph = AVAudioEngine()
        let player = AVAudioPlayerNode()
        guard let mono = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
              let block = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 1024)
        else { throw WaveFailure.calibration }
        graph.attach(player)
        graph.connect(player, to: graph.mainMixerNode, format: src.processingFormat)
        try graph.enableManualRenderingMode(.offline, format: mono, maximumFrameCount: block.frameCapacity)
        try graph.start()
        defer { player.stop(); graph.stop() }
        let beginning = AVAudioTime(sampleTime: 0, atRate: src.processingFormat.sampleRate)
        player.scheduleFile(src, at: beginning, completionHandler: nil)
        player.play()
        let frames = min(32000, Int(Double(src.length) * 16000 / src.processingFormat.sampleRate))
        var remaining = frames
        var pcm = Data(capacity: frames*2)
        while remaining > 0 {
            let count = min(AVAudioFrameCount(remaining), block.frameCapacity)
            guard try graph.renderOffline(count, to: block) == .success,
                  block.frameLength > 0, let data = block.floatChannelData else { throw WaveFailure.calibration }
            for i in 0..<Int(block.frameLength) {
                let sample = max(-1, min(1, data[0][i]))
                var value = Int16((sample*32767).rounded()).littleEndian
                withUnsafeBytes(of: &value) { pcm.append(contentsOf: $0) }
            }
            remaining -= Int(block.frameLength)
        }
        return FlutterStandardTypedData(bytes: pcm)
    }
}
