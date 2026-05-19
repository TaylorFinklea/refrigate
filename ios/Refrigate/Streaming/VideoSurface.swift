import SwiftUI

/// SwiftUI bridge that hosts whichever UIView a stream player (or coordinator)
/// hands in. Takes a closure rather than the player directly so callers can
/// swap in a coordinator-backed view without changing this type's shape.
struct VideoSurface: UIViewRepresentable {
    let viewProvider: () -> UIView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        attach(viewProvider(), to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let current = uiView.subviews.first
        let desired = viewProvider()
        if current !== desired {
            uiView.subviews.forEach { $0.removeFromSuperview() }
            attach(desired, to: uiView)
        }
    }

    private func attach(_ view: UIView, to container: UIView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}
