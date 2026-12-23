import Foundation
import CoreGraphics
import ImageIO

let dir = URL(fileURLWithPath:CommandLine.arguments[1])
let rgb = CGColorSpace(name:CGColorSpace.sRGB)!
let source = CGImageSourceCreateWithURL(URL(fileURLWithPath:"Resources/Icon.png") as CFURL,nil)!
let art = CGImageSourceCreateImageAtIndex(source,0,nil)!

// Keep the same optical margins at each macOS icon size.
for n in [16,32,128,256,512] {
    for s in 1...2 {
        let v = n*s
        let c = CGContext(data:nil,width:v,height:v,bitsPerComponent:8,bytesPerRow:0,space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        let scale = CGFloat(v)/1024
        c.scaleBy(x:scale,y:scale)
        let bounds = CGRect(x:100,y:100,width:824,height:824)
        let mask = CGPath(roundedRect:bounds,cornerWidth:199,cornerHeight:199,transform:nil)
        c.saveGState()
        c.setShadow(offset:CGSize(width:0,height:-10*scale),blur:16*scale,color:CGColor(gray:0,alpha:0.22))
        c.setFillColor(CGColor(gray:0.94,alpha:1))
        c.addPath(mask)
        c.fillPath()
        c.restoreGState()
        c.addPath(mask)
        c.clip()
        c.interpolationQuality = .high
        let ratio = bounds.width/1010
        c.draw(art,in:CGRect(x:512-623*ratio,y:512-(1254-633)*ratio,width:1254*ratio,height:1254*ratio))
        let name = "icon_\(n)x\(n)" + (s==2 ? "@2x" : "") + ".png"
        let file = CGImageDestinationCreateWithURL(dir.appendingPathComponent(name) as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(file,c.makeImage()!,nil)
        precondition(CGImageDestinationFinalize(file))
    }
}
func chunk(_ code: String, _ payload: Data) -> Data {
    var length = UInt32(payload.count + 8).bigEndian
    return Data(code.utf8) + withUnsafeBytes(of: &length) { Data($0) } + payload
}
var data = Data()
for (type, name) in [("icp4","16x16"), ("ic11","16x16@2x"), ("icp5","32x32"), ("ic12","32x32@2x"), ("ic07","128x128"), ("ic13","128x128@2x"), ("ic08","256x256"), ("ic14","256x256@2x"), ("ic09","512x512"), ("ic10","512x512@2x")] {
    let png = try Data(contentsOf: dir.appendingPathComponent("icon_" + name + ".png"))
    data.append(chunk(type,png))
}
try chunk("icns",data).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
