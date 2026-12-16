import SwiftUI
import AppKit

/// Every position is derived from one monotonic launch clock, never an implicit layout animation.
struct FlightFrame {
    let ignition: Double, lift: Double, camera: Double, sky: Double
    static func smooth(_ value: Double) -> Double { let x = min(1, max(0, value)); return x*x*(3-2*x) }
    init(seconds: Double, active: Bool) {
        let t = active ? max(0, seconds) : 0
        ignition = active ? Self.smooth((t-0.45)/1.8) : 0
        lift = active ? Self.smooth((t-2.4)/6.0) : 0
        camera = active ? 150*Self.smooth((t-3.0)/5.0) + max(0,t-8)*42 : 0
        sky = active ? Self.smooth((t-3)/12) : 0
    }
}

struct SpaceScene: NSViewRepresentable {
    let active: Bool
    let connected: Bool
    let reduceMotion: Bool
    var flightStart: Date? = nil
    var frameInterval: TimeInterval = 1.0/24
    var paused = false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    func makeNSView(context: Context) -> FlightView { FlightView() }
    func updateNSView(_ view: FlightView, context: Context) {
        view.configure(active: active, reduced: reduceMotion || systemReduceMotion,
                       paused: paused, interval: frameInterval, start: flightStart)
    }
    static func dismantleNSView(_ view: FlightView, coordinator: ()) { view.stopClock() }
}

