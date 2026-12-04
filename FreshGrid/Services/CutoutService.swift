import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import UIKit
import Vision

struct VisionCutoutService: CutoutServiceProtocol {
    private let outputDimension: CGFloat = 512
    private let marginRatio: CGFloat = 0.12

    func generateCutoutPNG(from imageData: Data) async -> (data: Data, usedForegroundMask: Bool) {
        let dimension = outputDimension
        let margin = marginRatio
        return await Task.detached(priority: .userInitiated) {
            guard let uiImage = UIImage(data: imageData) else {
                return (imageData, false)
            }
            let normalized = Self.normalizeOrientation(uiImage, maxDimension: 1024)
            guard let cgImage = normalized.cgImage else {
                return (Self.centeredSquarePNG(normalized, dimension: dimension) ?? imageData, false)
            }

            if let maskedCG = Self.performForegroundMask(cgImage: cgImage),
               let croppedPNG = Self.fitOpaqueSubjectToSquarePNG(maskedCG, dimension: dimension, marginRatio: margin) {
                return (croppedPNG, true)
            }

            return (Self.centeredSquarePNG(normalized, dimension: dimension) ?? imageData, false)
        }.value
    }

    private static func performForegroundMask(cgImage: CGImage) -> CGImage? {
        #if targetEnvironment(simulator)
        // Simulator often lacks Neural Engine execution support for instance mask; fallback cleanly
        return nil
        #else
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first,
                  !observation.allInstances.isEmpty else {
                return nil
            }
            let maskBuffer = try observation.generateScaledMaskForImage(
                forInstances: observation.allInstances,
                from: handler
            )
            let inputCI = CIImage(cgImage: cgImage)
            let maskCI = CIImage(cvPixelBuffer: maskBuffer)
            let clearBackground = CIImage(color: .clear).cropped(to: inputCI.extent)

            let blend = CIFilter.blendWithMask()
            blend.inputImage = inputCI
            blend.backgroundImage = clearBackground
            blend.maskImage = maskCI

            guard let output = blend.outputImage else { return nil }
            let context = CIContext(options: [.useSoftwareRenderer: false])
            return context.createCGImage(output, from: inputCI.extent)
        } catch {
            return nil
        }
        #endif
    }

    private static func fitOpaqueSubjectToSquarePNG(
        _ cgImage: CGImage,
        dimension: CGFloat,
        marginRatio: CGFloat
    ) -> Data? {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        var pixelBuffer = [UInt8](repeating: 0, count: height * bytesPerRow)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: &pixelBuffer,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var minX = width
        var minY = height
        var maxX = 0
        var maxY = 0
        var opaqueCount = 0

        for y in 0..<height {
            let rowOffset = y * bytesPerRow
            for x in 0..<width {
                let alpha = pixelBuffer[rowOffset + x * bytesPerPixel + 3]
                if alpha > 24 {
                    opaqueCount += 1
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }

        // Guard against empty or tiny accidental mask
        let totalPixels = width * height
        guard opaqueCount > max(64, totalPixels / 200),
              maxX > minX, maxY > minY else {
            return nil
        }

        let cropRect = CGRect(
            x: minX,
            y: minY,
            width: maxX - minX + 1,
            height: maxY - minY + 1
        )
        guard let cropped = cgImage.cropping(to: cropRect) else { return nil }

        let canvasSize = CGSize(width: dimension, height: dimension)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let usableSide = dimension * (1.0 - marginRatio * 2.0)
        let scale = min(usableSide / cropRect.width, usableSide / cropRect.height)
        let drawSize = CGSize(width: cropRect.width * scale, height: cropRect.height * scale)
        let drawOrigin = CGPoint(
            x: (dimension - drawSize.width) / 2.0,
            y: (dimension - drawSize.height) / 2.0
        )

        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        let finalImage = renderer.image { _ in
            UIImage(cgImage: cropped).draw(in: CGRect(origin: drawOrigin, size: drawSize))
        }
        return finalImage.pngData()
    }

    private static func centeredSquarePNG(_ image: UIImage, dimension: CGFloat) -> Data? {
        let canvasSize = CGSize(width: dimension, height: dimension)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let src = image.size
        guard src.width > 0, src.height > 0 else { return nil }
        let scale = max(dimension / src.width, dimension / src.height)
        let drawSize = CGSize(width: src.width * scale, height: src.height * scale)
        let origin = CGPoint(x: (dimension - drawSize.width) / 2.0, y: (dimension - drawSize.height) / 2.0)

        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }.pngData()
    }

    private static func normalizeOrientation(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > 0 else { return image }
        let scale = longest > maxDimension ? maxDimension / longest : 1.0
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
