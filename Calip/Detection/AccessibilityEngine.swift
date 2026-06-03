import AppKit
import ApplicationServices
import os.log
import Observation

/// Discovers other apps' window frames via the Accessibility API. Updated
/// on app launch/quit, and on a slow poll while a tool is active. Provides
/// a list of `WindowBounds` for snap-to-edge calculations, and a
/// point-query for the element-under-the-cursor inspector.
@MainActor
@Observable
final class AccessibilityEngine {
    static let shared = AccessibilityEngine()

    /// One accessibility element with its frame and identifying
    /// attributes. Used both as the child entries on a window and as
    /// the result of `element(at:)` for the inspector.
    struct ElementInfo: Hashable, Identifiable, Sendable {
        let id: String               // stable id (window id + path)
        let frame: CGRect            // in global Cocoa points (Y-up)
        let role: String?            // e.g. "AXButton", "AXTextField"
        let title: String?           // kAXTitleAttribute
        let label: String?           // kAXLabelValue (resolved label)
        let identifier: String?      // kAXIdentifierAttribute (often the accessibility id)
        let value: String?           // kAXValueAttribute (text-field contents etc.)
    }

    struct WindowBounds: Hashable, Identifiable, Sendable {
        let id: String
        let ownerName: String
        let frame: CGRect
        let children: [ElementInfo]
    }

    private let logger = Logger(subsystem: "com.calip.app", category: "Accessibility")
    private(set) var windows: [WindowBounds] = []
    private(set) var isAuthorized: Bool = false

    private var pollTask: Task<Void, Never>?
    private var observerTokens: [NSObjectProtocol] = []

    private init() {
        isAuthorized = AXIsProcessTrusted()
        if isAuthorized { refresh() }
        startObserving()
        startPolling()
    }

