import Foundation
import CoreGraphics
import ImageIO
let rgb=CGColorSpaceCreateDeviceRGB()
for n in [16,32,128,256,512]{
 for r in [1,2]{
 let s=n*r
 let c=CGContext(data:nil,width:s,height:s,bitsPerComponent:8,bytesPerRow:0,space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
 c.scaleBy(x:CGFloat(s)/1024,y:CGFloat(s)/1024)
 c.addPath(CGPath(roundedRect:CGRect(x:60,y:60,width:904,height:904),cornerWidth:213,cornerHeight:213,transform:nil));c.clip()
 let g=CGGradient(colorsSpace:rgb,colors:[CGColor(red:0.12,green:0.24,blue:0.29,alpha:1),CGColor(red:0.015,green:0.045,blue:0.09,alpha:1)] as CFArray,locations:[0,1])!
 c.drawLinearGradient(g,start:CGPoint(x:0,y:1024),end:CGPoint(x:1024,y:0),options:[])
 c.translateBy(x:512,y:512);c.setLineWidth(50);c.setLineCap(.round);c.setStrokeColor(red:0.36,green:0.96,blue:0.78,alpha:1)
 for _ in 1...4{
 c.move(to:CGPoint(x:-290,y:133));c.addLine(to:CGPoint(x:-290,y:212));c.addQuadCurve(to:CGPoint(x:-212,y:290),control:CGPoint(x:-290,y:290));c.addLine(to:CGPoint(x:-133,y:290));c.strokePath();c.rotate(by:CGFloat.pi/2)
 }
 c.setFillColor(red:0.87,green:1,blue:0.99,alpha:1)
 c.move(to:CGPoint(x:-102,y:138));c.addQuadCurve(to:CGPoint(x:-65,y:158),control:CGPoint(x:-100,y:175));c.addLine(to:CGPoint(x:170,y:22));c.addQuadCurve(to:CGPoint(x:170,y:-22),control:CGPoint(x:210,y:0));c.addLine(to:CGPoint(x:-65,y:-158));c.addQuadCurve(to:CGPoint(x:-102,y:-138),control:CGPoint(x:-100,y:-175));c.fillPath()
 let url=URL(fileURLWithPath:"../AppIcon.iconset/icon_\(n)x\(n)"+(r==1 ? "":"@2x")+".png")
 let dest=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
 CGImageDestinationAddImage(dest,c.makeImage()!,nil);CGImageDestinationFinalize(dest)
 }
}
func big(_ v:Int)->Data { var t=UInt32(v).bigEndian;return Data(bytes:&t,count:4) }
var icons=Data()
for (id,img) in [("icp4","16x16"),("icp5","32x32"),("icp6","32x32@2x"),("ic07","128x128"),("ic08","256x256"),("ic09","512x512"),("ic10","512x512@2x"),("ic11","16x16@2x"),("ic12","32x32@2x"),("ic13","128x128@2x"),("ic14","256x256@2x")] {
 let bytes=try Data(contentsOf:URL(fileURLWithPath:"../AppIcon.iconset/icon_\(img).png"))
 icons.append(Data(id.utf8)); icons.append(big(bytes.count+8));icons.append(bytes)
}
try (Data("icns".utf8)+big(icons.count+8)+icons).write(to:URL(fileURLWithPath:"AppIcon.icns"))
