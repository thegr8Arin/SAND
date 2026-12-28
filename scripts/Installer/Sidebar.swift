import AppKit

// Installer places this point-sized canvas at the lower left of its window.
// Keep the step list and the native footer clear at either display scale.
let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let output = URL(fileURLWithPath: CommandLine.arguments[1])
let mascot = NSImage(contentsOf: folder.appendingPathComponent("Parcel.png"))!
let size = NSSize(width: 172, height: 202)
let scale = 2
let bitmap = NSBitmapImageRep(
  bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
  pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
bitmap.size = size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSGraphicsContext.current?.imageInterpolation = .high
NSColor.clear.setFill()
NSRect(origin: .zero, size: size).fill(using: .copy)
mascot.draw(in: NSRect(x: 13, y: 52, width: 146, height: 143))
NSGraphicsContext.restoreGraphicsState()
try bitmap.tiffRepresentation(using: .lzw, factor: 1)!.write(to: output)