    func refresh() {
        guard AXIsProcessTrusted() else {
            isAuthorized = false
            windows = []
            return
        }
        isAuthorized = true
        var out: [WindowBounds] = []
        for app in NSWorkspace.shared.runningApplications
            where app.activationPolicy == .regular {
            let pid = app.processIdentifier
            let axApp = AXUIElementCreateApplication(pid_t(pid))
            var windowsCF: CFTypeRef?
            let r = AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsCF)
            guard r == .success, let axWindows = windowsCF as? [AXUIElement] else { continue }
            for ax in axWindows {
                if let bounds = copyFrame(of: ax) {
                    let name = app.localizedName ?? "Window"
                    let children = copyChildElements(of: ax, depth: 2, ownerId: "\(pid).\(bounds.origin.x).\(bounds.origin.y).\(Int(bounds.size.width))x\(Int(bounds.size.height))")
                    out.append(WindowBounds(
                        id: "\(pid).\(bounds.origin.x).\(bounds.origin.y).\(Int(bounds.size.width))x\(Int(bounds.size.height))",
                        ownerName: name,
                        frame: bounds,
                        children: children
                    ))
                }
            }
        }
        windows = out
    }

    /// Returns the smallest accessibility element whose frame contains
    /// the given point. The point is in **global** Cocoa coords (Y-up,
    /// origin at the primary display's bottom-left). Walks every
    /// known window, then every known child. "Smallest" means deepest
    /// (most specific) hit — for example, a text field inside a window
    /// returns the text field, not the window. Returns nil if the
    /// point falls outside all known elements.
    func element(at globalPoint: CGPoint) -> ElementInfo? {
        var best: (info: ElementInfo, area: CGFloat)?
        for win in windows {
            // Check window first (small frame counts; whole window).
            if win.frame.contains(globalPoint) {
                let area = win.frame.width * win.frame.height
                if best == nil || area < best!.area {
                    best = (ElementInfo(
                        id: win.id,
                        frame: win.frame,
                        role: "AXWindow",
                        title: nil,
                        label: win.ownerName,
                        identifier: nil,
                        value: nil
                    ), area)
                }
                // Then check children of that window and prefer the
                // smallest containing one.
                for child in win.children {
                    if child.frame.contains(globalPoint) {
                        let a = child.frame.width * child.frame.height
                        if best == nil || a < best!.area {
                            best = (child, a)
                        }
                    }
                }
            }
        }
        return best?.info
    }

    /// One element + the point on its rect edge nearest to the query
    /// point, used by the smart-measurement tools (gap, edge-to-edge,
    /// element-to-element). Distance is from the query point to
    /// `nearestPoint` — zero when the point is inside the rect.
    struct NearestElement: Sendable {
        let info: ElementInfo
        let nearestPoint: CGPoint
        let distance: CGFloat
    }

    /// Returns up to `count` elements whose nearest point to the query
    /// point is within `maxDistance`, sorted by distance ascending.
    /// Used by the Gap tool to auto-detect the two surrounding
    /// elements, and by ElementToElement to find the element under
    /// each click. Walks every known window frame + child element
    /// frame; performance is O(windows + children) per call.
    func nearestElements(to globalPoint: CGPoint, count: Int = 8, maxDistance: CGFloat = 80) -> [NearestElement] {
        var out: [NearestElement] = []
        for win in windows {
            let winNearest = Self.closestPoint(in: win.frame, to: globalPoint)
            let winDist = hypot(winNearest.x - globalPoint.x, winNearest.y - globalPoint.y)
            if winDist <= maxDistance {
                out.append(NearestElement(
                    info: ElementInfo(
                        id: win.id,
                        frame: win.frame,
                        role: "AXWindow",
                        title: nil,
                        label: win.ownerName,
                        identifier: nil,
                        value: nil
                    ),
                    nearestPoint: winNearest,
                    distance: winDist
                ))
            }
            for child in win.children {
                let n = Self.closestPoint(in: child.frame, to: globalPoint)
                let d = hypot(n.x - globalPoint.x, n.y - globalPoint.y)
                if d <= maxDistance {
                    out.append(NearestElement(info: child, nearestPoint: n, distance: d))
                }
            }
        }
        out.sort { $0.distance < $1.distance }
        if out.count > count { out = Array(out.prefix(count)) }
        return out
    }

    /// The point on `rect` closest to `point`. If the point is inside
    /// the rect, returns the point itself (distance 0). Otherwise
    /// clamps each axis to the rect's bounds, which is the standard
    /// "closest point on axis-aligned rect" formula.
    static func closestPoint(in rect: CGRect, to point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, rect.minX), rect.maxX),
            y: min(max(point.y, rect.minY), rect.maxY)
        )
    }

    // MARK: - Attribute reading helpers

    private func copyFrame(of element: AXUIElement) -> CGRect? {
        var posCF: CFTypeRef?
        var sizeCF: CFTypeRef?
        let r1 = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posCF)
        let r2 = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeCF)
        guard r1 == .success, r2 == .success,
              let pos = posCF, let size = sizeCF else { return nil }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        if CFGetTypeID(pos) == AXValueGetTypeID() {
            AXValueGetValue(pos as! AXValue, .cgPoint, &pt)
        }
        if CFGetTypeID(size) == AXValueGetTypeID() {
            AXValueGetValue(size as! AXValue, .cgSize, &sz)
        }
        // The Accessibility API reports frames in **top-left, Y-down** screen
        // coordinates. The rest of the app (cursorGlobal == NSEvent.mouseLocation,
        // NSScreen.frame, the tools, the overlay) uses **bottom-left, Y-up**
        // Cocoa coordinates. Convert here so every consumer compares AX frames
        // against the cursor in the same space — without this the vertical
        // containment / straddle checks are mirrored (which is why the Gap tool
        // found nothing and the Smart tool mis-positioned tall elements).
        return Self.axRectToCocoa(CGRect(origin: pt, size: sz))
    }

    /// Converts an AX rect (top-left origin, Y-down) to Cocoa global coordinates
    /// (bottom-left origin, Y-up), flipping around the primary display height.
    static func axRectToCocoa(_ r: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height ?? 0
        return CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    /// Frames + labels (Cocoa coords) of the **siblings** of the deepest AX
    /// element at `globalCocoa`. This is an on-demand hit-test
    /// (`AXUIElementCopyElementAtPosition`) rather than the cached 2-level
    /// `windows` snapshot, so it reaches deeply-nested peers — list rows,
    /// toolbar buttons — that the snapshot misses. Used by the Gap tool to
    /// measure the gap between real adjacent elements.
    func siblingFrames(at globalCocoa: CGPoint) -> [(frame: CGRect, label: String)] {
        guard AXIsProcessTrusted() else { return [] }
        let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height ?? 0
        let sys = AXUIElementCreateSystemWide()
        var elRef: AXUIElement?
        // AXUIElementCopyElementAtPosition wants AX (top-left, Y-down) coords.
        guard AXUIElementCopyElementAtPosition(sys, Float(globalCocoa.x), Float(primaryHeight - globalCocoa.y), &elRef) == .success,
              let el = elRef else { return [] }

        // The element's siblings = its parent's children.
        var peers: [AXUIElement] = [el]
        var parentRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parentRef) == .success,
           let pcf = parentRef, CFGetTypeID(pcf) == AXUIElementGetTypeID() {
            var kidsRef: CFTypeRef?
            if AXUIElementCopyAttributeValue((pcf as! AXUIElement), kAXChildrenAttribute as CFString, &kidsRef) == .success,
               let kids = kidsRef as? [AXUIElement] {
                peers = kids
            }
        }

        return peers.compactMap { kid in
            guard let f = copyFrame(of: kid), f.width > 1, f.height > 1 else { return nil }
            let label = copyString(kid, kAXTitleAttribute)
                ?? copyString(kid, kAXDescriptionAttribute)
                ?? copyString(kid, kAXValueAttribute)
                ?? copyString(kid, kAXRoleAttribute)
                ?? "element"
            return (f, label)
        }
    }

    private func copyString(_ element: AXUIElement, _ attr: String) -> String? {
        var v: CFTypeRef?
        let r = AXUIElementCopyAttributeValue(element, attr as CFString, &v)
        guard r == .success, let s = v as? String, !s.isEmpty else { return nil }
        return s
    }

    private func copyChildElements(of element: AXUIElement, depth: Int, ownerId: String) -> [ElementInfo] {
        guard depth > 0 else { return [] }
        var out: [ElementInfo] = []
        var childrenCF: CFTypeRef?
        let r = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenCF)
        guard r == .success, let kids = childrenCF as? [AXUIElement] else { return [] }
        for (i, child) in kids.enumerated() {
            if let f = copyFrame(of: child) {
                let role = copyString(child, kAXRoleAttribute)
                let title = copyString(child, kAXTitleAttribute)
                let label = copyString(child, kAXLabelValueAttribute)
                let identifier = copyString(child, kAXIdentifierAttribute)
                let value = copyString(child, kAXValueAttribute)
                out.append(ElementInfo(
                    id: "\(ownerId).\(i).\(Int(f.minX)).\(Int(f.minY)).\(Int(f.width))x\(Int(f.height))",
                    frame: f,
                    role: role,
                    title: title,
                    label: label,
                    identifier: identifier,
                    value: value
                ))
            }
            out.append(contentsOf: copyChildElements(of: child, depth: depth - 1, ownerId: "\(ownerId).\(i)"))
        }
        return out
    }

    private func startObserving() {
        let nc = NSWorkspace.shared.notificationCenter
        let tokens: [NSObjectProtocol] = [
            nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            },
            nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            },
            nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        ]
        observerTokens = tokens
    }

    private func startPolling() {
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self else { return }
                await MainActor.run { self.refresh() }
            }
        }
    }
}
