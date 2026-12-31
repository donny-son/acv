import MetalKit

final class Renderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let texture: MTLTexture
    let pipeline: MTLRenderPipelineState
    private let buffers: [MTLBuffer]
    private let slots = DispatchSemaphore(value: 2)
    private var slot = 0
    var visible = false

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    vertex float4 triangle(uint i [[vertex_id]]) {
        return float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1);
    }
    fragment float4 display5k(float4 pos [[position]],
                              texture2d<float, access::read> pairs [[texture(0)]],
                              constant float2 &size [[buffer(0)]]) {
        float2 native = float2(5120, 2880);
        float scale = min(size.x / native.x, size.y / native.y);
        float2 pixel = (pos.xy - (size - native * scale) * 0.5) / scale;
        if (any(pixel < 0) || any(pixel >= native)) return float4(0,0,0,1);
        uint2 p = uint2(pixel);
        float4 pair = pairs.read(uint2(p.x / 2, p.y));
        float y = (p.x & 1) ? pair.b : pair.r;
        float u = pair.g - 0.5, v = pair.a - 0.5;
        return float4(y + 1.5748*v, y - 0.187324*u - 0.468124*v, y + 1.8556*u, 1);
    }
    """

    init(device: MTLDevice) throws {
        let layout = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 2560, height: 2880, mipmapped: false)
        layout.storageMode = .private
        layout.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: layout),
              let queue = device.makeCommandQueue() else { throw Failure("Metal unavailable") }
        self.device = device
        self.texture = texture
        self.queue = queue
        buffers = try (0..<2).map { _ in
            guard let buffer = device.makeBuffer(length: Region.screen.bytes, options: .storageModeShared)
            else { throw Failure("Cannot allocate video buffers") }
            return buffer
        }
        let lib = try device.makeLibrary(source: Self.source, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = lib.makeFunction(name: "triangle")
        desc.fragmentFunction = lib.makeFunction(name: "display5k")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor: desc)
        super.init()
    }

    // One serial reader, one ordered Metal queue for uploads and presentation.
    // Keep every delta even when AppKit coalesces multiple redraws.
    func upload(_ stream: inout VideoStream) throws {
        slots.wait()
        let buffer = buffers[slot]
        do {
            let regions = try stream.next(into: .init(start: buffer.contents(), count: buffer.length))
            guard let command = queue.makeCommandBuffer(), let blit = command.makeBlitCommandEncoder()
            else { throw Failure("Cannot upload video") }
            var offset = 0
            for r in regions {
                blit.copy(from: buffer, sourceOffset: offset, sourceBytesPerRow: r.width * 2,
                          sourceBytesPerImage: 0, sourceSize: .init(width: r.width/2, height: r.height, depth: 1),
                          to: texture, destinationSlice: 0, destinationLevel: 0,
                          destinationOrigin: .init(x: r.x/2, y: r.y, z: 0))
                offset += r.bytes
            }
            blit.endEncoding()
            command.addCompletedHandler { [slots] _ in slots.signal() }
            command.commit()
            slot = 1 - slot
        } catch {
            slots.signal()
            throw error
        }
    }

    func render(_ pass: MTLRenderPassDescriptor, drawable: CAMetalDrawable? = nil) -> MTLCommandBuffer? {
        guard let target = pass.colorAttachments[0].texture,
              let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var size = SIMD2<Float>(Float(target.width), Float(target.height))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentBytes(&size, length: MemoryLayout.size(ofValue: size), index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        if let drawable { command.present(drawable) }
        command.commit()
        return command
    }

    func draw(in view: MTKView) {
        guard visible, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
        _ = render(pass, drawable: drawable)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        view.needsDisplay = true
    }
}
