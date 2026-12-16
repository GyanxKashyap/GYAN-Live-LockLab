import AVFoundation
import CoreGraphics
import Foundation

// A seamless eight-second loop. Each ribbon follows two slowly drifting sine waves.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let width = 1280, height = 720, count = 192
let writer = try AVAssetWriter(outputURL: out, fileType: .mov)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 4_000_000]
])
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
    sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                  kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
writer.add(input)
guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
writer.startSession(atSourceTime: .zero)
let space = CGColorSpaceCreateDeviceRGB()
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red:r/255, green:g/255, blue:b/255, alpha:a)
}
let sky = CGGradient(colorsSpace: space, colors: [rgb(9,14,38),rgb(38,25,91),rgb(12,19,47)] as CFArray,locations:nil)!
for i in 0..<count {
    while !input.isReadyForMoreMediaData {
        if writer.status == .failed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        Thread.sleep(forTimeInterval: 0.003)
    }
    try autoreleasepool {
        var buf: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil,pool,&buf) == 0,
              let buf else { throw CocoaError(.fileWriteUnknown) }
        CVPixelBufferLockBaseAddress(buf, [])
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: width,height: height,bitsPerComponent:8,
            bytesPerRow:CVPixelBufferGetBytesPerRow(buf),space:space,
            bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        ctx.drawLinearGradient(sky,start:.zero,end:CGPoint(x:0,y:height),options:[])
        let t = 2 * Double.pi * Double(i) / Double(count)
        for j in 0..<175 {
            let x = Double(j*179 % width), y = Double(j*j*31 % 680)+40
            let r = Double(j%3)*0.4+0.55
            ctx.setFillColor(rgb(240,245,255,0.47+0.31*sin(t+Double(j))))
            ctx.fillEllipse(in:CGRect(x:x,y:y,width:r,height:r))
        }
        for band in 0..<3 {
            let b = Double(band)
            for line in 0..<96 {
                let d = Double(line)/95
                ctx.beginPath()
                for x in stride(from:0,through:width,by:8) {
                    let u = Double(x)/Double(width)
                    let y = 285 - 68*b + 90*sin(u*6 + 1.4*b + t) + 44*cos(10*u - t + 0.6*b)
                    let pt = CGPoint(x:Double(x),y:y + d*(160+95*cos(u*7+t+b)))
                    if x == 0 { ctx.move(to:pt) } else { ctx.addLine(to:pt) }
                }
                let a = (1-d)*(1-d)*0.32 + (line == 0 ? 0.55 : 0)
                ctx.setStrokeColor([rgb(67,218,255,a),rgb(175,120,255,a),rgb(255,111,160,a)][band])
                ctx.setLineWidth(3)
                ctx.strokePath()
            }
        }
        CVPixelBufferUnlockBaseAddress(buf, [])
        guard adaptor.append(buf,withPresentationTime: CMTime(value:Int64(i),timescale:24)) else {
            throw writer.error ?? CocoaError(.fileWriteUnknown)
        }
    }
}
input.markAsFinished()
let done = DispatchSemaphore(value:0)
writer.finishWriting { done.signal() }
done.wait()
guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
