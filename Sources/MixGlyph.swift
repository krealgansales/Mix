import AppKit

enum MixGlyph {
    // Redraw at the active display scale. macOS supplies the foreground color.
    static let template: NSImage = {
        let image = NSImage(size: NSSize(width:18,height:18), flipped:true) { _ in
            NSColor.black.setFill()
            for (x,y) in [(3.5,8.0), (9.0,12.5), (14.5,6.0)] as [(CGFloat,CGFloat)] {
                let rail = NSRect(x:x-0.8, y:1.5, width:1.6, height:15)
                NSBezierPath(roundedRect:rail,xRadius:0.8,yRadius:0.8).fill()
                NSBezierPath(ovalIn:NSRect(x:x-2.15,y:y-2.15,width:4.3,height:4.3)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Mix"
        return image
    }()
}
