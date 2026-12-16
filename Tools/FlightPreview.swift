import AppKit
import ImageIO
import UniformTypeIdentifiers

@main struct FlightPreview {
    static func main() {
        let app=NSApplication.shared;app.setActivationPolicy(.accessory)
        let output=URL(fileURLWithPath:CommandLine.arguments[1]);try! FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let view=FlightView(frame:NSRect(x:0,y:0,width:720,height:360))
        let window=NSWindow(contentRect:view.frame,styleMask:[.titled],backing:.buffered,defer:false)
        app.finishLaunching();window.title="Armonix · launch animation verification";window.contentView=view;window.orderFront(nil)
        view.configure(active:true,reduced:false,paused:false,interval:1.0/24,start:Date())
        let zero=FlightFrame(seconds:0,active:true), burn=FlightFrame(seconds:2.2,active:true)
        precondition(zero.ignition==0 && zero.lift==0 && burn.ignition>0.9 && burn.lift==0)
        precondition(FlightFrame(seconds:30,active:true).camera>FlightFrame(seconds:20,active:true).camera)
        func capture(_ name:String) -> CGImage {
            let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep)
            try! rep.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name));return rep.cgImage!
        }
        let gif=CGImageDestinationCreateWithURL(output.appendingPathComponent("Armonix-launch.gif") as CFURL,UTType.gif.identifier as CFString,81,nil)!
        CGImageDestinationSetProperties(gif,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
        for i in 0...80 {
            view.previewTime=Double(i)*0.2;view.needsDisplay=true;view.displayIfNeeded()
            let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep)
            if [0,5,15,30,60,80].contains(i){try! rep.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent("mac-\(i).png"))}
            CGImageDestinationAddImage(gif,rep.cgImage!,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:0.2]] as CFDictionary)
        }
        precondition(CGImageDestinationFinalize(gif));view.previewTime=nil
        view.configure(active:false,reduced:false,paused:false,interval:1.0/24,start:nil)
        view.configure(active:true,reduced:false,paused:false,interval:1.0/24,start:Date())
        let baseline=view.renderedFrames
        DispatchQueue.main.asyncAfter(deadline:.now()+1) {_ = capture("live-1.png")}
        DispatchQueue.main.asyncAfter(deadline:.now()+4) {
            _ = capture("live-4.png");print("Timer fires: \(view.timerFires), visible: \(window.isVisible), hidden: \(view.isHiddenOrHasHiddenAncestor)");precondition(view.renderedFrames-baseline>30,"Live animation timer froze")
            print("PASS: live renderer advanced \(view.renderedFrames-baseline) frames; staged ignition/lift/camera and GIF exported")
            view.stopClock();window.orderOut(nil);fflush(stdout);exit(0)
        }
        app.run()
    }
}
