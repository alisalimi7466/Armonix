import SwiftUI
import AppKit

struct SpaceBackdrop: View {
    @Environment(\.colorScheme) var scheme
    var body: some View {
        GeometryReader { g in
            ZStack {
                (scheme == .dark ? Color(red: 0.025, green: 0.045, blue: 0.09) : Color(red: 0.93, green: 0.96, blue: 0.99))
                RadialGradient(colors: [.indigo.opacity(0.19), .clear], center: .topTrailing, startRadius: 10, endRadius: 650)
                RadialGradient(colors: [.cyan.opacity(0.08), .clear], center: .bottomLeading, startRadius: 20, endRadius: 500)
                Canvas { context, size in
                    for i in 0..<90 {
                        let x = Double((i * 193 + 19) % 997) / 997 * size.width
                        let y = Double((i * 137 + 51) % 991) / 991 * size.height
                        let radius: Double = i % 9 == 0 ? 2 : 1
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius, height: radius)), with: .color(.cyan.opacity(scheme == .dark ? 0.25 : 0.16)))
                    }
                }
                Circle().stroke(.cyan.opacity(0.05), lineWidth: 1).frame(width: 720, height: 720).offset(x: g.size.width * 0.3, y: g.size.height * 0.45)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
struct SwipeReader: NSViewRepresentable {
    var onSwipe: (Int) -> Void
    final class Surface: NSView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }
    final class Coordinator {
        var token: Any?
        weak var view: NSView?
        var action: (Int) -> Void
        var x = 0.0, y = 0.0
        var last = Date.distantPast
        init(_ action: @escaping (Int) -> Void) { self.action = action }
        deinit { if let token { NSEvent.removeMonitor(token) } }
    }
    func makeCoordinator() -> Coordinator { Coordinator(onSwipe) }
    func makeNSView(context: Context) -> NSView {
        let view = Surface(); let coordinator = context.coordinator; coordinator.view = view
        coordinator.token = NSEvent.addLocalMonitorForEvents(matching: [.swipe, .scrollWheel]) { [weak coordinator] event in
            guard let c = coordinator, let view = c.view, event.window == view.window,
                  view.bounds.contains(view.convert(event.locationInWindow, from: nil)),
                  !(event.window?.firstResponder is NSTextView), Date().timeIntervalSince(c.last) > 0.5 else { return event }
            // Horizontal subscription chips must keep their own scrolling gesture.
            var target = event.window?.contentView?.hitTest(event.locationInWindow)
            while let current = target {
                if let scroll = current as? NSScrollView, let document = scroll.documentView,
                   document.frame.width > scroll.contentView.bounds.width + 8 { return event }
                target = current.superview
            }
            if event.type == .swipe, abs(event.deltaX) > 0 {
                c.last = Date(); c.action(event.deltaX > 0 ? -1 : 1); return nil
            }
            if event.phase == .began { c.x = 0; c.y = 0 }
            c.x += event.scrollingDeltaX; c.y += event.scrollingDeltaY
            if abs(c.x) > 100 && abs(c.x) > abs(c.y) * 2 {
                c.last = Date(); c.action(c.x > 0 ? -1 : 1); c.x = 0; c.y = 0; return nil
            }
            return event
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) { context.coordinator.action = onSwipe }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let token = coordinator.token { NSEvent.removeMonitor(token); coordinator.token = nil }
    }
}
