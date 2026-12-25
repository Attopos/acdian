#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Metal
import MetalKit
import QuartzCore

#if os(iOS)
private final class WeakDisplayLinkProxy: NSObject {
    private weak var target: EPUBPageCurlView?
    init(_ target: EPUBPageCurlView) {
        self.target = target
    }
    @objc func step() {
        target?.handleDisplayLink()
    }
}
#endif

final class EPUBPageCurlView: MTKView, MTKViewDelegate {
    private struct Uniforms {
        var progress: Float
        var aspect: Float
        var radius: Float
        var angle: Float
        var isSpread: Float
        var isDark: Float
        var paperR: Float
        var paperG: Float
        var paperB: Float
        var pad0: Float
        var pad1: Float
        var pad2: Float
    }

    private var commandQueue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var frontTexture: MTLTexture?
    private var backTexture: MTLTexture?
    private var sampler: MTLSamplerState?

    private var progress: Float = 0
    private var curlAngle: Float = -0.10
    private var isSpread: Bool = true
    private var isDark: Bool = false
    private var paperColor: SIMD3<Float> = SIMD3<Float>(1, 1, 1)

    #if os(iOS)
    private var displayLink: CADisplayLink?
    #else
    private var animTimer: Timer?
    #endif
    private var animStartTime: CFTimeInterval = 0
    private var animDuration: CFTimeInterval = 0.30
    private var animFrom: Float = 0
    private var animTo: Float = 1
    private var animStartAngle: Float = -0.10
    private var animCompletion: (() -> Void)?
    private var animToken: UInt64 = 0
    private var isReleasing = false
    private let textureLock = NSLock()

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float progress;
        float aspect;
        float radius;
        float angle;
        float isSpread;
        float isDark;
        float paperR;
        float paperG;
        float paperB;
        float pad0;
        float pad1;
        float pad2;
    };

    struct VSOut {
        float4 position [[position]];
        float2 uv;
    };

    inline float3 compositePaper(float4 s, float3 paper) {
        return clamp(s.rgb + paper * (1.0 - s.a), 0.0, 1.0);
    }

    vertex VSOut curl_vertex(uint vid [[vertex_id]]) {
        float2 pos[4] = {
            float2(-1.0, -1.0),
            float2( 1.0, -1.0),
            float2(-1.0,  1.0),
            float2( 1.0,  1.0)
        };
        float2 uv[4] = {
            float2(0.0, 1.0),
            float2(1.0, 1.0),
            float2(0.0, 0.0),
            float2(1.0, 0.0)
        };
        VSOut out;
        out.position = float4(pos[vid], 0.0, 1.0);
        out.uv = uv[vid];
        return out;
    }

    fragment float4 curl_fragment(
        VSOut in [[stage_in]],
        constant Uniforms &u [[buffer(0)]],
        texture2d<float> frontTex [[texture(0)]],
        texture2d<float> backTex [[texture(1)]],
        sampler samp [[sampler(0)]]
    ) {
        constexpr float PI = 3.14159265359;
        float t = clamp(u.progress, 0.0, 1.0);
        float aspect = max(0.25, u.aspect);
        float spread = u.isSpread > 0.5 ? 1.0 : 0.0;
        float spineX = spread * 0.5 * aspect;
        float darkScale = u.isDark > 0.5 ? 1.55 : 1.0;
        float3 paper = float3(u.paperR, u.paperG, u.paperB);

        if (t <= 0.0005) {
            return float4(compositePaper(frontTex.sample(samp, in.uv), paper), 1.0);
        }
        if (t >= 0.9995) {
            return float4(compositePaper(backTex.sample(samp, in.uv), paper), 1.0);
        }

        float2 P = float2(in.uv.x * aspect, in.uv.y);
        float edgeFade = sin(t * PI);
        float R = u.radius * (0.72 + 0.32 * edgeFade);
        float flatten = 1.0 - smoothstep(0.58, 0.96, t);
        float theta = u.angle * flatten * smoothstep(0.0, 0.10, t);
        float2 N = float2(cos(theta), sin(theta));

        float startCx = aspect + R * 0.08;
        float endCx = spread > 0.5 ? (spineX - 0.5 * PI * R) : (-0.5 * PI * R * 0.72);
        float cx = mix(startCx, endCx, t);
        float2 C = float2(cx, 0.5);

        float d = dot(P - C, N);
        float lift = smoothstep(0.0, 0.10, t) * smoothstep(1.0, 0.90, t);

        float3 baseCol;
        if (spread > 0.5) {
            if (P.x < spineX) {
                baseCol = compositePaper(frontTex.sample(samp, in.uv), paper);
            } else {
                baseCol = compositePaper(backTex.sample(samp, in.uv), paper);
            }
        } else {
            baseCol = compositePaper(backTex.sample(samp, in.uv), paper);
        }

        if (d > R) {
            float distOut = d - R;
            float castShadow = exp(-distOut / (R * 1.45)) * 0.24 * darkScale * lift;
            float ambientDrop = exp(-distOut / (R * 4.2)) * 0.06 * darkScale * lift;
            return float4(baseCol * (1.0 - castShadow - ambientDrop), 1.0);
        }

        if (d >= 0.0) {
            float sinA = clamp(d / max(0.0001, R), 0.0, 1.0);
            float alpha = asin(sinA);
            float cosA = cos(alpha);

            float2 Qback = P + N * (R * (PI - alpha) - d);
            bool backIn = (Qback.x >= spineX && Qback.x <= aspect && Qback.y >= 0.0 && Qback.y <= 1.0);

            if (backIn) {
                float2 uvFrontGhost = float2(clamp(Qback.x / aspect, 0.0, 1.0), clamp(Qback.y, 0.0, 1.0));
                float3 ghostCol = compositePaper(frontTex.sample(samp, uvFrontGhost), paper);
                float3 col;
                if (spread > 0.5) {
                    float2 uvBack = float2(clamp(1.0 - Qback.x / aspect, 0.0, 0.5), clamp(Qback.y, 0.0, 1.0));
                    float3 backCol = compositePaper(backTex.sample(samp, uvBack), paper);
                    col = mix(backCol, ghostCol, 0.055);
                } else {
                    col = mix(paper, ghostCol, 0.14);
                }

                float crestSpec = pow(max(0.0, sinA), 2.4) * (u.isDark > 0.5 ? 0.09 : 0.14);
                float curlShade = (1.0 - cosA) * 0.16 * darkScale;
                float rimDark = pow(sinA, 5.0) * 0.12 * darkScale;
                col = col * (1.0 - curlShade - rimDark) + float3(crestSpec);
                return float4(clamp(col, 0.0, 1.0), 1.0);
            }

            float2 Qfront = P + N * (R * alpha - d);
            bool frontIn = (Qfront.x >= spineX && Qfront.x <= aspect && Qfront.y >= 0.0 && Qfront.y <= 1.0);
            if (frontIn) {
                float2 uvFront = float2(clamp(Qfront.x / aspect, 0.0, 1.0), clamp(Qfront.y, 0.0, 1.0));
                float3 col = compositePaper(frontTex.sample(samp, uvFront), paper);
                float foldDark = pow(sinA, 1.8) * 0.22 * darkScale;
                float gentleHi = sin(alpha * 2.0) * (u.isDark > 0.5 ? 0.025 : 0.05);
                col = col * (1.0 - foldDark) + float3(gentleHi);
                return float4(clamp(col, 0.0, 1.0), 1.0);
            }

            float castShadow = exp(-d / (R * 1.2)) * 0.22 * darkScale * lift;
            return float4(baseCol * (1.0 - castShadow), 1.0);
        }

        float2 Qflat = P + N * (PI * R - 2.0 * d);
        bool flatBackIn = (Qflat.x >= spineX && Qflat.x <= aspect && Qflat.y >= 0.0 && Qflat.y <= 1.0);
        if (flatBackIn) {
            float2 uvFrontGhost = float2(clamp(Qflat.x / aspect, 0.0, 1.0), clamp(Qflat.y, 0.0, 1.0));
            float3 ghostCol = compositePaper(frontTex.sample(samp, uvFrontGhost), paper);
            float3 col;
            if (spread > 0.5) {
                float2 uvBack = float2(clamp(1.0 - Qflat.x / aspect, 0.0, 0.5), clamp(Qflat.y, 0.0, 1.0));
                float3 backCol = compositePaper(backTex.sample(samp, uvBack), paper);
                col = mix(backCol, ghostCol, 0.045 * lift);
            } else {
                col = mix(paper, ghostCol, 0.14);
            }

            float nearRoll = exp(d / (R * 1.5)) * 0.095 * darkScale * lift * smoothstep(0.0, R * 0.28, -d);
            col *= (1.0 - nearRoll);
            return float4(clamp(col, 0.0, 1.0), 1.0);
        }

        if (P.x >= spineX) {
            float3 col = compositePaper(frontTex.sample(samp, in.uv), paper);
            float rollShadow = exp(d / (R * 1.8)) * 0.14 * darkScale * lift;
            return float4(col * (1.0 - rollShadow), 1.0);
        }

        float distPast = max(0.0, Qflat.x - aspect);
        float leftShadow = exp(-distPast / (R * 1.15)) * 0.16 * darkScale * lift;
        return float4(baseCol * (1.0 - leftShadow), 1.0);
    }
    """

    init(frame: CGRect) {
        let dev = MTLCreateSystemDefaultDevice()
        super.init(frame:frame,device:dev)
        self.delegate = self
        self.isPaused = true
        self.enableSetNeedsDisplay = true
        self.preferredFramesPerSecond = 120
        self.clearColor = MTLClearColor(red:1,green:1,blue:1,alpha:1)
        self.colorPixelFormat = .bgra8Unorm
        #if os(macOS)
        self.layer?.isOpaque = false
        #else
        if let metalLayer = self.layer as? CAMetalLayer {
            metalLayer.colorspace = CGColorSpace(name:CGColorSpace.displayP3)
            metalLayer.presentsWithTransaction = true
        }
        self.isOpaque = true
        self.isUserInteractionEnabled = false
        #endif
        self.isHidden = true
        setupPipeline()
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    deinit {
        stopAnimation()
    }

    #if os(macOS)
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow:newWindow)
        if newWindow == nil {
            stopAnimation()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    #else
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow:newWindow)
        if newWindow == nil {
            stopAnimation()
        }
    }
    #endif

    private func triggerRedraw() {
        #if os(macOS)
        setNeedsDisplay(bounds)
        #else
        setNeedsDisplay()
        #endif
    }

    private func setupPipeline() {
        guard let dev = device else { return }
        commandQueue = dev.makeCommandQueue()
        guard let lib = try? dev.makeLibrary(source:Self.shaderSource,options:nil),
              let vs = lib.makeFunction(name:"curl_vertex"),
              let fs = lib.makeFunction(name:"curl_fragment") else { return }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vs
        desc.fragmentFunction = fs
        desc.colorAttachments[0].pixelFormat = colorPixelFormat
        pipeline = try? dev.makeRenderPipelineState(descriptor:desc)

        let sDesc = MTLSamplerDescriptor()
        sDesc.minFilter = .linear
        sDesc.magFilter = .linear
        sDesc.sAddressMode = .clampToEdge
        sDesc.tAddressMode = .clampToEdge
        sampler = dev.makeSamplerState(descriptor:sDesc)
    }

    var isReady: Bool { pipeline != nil && commandQueue != nil }

    func makePaperTexture(color: SIMD3<Float>) -> MTLTexture? {
        guard let dev = device else { return nil }
        let size = 128
        let coarseSize = 32
        var seed: UInt32 = 0x5A17C3E9
        func nextUnit() -> Float {
            seed ^= seed << 13
            seed ^= seed >> 17
            seed ^= seed << 5
            return Float(seed & 0xFFFF) / 32767.5 - 1.0
        }

        var coarse = [Float](repeating:0,count:coarseSize * coarseSize)
        for i in 0..<coarse.count {
            coarse[i] = nextUnit()
        }

        var rowRaw = [Float](repeating:0,count:size)
        for y in 0..<size {
            rowRaw[y] = nextUnit()
        }
        var rowBias = [Float](repeating:0,count:size)
        for y in 0..<size {
            let prev = rowRaw[(y + size - 1) % size]
            let curr = rowRaw[y]
            let next = rowRaw[(y + 1) % size]
            rowBias[y] = (prev + curr * 2.0 + next) * 0.25
        }

        let baseR = max(0,min(1,color.x))
        let baseG = max(0,min(1,color.y))
        let baseB = max(0,min(1,color.z))
        let minCh = min(baseR,min(baseG,baseB))
        let maxCh = max(baseR,max(baseG,baseB))
        let headroom = min(minCh,1.0 - maxCh)
        let amp: Float = min(0.024,max(0.006,headroom))

        var pixels = [UInt8](repeating:255,count:size * size * 4)
        let scale = Float(coarseSize) / Float(size)
        for y in 0..<size {
            let fy = Float(y) * scale
            let iy = Int(fy)
            let y0 = iy % coarseSize
            let y1 = (y0 + 1) % coarseSize
            let ty = fy - Float(iy)
            let sy = ty * ty * (3.0 - 2.0 * ty)
            let strand = rowBias[y]
            let rowOffset = y * size * 4
            for x in 0..<size {
                let fx = Float(x) * scale
                let ix = Int(fx)
                let x0 = ix % coarseSize
                let x1 = (x0 + 1) % coarseSize
                let tx = fx - Float(ix)
                let sx = tx * tx * (3.0 - 2.0 * tx)

                let c00 = coarse[y0 * coarseSize + x0]
                let c10 = coarse[y0 * coarseSize + x1]
                let c01 = coarse[y1 * coarseSize + x0]
                let c11 = coarse[y1 * coarseSize + x1]
                let top = c00 + (c10 - c00) * sx
                let bot = c01 + (c11 - c01) * sx
                let smoothNoise = top + (bot - top) * sy
                let fine = nextUnit()
                let grain = smoothNoise * 0.45 + fine * 0.40 + strand * 0.15
                let delta = grain * amp

                let r = UInt8(max(0,min(255,Int(((baseR + delta) * 255.0).rounded()))))
                let g = UInt8(max(0,min(255,Int(((baseG + delta) * 255.0).rounded()))))
                let b = UInt8(max(0,min(255,Int(((baseB + delta) * 255.0).rounded()))))
                let idx = rowOffset + x * 4
                pixels[idx] = b
                pixels[idx + 1] = g
                pixels[idx + 2] = r
                pixels[idx + 3] = 255
            }
        }

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:size,height:size,mipmapped:false)
        desc.usage = .shaderRead
        textureLock.lock()
        let tex = dev.makeTexture(descriptor:desc)
        textureLock.unlock()
        guard let tex else { return nil }
        tex.replace(region:MTLRegionMake2D(0,0,size,size),mipmapLevel:0,withBytes:pixels,bytesPerRow:size * 4)
        return tex
    }

    func makeTexture(from image: PlatformBookImage) -> MTLTexture? {
        guard let dev = device else { return nil }
        #if os(macOS)
        var rect = NSRect(origin:.zero,size:image.size)
        guard let cg = image.cgImage(forProposedRect:&rect,context:nil,hints:nil) else { return nil }
        let cs = CGColorSpace(name:CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        #else
        guard let cg = image.cgImage else { return nil }
        let cs = CGColorSpace(name:CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        #endif
        let width = cg.width
        let height = cg.height
        guard width > 0, height > 0 else { return nil }
        let bytesPerRow = width * 4
        var raw = [UInt8](repeating:0,count:bytesPerRow * height)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(data:&raw,width:width,height:height,bitsPerComponent:8,bytesPerRow:bytesPerRow,space:cs,bitmapInfo:bitmapInfo) else { return nil }
        ctx.draw(cg,in:CGRect(x:0,y:0,width:width,height:height))
        let texDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:width,height:height,mipmapped:false)
        texDesc.usage = .shaderRead
        textureLock.lock()
        let tex = dev.makeTexture(descriptor:texDesc)
        textureLock.unlock()
        guard let tex else { return nil }
        tex.replace(region:MTLRegionMake2D(0,0,width,height),mipmapLevel:0,withBytes:raw,bytesPerRow:bytesPerRow)
        return tex
    }

    func prepare(front: MTLTexture, back: MTLTexture, initialProgress: Float, angle: Float, isSpread: Bool, isDark: Bool, paperColor: SIMD3<Float> = SIMD3<Float>(1, 1, 1)) {
        stopAnimation()
        self.frontTexture = front
        self.backTexture = back
        self.progress = max(0,min(1,initialProgress))
        self.curlAngle = angle
        self.isSpread = isSpread
        self.isDark = isDark
        self.paperColor = paperColor
        self.clearColor = MTLClearColor(red:Double(paperColor.x),green:Double(paperColor.y),blue:Double(paperColor.z),alpha:1.0)
        self.isHidden = false
        #if os(iOS)
        draw()
        #else
        triggerRedraw()
        #endif
    }

    func setBackTexture(_ tex: MTLTexture) {
        self.backTexture = tex
        #if os(iOS)
        if !isHidden { draw() }
        #else
        triggerRedraw()
        #endif
    }

    func updateInteractive(progress: Float, angle: Float) {
        stopAnimation()
        self.progress = max(0,min(1,progress))
        self.curlAngle = angle
        self.isHidden = false
        triggerRedraw()
    }

    func animate(to target: Float, duration: CFTimeInterval, completion: @escaping () -> Void) {
        stopAnimation()
        animToken &+= 1
        let token = animToken
        animStartTime = CACurrentMediaTime()
        animDuration = max(0.12,duration)
        animFrom = progress
        animTo = max(0,min(1,target))
        animStartAngle = curlAngle
        animCompletion = completion
        #if os(iOS)
        let proxy = WeakDisplayLinkProxy(self)
        let link = CADisplayLink(target:proxy,selector:#selector(WeakDisplayLinkProxy.step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum:80,maximum:120,preferred:120)
        link.add(to:.main,forMode:.common)
        displayLink = link
        #else
        let timer = Timer(timeInterval:1.0 / 120.0,repeats:true) { [weak self] _ in
            guard let self, self.animToken == token else { return }
            self.tickAnimation(expectedToken:token)
        }
        RunLoop.main.add(timer,forMode:.common)
        animTimer = timer
        #endif
    }

    #if os(iOS)
    fileprivate func handleDisplayLink() {
        tickAnimation(expectedToken:animToken)
    }
    #endif

    func stopAnimation() {
        animToken &+= 1
        #if os(iOS)
        displayLink?.invalidate()
        displayLink = nil
        #else
        animTimer?.invalidate()
        animTimer = nil
        #endif
        animCompletion = nil
    }

    func hideAndRelease() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.hideAndRelease()
            }
            return
        }
        if isReleasing { return }
        isReleasing = true
        defer { isReleasing = false }
        stopAnimation()
        isHidden = true
        frontTexture = nil
        backTexture = nil
        progress = 0
    }

    private func tickAnimation(expectedToken: UInt64) {
        guard animToken == expectedToken else { return }
        let elapsed = CACurrentMediaTime() - animStartTime
        let raw = Float(min(1.0,max(0.0,elapsed / animDuration)))
        let eased: Float = 1.0 - pow(1.0 - raw, 3.0)
        progress = raw >= 1.0 ? animTo : (animFrom + (animTo - animFrom) * eased)
        curlAngle = animStartAngle * (1.0 - eased * 0.45)
        #if os(iOS)
        draw()
        #else
        triggerRedraw()
        #endif
        if raw >= 1.0 {
            let done = animCompletion
            stopAnimation()
            if let done {
                DispatchQueue.main.async {
                    done()
                }
            }
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard !isHidden,
              let pipeline,
              let commandQueue,
              let frontTexture,
              let backTexture,
              let sampler,
              let rpd = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let cmd = commandQueue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor:rpd) else { return }

        let w = max(1.0, Float(bounds.width))
        let h = max(1.0, Float(bounds.height))
        let aspect = w / h
        let radius: Float = isSpread ? 0.105 : min(0.088, aspect * 0.155)
        var uniforms = Uniforms(
            progress:progress,
            aspect:aspect,
            radius:radius,
            angle:curlAngle,
            isSpread:isSpread ? 1.0 : 0.0,
            isDark:isDark ? 1.0 : 0.0,
            paperR:paperColor.x,
            paperG:paperColor.y,
            paperB:paperColor.z,
            pad0:0,
            pad1:0,
            pad2:0
        )
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&uniforms,length:MemoryLayout<Uniforms>.stride,index:0)
        enc.setFragmentTexture(frontTexture,index:0)
        enc.setFragmentTexture(backTexture,index:1)
        enc.setFragmentSamplerState(sampler,index:0)
        enc.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4)
        enc.endEncoding()
        #if os(iOS)
        if (layer as? CAMetalLayer)?.presentsWithTransaction == true {
            cmd.commit()
            cmd.waitUntilScheduled()
            drawable.present()
        } else {
            cmd.present(drawable)
            cmd.commit()
        }
        #else
        cmd.present(drawable)
        cmd.commit()
        #endif
    }
}
