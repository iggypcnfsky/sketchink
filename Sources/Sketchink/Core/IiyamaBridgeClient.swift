import Foundation
import CoreGraphics

/// Low-latency loopback WebSocket client connecting Sketchink directly to IiyamaTouch (`ws://127.0.0.1:47892`).
/// Uses URLSessionWebSocketTask for a clean RFC 6455 HTTP Upgrade handshake alongside live Figma clients.
final class IiyamaBridgeClient: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    static let bundleID = "com.iggylove.sketchink"
    static let endpointURL = URL(string: "ws://127.0.0.1:47892")!

    struct TransformFrame: Sendable {
        var target: String          // "selection" or "canvas"
        var deltaAngleDeg: Double
        var scaleFactor: Double
        var panDX: Double
        var panDY: Double
        var anchorCGPoint: CGPoint
    }

    var onConnectionChanged: ((Bool) -> Void)?
    var onOneFingerModeChanged: ((String) -> Void)?
    var onTransformBegin: ((String, CGPoint) -> Void)?
    var onTransformUpdate: ((TransformFrame) -> Void)?
    var onTransformEnd: ((TransformFrame) -> Void)?

    private let queue = DispatchQueue(label: "com.iggylove.sketchink.bridgeclient", qos: .userInteractive)
    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.connectionProxyDictionary = [:] // Never route local loopback through any system proxy
        let opQueue = OperationQueue()
        opQueue.underlyingQueue = queue
        opQueue.maxConcurrentOperationCount = 1
        return URLSession(configuration: cfg, delegate: self, delegateQueue: opQueue)
    }()

    private var task: URLSessionWebSocketTask?
    private var isRunning = false
    private var isConnected = false
    private var reconnectWorkItem: DispatchWorkItem?

    private var lastTarget: String = "canvas"
    private var lastCount: Int = 1
    private var lastAngleDeg: Double = 0.0
    private var lastPageName: String = "Sketchink"
    private var lastFrame = TransformFrame(target: "canvas", deltaAngleDeg: 0, scaleFactor: 1, panDX: 0, panDY: 0, anchorCGPoint: .zero)

    func start() {
        queue.async { [weak self] in
            guard let self, !self.isRunning else { return }
            self.isRunning = true
            self.connectNow()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isRunning = false
            self.reconnectWorkItem?.cancel()
            self.reconnectWorkItem = nil
            self.task?.cancel(with: .goingAway, reason: nil)
            self.task = nil
            self.setConnected(false)
        }
    }

    /// Publishes current target state ("selection" when items selected, "canvas" when idle) and current world angle (0° = upright).
    func sendState(target: String, count: Int, angleDeg: Double, pageName: String) {
        queue.async { [weak self] in
            guard let self else { return }
            self.lastTarget = target
            self.lastCount = count
            self.lastAngleDeg = angleDeg
            self.lastPageName = pageName
            guard self.isConnected else { return }
            self.sendSelectionPayload(type: "selection")
        }
    }

    /// Asks IiyamaTouch to toggle 1-finger mode (Pan ↔ Click & Drag / Draw) for Sketchink.
    func requestToggleOneFingerMode() {
        queue.async { [weak self] in
            guard let self, let wsTask = self.task, self.isConnected else { return }
            let text = "{\"type\":\"toggleMode\",\"bundleId\":\"\(Self.bundleID)\"}"
            wsTask.send(.string(text)) { _ in }
        }
    }

    // MARK: - Connection Lifecycle

    private func connectNow() {
        guard isRunning else { return }
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        task?.cancel(with: .goingAway, reason: nil)

        let wsTask = session.webSocketTask(with: Self.endpointURL)
        self.task = wsTask
        wsTask.resume()
        receiveNext(on: wsTask)
    }

    private func scheduleReconnect() {
        guard isRunning, reconnectWorkItem == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.reconnectWorkItem = nil
            self.connectNow()
        }
        reconnectWorkItem = item
        queue.asyncAfter(deadline: .now() + 1.8, execute: item)
    }

    private func setConnected(_ value: Bool) {
        guard isConnected != value else { return }
        isConnected = value
        DispatchQueue.main.async { [weak self] in
            self?.onConnectionChanged?(value)
        }
    }

    // MARK: - URLSessionWebSocketDelegate

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        guard webSocketTask === self.task else { return }
        setConnected(true)
        sendSelectionPayload(type: "hello")
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        guard webSocketTask === self.task else { return }
        setConnected(false)
        scheduleReconnect()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard task === self.task else { return }
        setConnected(false)
        scheduleReconnect()
    }

    // MARK: - Messaging

    private func sendSelectionPayload(type: String) {
        guard let wsTask = task, isConnected else { return }
        let payloadObj: [String: Any] = [
            "type": type,
            "bundleId": Self.bundleID,
            "target": lastTarget,
            "count": lastCount,
            "angle": (lastAngleDeg * 100.0).rounded() / 100.0,
            "page": lastPageName
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payloadObj),
              let text = String(data: data, encoding: .utf8) else { return }
        wsTask.send(.string(text)) { _ in }
    }

    private func receiveNext(on wsTask: URLSessionWebSocketTask) {
        wsTask.receive { [weak self] result in
            guard let self else { return }
            self.queue.async {
                guard wsTask === self.task else { return }
                switch result {
                case .success(let message):
                    switch message {
                    case .string(let text):
                        if let data = text.data(using: .utf8) {
                            self.handleIncoming(data)
                        }
                    case .data(let data):
                        self.handleIncoming(data)
                    @unknown default:
                        break
                    }
                    self.receiveNext(on: wsTask)
                case .failure:
                    self.setConnected(false)
                    self.scheduleReconnect()
                }
            }
        }
    }

    private func handleIncoming(_ data: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }

        let target = (obj["target"] as? String) ?? lastTarget
        let ax = (obj["ax"] as? NSNumber)?.doubleValue ?? Double(lastFrame.anchorCGPoint.x)
        let ay = (obj["ay"] as? NSNumber)?.doubleValue ?? Double(lastFrame.anchorCGPoint.y)
        let anchor = CGPoint(x: ax, y: ay)

        switch type {
        case "mode":
            if let m = obj["oneFinger"] as? String {
                DispatchQueue.main.async { [weak self] in
                    self?.onOneFingerModeChanged?(m)
                }
            }

        case "transformBegin":
            lastFrame = TransformFrame(target: target, deltaAngleDeg: 0, scaleFactor: 1, panDX: 0, panDY: 0, anchorCGPoint: anchor)
            DispatchQueue.main.async { [weak self] in
                self?.onTransformBegin?(target, anchor)
            }

        case "u":
            let a = (obj["a"] as? NSNumber)?.doubleValue ?? 0.0
            let s = (obj["s"] as? NSNumber)?.doubleValue ?? 1.0
            let dx = (obj["dx"] as? NSNumber)?.doubleValue ?? 0.0
            let dy = (obj["dy"] as? NSNumber)?.doubleValue ?? 0.0
            let frame = TransformFrame(target: target, deltaAngleDeg: a, scaleFactor: s, panDX: dx, panDY: dy, anchorCGPoint: anchor)
            lastFrame = frame
            DispatchQueue.main.async { [weak self] in
                self?.onTransformUpdate?(frame)
            }

        case "transformEnd":
            let endFrame = lastFrame
            DispatchQueue.main.async { [weak self] in
                self?.onTransformEnd?(endFrame)
            }

        default:
            break
        }
    }
}
