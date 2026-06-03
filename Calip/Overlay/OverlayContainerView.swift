import AppKit
import SwiftUI

final class OverlayContainerView: NSView {
    private let hosting: NSHostingView<AnyView>

    init(rootView: some View) {
        let view = rootView.ignoresSafeArea()
        self.hosting = NSHostingView(rootView: AnyView(view))
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = .clear
        hosting.translatesAutoresizingMaskIntoConstraints = false
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = .clear
        addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.topAnchor.constraint(equalTo: topAnchor),
            hosting.bottomAnchor.constraint(equalTo: bottomAnchor),
            hosting.leadingAnchor.constraint(equalTo: leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { false }
}
