import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

// Work at the oriented source size. Only a small square is copied during drag.
final class Photo {
    static let color=CGColorSpace(name:CGColorSpace.sRGB)!
    static let bitmap=CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    static func accepts(_ url:URL)->Bool {
        ["jpg","jpeg","png","heic","heif","webp","tiff","tif"].contains(url.pathExtension.lowercased())
    }
    let width:Int, height:Int
    private let pixels:Data
    init(_ url:URL)throws {
        guard let source=CGImageSourceCreateWithURL(url as CFURL,nil),
              let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [String:Any],
              let w=props[kCGImagePropertyPixelWidth as String] as? Int,
              let h=props[kCGImagePropertyPixelHeight as String] as? Int,
              min(w,h)>=32,max(w,h)<=32768,w*h<=64000000 else {
            throw Issue("Use a readable still image between 32 pixels per side and 64 megapixels.")
        }
        let type=CGImageSourceGetType(source) as String? ?? ""
        if CGImageSourceGetCount(source)>1 && !["public.heic","public.heif"].contains(type) {
            throw Issue("Please choose a single still image. Animated or multi-page files are unsupported.")
        }
        let orientation=props[kCGImagePropertyOrientation as String] as? Int ?? 1
        let opts:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
                                 kCGImageSourceThumbnailMaxPixelSize:max(w,h),
                                 kCGImageSourceCreateThumbnailWithTransform:true,
                                 kCGImageSourceShouldCacheImmediately:true]
        let decoded=orientation == 1 ? CGImageSourceCreateImageAtIndex(source,0,nil) :
                                      CGImageSourceCreateThumbnailAtIndex(source,0,opts as CFDictionary)
        let wide=orientation>=5 ? h:w, high=orientation>=5 ? w:h
        let invalid=Issue("Could not read the full image. Try exporting it as PNG first.")
        func raster(_ image:CGImage?)throws->Data {
            guard let image=image,image.width==wide,image.height==high else{throw invalid}
            var data=Data(count:wide*high*4)
            try data.withUnsafeMutableBytes{(ptr:UnsafeMutableRawBufferPointer) in
                guard let context=CGContext(data:ptr.baseAddress,width:wide,height:high,bitsPerComponent:8,
                     bytesPerRow:wide*4,space:Self.color,bitmapInfo:Self.bitmap) else{throw Issue("Cannot allocate the image buffer.")}
                context.setBlendMode(.copy)
                context.draw(image,in:CGRect(x:0,y:0,width:wide,height:high))
            }
            return data
        }
        // ImageIO can return a nominally valid HEIC with no decoded pixels.
        let heif=["public.heic","public.heif"].contains(type)
        let data:Data
        if let native=try? raster(decoded), !heif || native.contains(where:{$0 != 0}) {
            data=native
        } else {
            guard heif,let png=try? runTool(["-i",url.path]+still),
                  let alt=CGImageSourceCreateWithData(png as CFData,nil) else{throw invalid}
            data=try raster(CGImageSourceCreateImageAtIndex(alt,0,nil))
            guard data.contains(where:{$0 != 0}) else{throw invalid}
        }
        width=wide;height=high;pixels=data
    }
    static func image(_ data:Data,_ w:Int,_ h:Int)throws->CGImage {
        guard let provider=CGDataProvider(data:data as CFData),
              let im=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:color,
                   bitmapInfo:CGBitmapInfo(rawValue:bitmap),provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
        else{throw Issue("Could not create image.")}
        return im
    }
    static func png(_ im:CGImage)throws->Data {
        let bytes=NSMutableData()
        guard let destination=CGImageDestinationCreateWithData(bytes,UTType.png.identifier as CFString,1,nil) else{throw Issue("PNG encoding unavailable.")}
        CGImageDestinationAddImage(destination,im,nil)
        guard CGImageDestinationFinalize(destination) else{throw Issue("Could not encode PNG.")}
        return bytes as Data
    }
    func preview()throws->Data{
        let scale=min(1.0,1920.0/Double(max(width,height)))
        let im=try Self.image(pixels,width,height)
        if scale==1{return try Self.png(im)}
        let w=max(1,Int(Double(width)*scale)),h=max(1,Int(Double(height)*scale))
        guard let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:Self.color,bitmapInfo:Self.bitmap) else{throw Issue("Preview unavailable.")}
        ctx.interpolationQuality = .high
        ctx.draw(im,in:CGRect(x:0,y:0,width:w,height:h))
        guard let small=ctx.makeImage() else{throw Issue("Preview unavailable.")}
        return try Self.png(small)
    }
    // Fill from the nearest available exterior border in each direction.
    func fillBox(_ b:Box,_ data:inout Data) {
        let n=b.w
        pixels.withUnsafeBytes { (source:UnsafeRawBufferPointer) in
            data.withUnsafeMutableBytes { (dst:UnsafeMutableRawBufferPointer) in
                for y in 0..<n {for x in 0..<n {
                    var sum=SIMD4<Double>.zero,weight=0.0
                    func add(_ u:Int,_ v:Int,_ d:Int){
                        guard u>=0,v>=0,u<width,v<height else{return}
                        let offset=(v*width+u)*4
                        let k=1.0/Double(d*d)
                        weight+=k
                        for channel in 0..<4{sum[channel]+=k*Double(source[offset+channel])}
                    }
                    add(b.x-1,b.y+y,x+1);add(b.x+n,b.y+y,n-x)
                    add(b.x+x,b.y-1,y+1);add(b.x+x,b.y+n,n-y)
                    let offset=(y*n+x)*4
                    if weight>0 && sum[3]>0 {
                        for k in 0..<3{dst[offset+k]=UInt8(clamping:Int((sum[k]*Double(dst[offset+3])/sum[3]).rounded()))}
                    }
                }}
            }
        }
    }
    func analyze(_ b:Box,_ strength:Double,_ fill:Bool)throws->Detail{
        var part=Data(capacity:b.w*b.w*4)
        for y in b.y..<(b.y+b.w) {
            let pos=(y*width+b.x)*4
            part.append(pixels[pos..<(pos+b.w*4)])
        }
        let original=try Self.png(Self.image(part,b.w,b.w))
        var fit=[Float](repeating:0,count:5)
        if fill{fillBox(b,&part);fit=[]}
        else{
            let ok=part.withUnsafeMutableBytes{ (ptr:UnsafeMutableRawBufferPointer) in
                restorePhoto(ptr.bindMemory(to:UInt8.self).baseAddress!,Int32(b.w),pattern,&fit,Float(strength))
            }
            if ok==0{return Detail(input:original,output:Data(),fit:[],box:b,time:0)}
        }
        let preview=try Self.png(Self.image(part,b.w,b.w))
        return Detail(input:original,output:preview,fit:fit,box:b,time:0,photoPatch:part)
    }
    func export(_ detail:Detail)throws->Data {
        let b=detail.box
        guard let patch=detail.photoPatch,patch.count==4*b.w*b.w,
              b.x>=0,b.y>=0,b.x+b.w<=width,b.y+b.w<=height else{throw Issue("Recheck the image selection.")}
        var result=pixels
        for y in 0..<b.w{
            let start=((b.y+y)*width+b.x)*4, offset=y*b.w*4
            result.replaceSubrange(start..<(start+4*b.w),with:patch[offset..<(offset+4*b.w)])
        }
        return try Self.png(Self.image(result,width,height))
    }
}
