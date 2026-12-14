import SwiftUI

/// All artwork is vector based; no video, textures or network assets.
struct SpaceScene: View {
    let active: Bool
    let connected: Bool
    let reduceMotion: Bool
    var flightStart: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var launchDate = Date()
    @State private var settled = false
    private var motion: Bool { !reduceMotion && !systemReduceMotion }
    private let cyan = Color(red: 0.31, green: 0.82, blue: 0.82)
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RadialGradient(colors: [cyan.opacity(0.13), .clear], center: .center, startRadius: 0, endRadius: 165)
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !active || !motion || settled)) { context in
                    let t = active ? (motion ? max(0, context.date.timeIntervalSince(launchDate)) : 12) : 0
                    let altitude = active ? min(1, t / 10) : 0
                    Canvas { drawing, size in
                        for index in 0..<42 {
                            let x = Double((index * 97 + 13) % 997) / 997 * size.width
                            let originY = Double((index * 61 + 31) % 211)
                            let y = (originY + t.truncatingRemainder(dividingBy: 30) * 16).truncatingRemainder(dividingBy: max(1, size.height))
                            let width: Double = index % 5 == 0 ? 2.5 : 1.3
                            let height = active && motion ? Double(index % 3 + 2) * 3 : width
                            let rect = CGRect(x: x, y: y, width: width, height: height)
                            drawing.fill(Path(roundedRect: rect, cornerRadius: width), with: .color(cyan.opacity(index % 3 == 0 ? 0.5 : 0.22)))
                        }
                        // Atmosphere, cloud layers and the surface descend as the craft rises.
                        let ground = size.height - 30 + altitude * size.height * 1.2
                        let earth = CGRect(x: -size.width * 0.15, y: ground, width: size.width * 1.3, height: size.width * 0.55)
                        drawing.fill(Path(ellipseIn: earth), with: .linearGradient(Gradient(colors: [.teal.opacity(0.7), .blue.opacity(0.25), .indigo.opacity(0.2)]), startPoint: CGPoint(x: 0, y: ground), endPoint: CGPoint(x: 0, y: ground + 120)))
                        drawing.stroke(Path(ellipseIn: earth.insetBy(dx: -5, dy: -5)), with: .color(cyan.opacity(0.4)), lineWidth: 3)
                        let pad = CGRect(x: size.width / 2 - 58, y: ground - 8, width: 116, height: 9)
                        drawing.fill(Path(roundedRect: pad, cornerRadius: 4), with: .color(.gray.opacity(0.6)))
                        for i in 0..<7 {
                            let cx = Double(i) * size.width / 6
                            let cy = ground - 25 - Double(i % 3) * 31
                            drawing.fill(Path(ellipseIn: CGRect(x: cx - 40, y: cy, width: 100, height: 17)), with: .color(.white.opacity(max(0, 0.11 - altitude * 0.25))))
                        }
                        if active {
                            for i in 0..<18 {
                                let age = (t * 1.7 + Double(i) / 18).truncatingRemainder(dividingBy: 1)
                                let x = size.width / 2 + sin(Double(i) * 2.4) * age * 28
                                let y = size.height / 2 + 5 + age * 100
                                drawing.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 4)), with: .color(.orange.opacity((1-age)*0.7)))
                            }
                        }
                    }
                }
                VStack(spacing: 0) {
                    Spacecraft()
                        .frame(width: 90, height: 122)
                        .shadow(color: cyan.opacity(active ? 0.32 : 0.10), radius: 18)
                    if active {
                        Flame().fill(LinearGradient(colors: [.yellow, .orange, .red.opacity(0.85), .clear], startPoint: .top, endPoint: .bottom))
                            .frame(width: 30, height: motion ? 69 : 40).offset(y: -8)
                            .shadow(color: .red.opacity(0.65), radius: 13)
                    } else { Color.clear.frame(width: 25, height: 35) }
                }
                .offset(y: active ? -38 : 46)
                .animation(motion ? .easeInOut(duration: 9) : nil, value: active)
                Astronaut().frame(width: 38, height: 56)
                    .rotationEffect(.degrees(active ? -12 : 12))
                    .offset(x: min(geometry.size.width * 0.29, 135), y: active ? -38 : 25)
                    .animation(motion ? .easeInOut(duration: 1) : nil, value: active)
                VStack {
                    HStack {
                        Text(connected ? L("مدار برقرار", "ORBIT ESTABLISHED") : active ? L("در حال صعود", "ASCENDING") : L("سکوی پرتاب", "LAUNCH PAD"))
                            .font(.system(size: 9, weight: .semibold, design: .monospaced)).tracking(2).foregroundStyle(cyan.opacity(0.8))
                        Spacer()
                        Image(systemName: "sparkle").foregroundStyle(cyan.opacity(0.5))
                    }
                    Spacer()
                }.padding(.horizontal, 24).padding(.top, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .task(id: active) {
            if active {
                launchDate = flightStart ?? Date()
                let remaining = max(0, 12 - Date().timeIntervalSince(launchDate))
                settled = remaining == 0
                if remaining > 0 {
                    do { try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000)) } catch { return }
                    settled = true
                }
            } else { settled = false }
        }
        
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(active ? L("فضاپیما در حال صعود به مدار", "Spacecraft ascending to orbit") : L("فضاپیما و فضانورد روی سکوی پرتاب", "Spacecraft and astronaut ready for launch"))
    }
}
private struct RocketHull: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: 0))
        p.addCurve(to: CGPoint(x: r.width * 0.76, y: r.height), control1: CGPoint(x: r.width * 0.9, y: r.height * 0.3), control2: CGPoint(x: r.width * 0.85, y: r.height * 0.7))
        p.addLine(to: CGPoint(x: r.width * 0.24, y: r.height))
        p.addCurve(to: CGPoint(x: r.midX, y: 0), control1: CGPoint(x: r.width * 0.15, y: r.height * 0.7), control2: CGPoint(x: r.width * 0.1, y: r.height * 0.3))
        p.closeSubpath(); return p
    }
}
private struct RocketFin: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); p.move(to: CGPoint(x: r.width, y: 0)); p.addLine(to: CGPoint(x: 0, y: r.height * 0.8)); p.addLine(to: CGPoint(x: 0, y: r.height)); p.addLine(to: CGPoint(x: r.width, y: r.height * 0.8)); p.closeSubpath(); return p
    }
}
private struct Spacecraft: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 26) {
                RocketFin().fill(Color.teal).frame(width: 22, height: 54)
                RocketFin().fill(Color.cyan.opacity(0.8)).frame(width: 22, height: 54).scaleEffect(x: -1)
            }
            RocketHull().fill(LinearGradient(colors: [Color(white: 0.64), .white, Color(white: 0.80)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 62, height: 116)
            VStack(spacing: 13) {
                Circle().fill(Color(red: 0.05, green: 0.18, blue: 0.24)).frame(width: 25, height: 25)
                    .overlay(Circle().stroke(Color.cyan.opacity(0.8), lineWidth: 3))
                    .overlay(Capsule().fill(.white.opacity(0.6)).frame(width: 3, height: 9).rotationEffect(.degrees(35)).offset(x: -5, y: -4))
                HStack(spacing: 7) {
                    ForEach(0..<3) { _ in Capsule().fill(Color.gray.opacity(0.6)).frame(width: 2, height: 19) }
                }
                Text("A").font(.system(size: 10, weight: .black, design: .rounded)).foregroundStyle(.teal)
                RoundedRectangle(cornerRadius: 2).fill(Color(red: 0.12, green: 0.23, blue: 0.28)).frame(width: 29, height: 10)
                    .overlay(HStack(spacing: 3) { ForEach(0..<4) { _ in Rectangle().fill(.orange).frame(width: 3, height: 5) } })
            }.padding(.bottom, 3)
        }
    }
}
private struct Flame: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); p.move(to: .zero)
        p.addQuadCurve(to: CGPoint(x: r.midX, y: r.height), control: CGPoint(x: 0, y: r.height * 0.55))
        p.addQuadCurve(to: CGPoint(x: r.width, y: 0), control: CGPoint(x: r.width, y: r.height * 0.55))
        p.closeSubpath(); return p
    }
}
private struct Astronaut: View {
    var body: some View {
        VStack(spacing: -3) {
            Circle().fill(Color(white: 0.93)).frame(width: 27, height: 27)
                .overlay(RoundedRectangle(cornerRadius: 7).fill(LinearGradient(colors: [Color.cyan.opacity(0.7), Color(red: 0.07, green: 0.15, blue: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 21, height: 14))
            RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.87)).frame(width: 22, height: 21)
                .overlay(RoundedRectangle(cornerRadius: 2).fill(.teal).frame(width: 10, height: 7))
            HStack(spacing: 5) { Capsule().fill(Color(white: 0.84)); Capsule().fill(Color(white: 0.84)) }.frame(width: 20, height: 13)
        }
        .overlay(alignment: .leading) { Capsule().fill(Color.gray.opacity(0.9)).frame(width: 6, height: 20).offset(x: -4, y: 3) }
        .overlay(alignment: .trailing) { Capsule().fill(.white).frame(width: 7, height: 21).rotationEffect(.degrees(-28)).offset(x: 5, y: 2) }
        .overlay { Circle().fill(.orange).frame(width: 4, height: 4).offset(x: 5, y: 7) }
        .shadow(color: .cyan.opacity(0.1), radius: 5)
    }
}
