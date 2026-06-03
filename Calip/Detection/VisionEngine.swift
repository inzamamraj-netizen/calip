import AppKit
import Vision
import CoreImage
import os.log
import Observation

/// Detects rectangles and text blocks on screen using Vision. Runs only when
/// a tool is actively being drawn (not on every frame) to keep CPU/GPU usage
/// reasonable. Inputs are the latest frame from `CaptureEngine`.
@MainActor
@Observable
final class VisionEngine {
    static let shared = VisionEngine()

    struct DetectedRect: Hashable, Sendable {
        let id: UUID
        let boundingBox: CGRect   // in normalized Vision coords (origin bottom-left, 0..1)
        let confidence: Float
        let isText: Bool
    }

    private let logger = Logger(subsystem: "com.calip.app", category: "Vision")
    private(set) var detected: [DetectedRect] = []
    private var inflight: Bool = false

    private init() {}

    /// Run detection on the latest frame of the screen containing `globalPoint`.
    func detect(around globalPoint: CGPoint) async {
        guard !inflight else { return }
        guard let screen = CoordinateSpace.screen(at: globalPoint) else { return }
        let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        guard let frame = CaptureEngine.shared.latestFrame[displayID] else { return }

        inflight = true
        defer { inflight = false }

        let rects = await withCheckedContinuation { (cont: CheckedContinuation<[DetectedRect], Never>) in
            let handler = VNImageRequestHandler(cgImage: frame, options: [:])
            let rectangleRequest = VNDetectRectanglesRequest { request, _ in
                let observations = (request.results as? [VNRectangleObservation]) ?? []
                var out: [DetectedRect] = []
                for o in observations where o.confidence > 0.6 {
                    out.append(DetectedRect(
                        id: UUID(),
                        boundingBox: o.boundingBox,
                        confidence: o.confidence,
                        isText: false
                    ))
                }
                cont.resume(returning: out)
            }
            rectangleRequest.minimumConfidence = 0.6
            rectangleRequest.maximumObservations = 32
            rectangleRequest.minimumAspectRatio = 0.1
            rectangleRequest.minimumSize = 0.05
            do {
                try handler.perform([rectangleRequest])
            } catch {
                self.logger.error("Vision rectangle request failed: \(error.localizedDescription, privacy: .public)")
                cont.resume(returning: [])
            }
        }

        self.detected = rects
    }

    /// Convert a Vision normalized rect to global screen points for the given screen.
    func globalRect(for detected: DetectedRect, on screen: NSScreen) -> CGRect {
        // Vision uses bottom-left origin; NSScreen.frame uses bottom-left origin.
        // Width/height are fractions of the screen.
        let w = detected.boundingBox.width * screen.frame.width
        let h = detected.boundingBox.height * screen.frame.height
        let x = screen.frame.origin.x + detected.boundingBox.minX * screen.frame.width
        let y = screen.frame.origin.y + detected.boundingBox.minY * screen.frame.height
        return CGRect(x: x, y: y, width: w, height: h)
    }
}
