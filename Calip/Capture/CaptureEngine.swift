import AppKit
import ScreenCaptureKit
import CoreImage
import CoreMedia
import os.log

/// Captures one frame per display using ScreenCaptureKit. Frames are kept
/// in-memory as `CGImage` for color sampling and as `CMSampleBuffer` for
/// Vision. Streaming is opt-in: we start when a tool needs pixel data
/// (e.g. magnifier) and stop when idle.
@MainActor
final class CaptureEngine: NSObject {
    static let shared = CaptureEngine()

    private let logger = Logger(subsystem: "com.calip.app", category: "Capture")
    private var streams: [CGDirectDisplayID: SCStream] = [:]
    private var delegates: [CGDirectDisplayID: DisplayStreamDelegate] = [:]
    private(set) var latestFrame: [CGDirectDisplayID: CGImage] = [:]
    private(set) var latestFrameAt: [CGDirectDisplayID: Date] = [:]

    var isStreaming: Bool { !streams.isEmpty }

    func start() async {
        guard streams.isEmpty else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            for display in content.displays {
                let config = SCStreamConfiguration()
                config.width = display.width
                config.height = display.height
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                config.queueDepth = 4
                config.capturesAudio = false
                config.showsCursor = false

                let filter = SCContentFilter(display: display, excludingWindows: [])
                let stream = SCStream(filter: filter, configuration: config, delegate: nil)

                let delegate = DisplayStreamDelegate(displayID: display.displayID) { [weak self] sample in
                    Task { @MainActor in
                        self?.handle(sample, for: display.displayID)
                    }
                }
                delegates[display.displayID] = delegate
                try stream.addStreamOutput(delegate, type: .screen, sampleHandlerQueue: .global(qos: .userInteractive))
                try await stream.startCapture()
                streams[display.displayID] = stream
                logger.info("Started capture for display \(display.displayID)")
            }
        } catch {
            logger.error("Capture start failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stop() {
        for (_, stream) in streams {
            stream.stopCapture()
        }
        streams.removeAll()
        delegates.removeAll()
        latestFrame.removeAll()
        latestFrameAt.removeAll()
        logger.info("Stopped all capture streams")
    }

    /// Sample the color of the latest captured frame at the global cursor
    /// position. Returns nil if no frame is available yet.
    func sampleColor(at globalPoint: CGPoint) -> (color: NSColor, rgbaHex: String)? {
        guard let screen = CoordinateSpace.screen(at: globalPoint) else { return nil }
        let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        guard let frame = latestFrame[displayID] else { return nil }
        let px = CoordinateSpace.pixels(in: screen, from: globalPoint)
        guard px.x >= 0, px.y >= 0,
              px.x < CGFloat(frame.width), px.y < CGFloat(frame.height) else { return nil }

        let cs = CGColorSpaceCreateDeviceRGB()
        let bmpInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                                       | CGBitmapInfo.byteOrder32Little.rawValue)
        var pixel: [UInt8] = [0, 0, 0, 0]
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8,
                                  bytesPerRow: 4, space: cs, bitmapInfo: bmpInfo) else { return nil }
        ctx.draw(frame, in: CGRect(x: -px.x, y: -CGFloat(frame.height) + px.y, width: CGFloat(frame.width), height: CGFloat(frame.height)))
        let r = pixel[1], g = pixel[2], b = pixel[3]
        let hex = String(format: "#%02X%02X%02X", r, g, b)
        let color = NSColor(srgbRed: CGFloat(r)/255, green: CGFloat(g)/255, blue: CGFloat(b)/255, alpha: 1)
        return (color, hex)
    }

    /// A square crop of the latest captured frame centered on the
    /// cursor, for the magnifier loupe. `globalPoint` is in global Cocoa
    /// points (Y-up); `viewportPoints` is the on-screen size of the loupe
    /// and `zoom` is the desired magnification (≈ device-pixel zoom). The
    /// returned image is `sidePixels × sidePixels` source pixels which the
    /// caller scales up (nearest-neighbor) to fill the viewport. Also
    /// returns `sidePixels` so the caller can draw a matching pixel grid,
    /// and whether the cursor pixel sits at the exact center (it does
    /// unless the crop was clamped at a screen edge).
    struct MagnifierCrop: Sendable {
        let image: CGImage
        let sidePixels: Int
        /// The cursor's pixel offset from the crop's top-left, in source
        /// pixels. Normally (side/2, side/2); shifts when clamped at an edge.
        let centerInCrop: CGPoint
    }

    func magnifierCrop(around globalPoint: CGPoint, zoom: CGFloat, viewportPoints: CGFloat) -> MagnifierCrop? {
        guard let screen = CoordinateSpace.screen(at: globalPoint) else { return nil }
        let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        guard let frame = latestFrame[displayID] else { return nil }
        let scale = screen.backingScaleFactor
        // Number of source pixels to show across the loupe. Larger zoom →
        // fewer source pixels → bigger apparent magnification.
        let side = max(1, Int((viewportPoints * scale / max(zoom, 1)).rounded()))
        let px = CoordinateSpace.pixels(in: screen, from: globalPoint)  // Y-down, top-left origin
        // Desired (unclamped) top-left of the crop centered on the cursor.
        let desiredX = px.x - CGFloat(side) / 2
        let desiredY = px.y - CGFloat(side) / 2
        // Clamp into the image so cropping never returns nil at screen edges.
        let maxX = CGFloat(frame.width - side)
        let maxY = CGFloat(frame.height - side)
        let originX = min(max(desiredX, 0), max(0, maxX))
        let originY = min(max(desiredY, 0), max(0, maxY))
        let rect = CGRect(x: originX, y: originY, width: CGFloat(side), height: CGFloat(side))
        guard let cropped = frame.cropping(to: rect) else { return nil }
        return MagnifierCrop(
            image: cropped,
            sidePixels: side,
            centerInCrop: CGPoint(x: px.x - originX, y: px.y - originY)
        )
    }

    private func handle(_ sample: CMSampleBuffer, for displayID: CGDirectDisplayID) {
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sample) else { return }
        let ci = CIImage(cvPixelBuffer: imageBuffer)
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cg = context.createCGImage(ci, from: ci.extent) else { return }
        latestFrame[displayID] = cg
        latestFrameAt[displayID] = Date()
    }
}

/// A non-isolated stream output handler. Routes sample buffers to a closure
/// on the queue provided in `addStreamOutput`.
final class DisplayStreamDelegate: NSObject, SCStreamOutput, @unchecked Sendable {
    let displayID: CGDirectDisplayID
    let onSample: (CMSampleBuffer) -> Void

    init(displayID: CGDirectDisplayID, onSample: @escaping (CMSampleBuffer) -> Void) {
        self.displayID = displayID
        self.onSample = onSample
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard type == .screen, CMSampleBufferIsValid(sampleBuffer) else { return }
        onSample(sampleBuffer)
    }
}