final class FlightView: NSView {
    override var isFlipped: Bool { true }
    private var timer: Timer?
    private var active = false, reduced = false, paused = false
    private var interval = 1.0/24, launchUptime = ProcessInfo.processInfo.systemUptime
    private var sessionDate: Date?
    private(set) var renderedFrames = 0
    private(set) var timerFires = 0
    var previewTime: Double?
    override init(frame: NSRect) { super.init(frame: frame); setAccessibilityLabel("Armonix · spacecraft launch through the atmosphere") }
    required init?(coder: NSCoder) { fatalError("Not supported") }
    func configure(active: Bool, reduced: Bool, paused: Bool, interval: Double, start: Date?) {
        if active && (!self.active || (start != nil && start != sessionDate)) {
            launchUptime = ProcessInfo.processInfo.systemUptime - max(0, start.map { Date().timeIntervalSince($0) } ?? 0)
        }
        let changed = self.interval != interval
        self.active=active; self.reduced=reduced; self.paused=paused; self.interval=interval; sessionDate=start
        if changed { stopClock() }; refreshClock(); needsDisplay=true
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); refreshClock() }
    func stopClock() { timer?.invalidate(); timer=nil }
    private func refreshClock() {
        guard window != nil, active, !reduced, !paused else { stopClock(); return }
        guard timer == nil else { return }
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }; self.timerFires += 1
            guard let window=self.window, window.isVisible, !window.isMiniaturized, !self.isHiddenOrHasHiddenAncestor else { return }
            self.needsDisplay=true; self.displayIfNeeded()
        }
        RunLoop.main.add(t, forMode: .common); timer=t
    }
    override func draw(_ dirtyRect: NSRect) {
        renderedFrames += 1
        let t = previewTime ?? (reduced ? 0 : max(0, ProcessInfo.processInfo.systemUptime-launchUptime))
        drawFlight(seconds: t, active: active)
    }
    func drawFlight(seconds t: Double, active: Bool) {
        let f=FlightFrame(seconds: t, active: active), w=bounds.width, h=bounds.height
        guard w>0,h>0 else { return }
        let sx=w/720, sy=h/360
        NSGraphicsContext.saveGraphicsState()
        let transform=AffineTransform(scaleByX: sx, byY: sy); (transform as NSAffineTransform).concat()
        func color(_ r: Double,_ g: Double,_ b: Double,_ a: Double=1) -> NSColor { NSColor(calibratedRed:r,green:g,blue:b,alpha:a) }
        func rect(_ x: Double,_ y: Double,_ width: Double,_ height: Double,_ c: NSColor,_ radius: Double=0) {
            c.setFill(); NSBezierPath(roundedRect:NSRect(x:x,y:y,width:width,height:height),xRadius:radius,yRadius:radius).fill()
        }
        func ellipse(_ x: Double,_ y: Double,_ width: Double,_ height: Double,_ c:NSColor) { c.setFill(); NSBezierPath(ovalIn:NSRect(x:x,y:y,width:width,height:height)).fill() }
        func label(_ text:String,_ x:Double,_ y:Double,_ size:Double,_ c:NSColor) {
            (text as NSString).draw(at:NSPoint(x:x,y:y),withAttributes:[.font:NSFont.monospacedSystemFont(ofSize:size,weight:.medium),.foregroundColor:c])
        }
        let top=color(0.06-0.04*f.sky,0.22-0.19*f.sky,0.34-0.27*f.sky)
        let bottom=color(0.18-0.15*f.sky,0.48-0.40*f.sky,0.60-0.48*f.sky)
        NSGradient(starting:top,ending:bottom)?.draw(in:NSRect(x:0,y:0,width:720,height:360),angle:90)
        let travel=f.camera
        for i in 0..<62 {
            let x=Double((i*97+19)%713), origin=Double((i*67+23)%359)
            let y=(origin+travel*0.44+(active ? max(0,t-8)*8 : 0)).truncatingRemainder(dividingBy:360)
            rect(x,y,i%5==0 ? 2:1,active && f.lift>0 ? 2+f.lift*5:2,color(0.72,0.91,1,0.10+f.sky*0.65),1)
        }
        let ground=305+travel
        // Fixed world layers move down through the camera, so the ascent remains legible in 2D.
        for (i,alt) in [160.0,380,650,950].enumerated() {
            let y=305-alt+travel
            if y > -180 && y < 380 {
                rect(0,y-140,720,140,color(0.25,0.68,0.9,0.05))
                rect(22,y,676,1,color(0.61,0.86,0.95,0.24))
                label(["LOWER ATMOSPHERE","STRATOSPHERE","UPPER ATMOSPHERE","EDGE OF SPACE"][i],24,y+7,9,color(0.78,0.92,1,0.68))
            }
        }
        for layer in 0..<5 {
            let y=ground-95-Double(layer)*210
            if y > -35 && y < 390 {
                for i in 0..<8 {
                    let x=Double(i)*108+Double(layer%2)*37-42
                    ellipse(x,y+Double(i%3)*9,125,22,color(0.91,0.98,1,0.20-Double(layer)*0.024))
                    ellipse(x+18,y-8+Double(i%3)*9,64,28,color(0.91,0.98,1,0.16))
                }
            }
        }
        ellipse(-130,ground,980,340,color(0.06,0.25,0.28))
        ellipse(-130,ground+12,980,340,color(0.05,0.17,0.22))
        rect(284,ground-3,152,8,color(0.48,0.63,0.67),3)
        for i in 0..<9 { rect(294+Double(i)*16,ground-2,7,5,color(0.92,0.70,0.33)) }
        rect(279,ground-89,7,89,color(0.32,0.51,0.57),2)
        rect(279,ground-89,48,5,color(0.32,0.51,0.57),2)
        let base=299-f.lift*126+(active ? sin(t*2)*f.lift*2:0)
        // Exhaust grows from zero while the craft is still resting on its launch pad.
        if f.ignition>0 {
            let length=f.ignition*(55+sin(t*17)*8), width=f.ignition*(14+sin(t*13)*2)
            let flame=NSBezierPath(); flame.move(to:NSPoint(x:360-width,y:base))
            flame.curve(to:NSPoint(x:360,y:base+length),controlPoint1:NSPoint(x:347,y:base+length*0.55),controlPoint2:NSPoint(x:357,y:base+length*0.8))
            flame.curve(to:NSPoint(x:360+width,y:base),controlPoint1:NSPoint(x:364,y:base+length*0.8),controlPoint2:NSPoint(x:374,y:base+length*0.5));flame.close()
            color(1,0.20,0.08,f.ignition).setFill();flame.fill()
            ellipse(354,base,12,length*0.65,color(1,0.72,0.20,f.ignition))
            for i in 0..<12 {
                let a=(t*0.7+Double(i)/12).truncatingRemainder(dividingBy:1)
                let x=360+sin(Double(i)*2.1)*a*(30+40*(1-f.lift))
                ellipse(x,base+a*65,3+6*a,4+4*a,color(1,0.54,0.24,(1-a)*0.38*f.ignition))
            }
        }
        // Rocket local coordinates: engine at zero, nose 108 units above it.
        NSGraphicsContext.saveGraphicsState();let local=AffineTransform(translationByX:360,byY:base);(local as NSAffineTransform).concat()
        let fins=NSBezierPath();fins.move(to:NSPoint(x:-18,y:-49));fins.line(to:NSPoint(x:-40,y:1));fins.line(to:NSPoint(x:40,y:1));fins.line(to:NSPoint(x:18,y:-49));fins.close();color(0.24,0.80,0.73).setFill();fins.fill()
        let hull=NSBezierPath();hull.move(to:NSPoint(x:0,y:-108));hull.curve(to:NSPoint(x:22,y:-2),controlPoint1:NSPoint(x:37,y:-73),controlPoint2:NSPoint(x:29,y:-32));hull.line(to:NSPoint(x:-22,y:-2));hull.curve(to:NSPoint(x:0,y:-108),controlPoint1:NSPoint(x:-29,y:-32),controlPoint2:NSPoint(x:-37,y:-73));hull.close()
        NSGradient(starting:color(0.63,0.74,0.81),ending:.white)?.draw(in:hull,angle:0)
        ellipse(-14,-79,28,28,color(0.13,0.80,0.83));ellipse(-11,-76,22,22,color(0.03,0.15,0.24));ellipse(-7,-72,4,9,color(0.77,0.96,1))
        for i in -1...1 { rect(Double(i)*6-1,-40,2,15,color(0.45,0.56,0.63),1) }
        label("A",-4,-23,14,color(0.03,0.39,0.40));rect(-16,-7,32,8,color(0.06,0.17,0.23),2)
        NSGraphicsContext.restoreGraphicsState()
        // Astronaut remains on the ground until lift-off, then floats alongside the craft.
        let ay=(ground-28)*(1-f.lift)+(base-40+sin(t*1.3)*5)*f.lift
        ellipse(457,ay-29,29,29,color(0.91,0.96,0.98));rect(461,ay-20,21,11,color(0.06,0.27,0.37),5)
        rect(460,ay,23,24,color(0.84,0.91,0.95),6);rect(466,ay+5,11,8,color(0.17,0.62,0.61),2)
        rect(457,ay+20,8,17,color(0.80,0.87,0.92),3);rect(477,ay+20,8,17,color(0.80,0.87,0.92),3)
        rect(452,ay+2,7,22,color(0.67,0.76,0.82),3);rect(485,ay-1,7,22,color(0.88,0.94,0.97),3)
        label(!active ? "LAUNCH PAD" : t<2.4 ? "IGNITION" : t<9 ? "LIFT-OFF" : "ASCENDING",24,20,11,color(0.78,0.96,1))
        NSGraphicsContext.restoreGraphicsState()
    }
    deinit { timer?.invalidate() }
}
