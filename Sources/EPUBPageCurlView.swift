#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Metal
import MetalKit
import QuartzCore

final class EPUBPageCurlView: MTKView, MTKViewDelegate {
    private struct Uniforms {
        var progress: Float
        var aspect: Float
        var radius: Float
        var angle: Float
        var isSpread: Float
        var isDark: Float
        var pad0: Float
        var pad1: Float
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

    private var animTimer: Timer?
    private var animStartTime: CFTimeInterval = 0
    private var animDuration: CFTimeInterval = 0.52
    private var animFrom: Float = 0
    private var animTo: Float = 1
    private var animStartAngle: Float = -0.10
    private var animCompletion: (() -> Void)?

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
        float pad0;
        float pad1;
    };

    struct VSOut {
        float4 position [[position]];
        float2 uv;
    };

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
        float aspect = max(0.5, u.aspect);
        float spread = u.isSpread > 0.5 ? 1.0 : 0.0;
        float spineX = spread * 0.5 * aspect;
        float darkScale = u.isDark > 0.5 ? 1.55 : 1.0;

        if (t <= 0.0005) {
            return frontTex.sample(samp, in.uv);
        }
        if (t >= 0.9995) {
            return backTex.sample(samp, in.uv);
        }

        float2 P = float2(in.uv.x * aspect, in.uv.y);
        float edgeFade = sin(t * PI);
        float R = u.radius * (0.68 + 0.36 * edgeFade);
        float flatten = 1.0 - smoothstep(0.62, 0.98, t);
        float theta = u.angle * flatten * smoothstep(0.0, 0.14, t);
        float2 N = float2(cos(theta), sin(theta));

        float startCx = aspect + R * 0.18;
        float endCx = spread > 0.5 ? (spineX - 0.5 * PI * R) : (-0.5 * PI * R - R * 0.65);
        float cx = mix(startCx, endCx, t);
        float2 C = float2(cx, 0.5);

        float d = dot(P - C, N);
        float lift = smoothstep(0.0, 0.10, t) * smoothstep(1.0, 0.90, t);

        float3 baseCol;
        if (spread > 0.5) {
            if (P.x < spineX) {
                baseCol = frontTex.sample(samp, in.uv).rgb;
            } else {
                baseCol = backTex.sample(samp, in.uv).rgb;
            }
        } else {
            baseCol = backTex.sample(samp, in.uv).rgb;
        }

        if (spread > 0.5) {
            float spineDist = abs(P.x - spineX);
            float spineAO = exp(-spineDist / 0.022) * 0.055 * darkScale * lift;
            baseCol *= (1.0 - spineAO);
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
                float3 ghostCol = frontTex.sample(samp, uvFrontGhost).rgb;
                float3 col;
                if (spread > 0.5) {
                    float2 uvBack = float2(clamp(1.0 - Qback.x / aspect, 0.0, 0.5), clamp(Qback.y, 0.0, 1.0));
                    float3 backCol = backTex.sample(samp, uvBack).rgb;
                    col = mix(backCol, ghostCol, 0.055);
                } else {
                    float3 paperBack = frontTex.sample(samp, float2(0.015, 0.015)).rgb;
                    col = mix(paperBack, ghostCol, 0.14);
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
                float3 col = frontTex.sample(samp, uvFront).rgb;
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
            float3 ghostCol = frontTex.sample(samp, uvFrontGhost).rgb;
            float3 col;
            if (spread > 0.5) {
                float2 uvBack = float2(clamp(1.0 - Qflat.x / aspect, 0.0, 0.5), clamp(Qflat.y, 0.0, 1.0));
                float3 backCol = backTex.sample(samp, uvBack).rgb;
                col = mix(backCol, ghostCol, 0.045 * lift);
            } else {
                float3 paperBack = frontTex.sample(samp, float2(0.015, 0.015)).rgb;
                col = mix(paperBack, ghostCol, 0.14);
            }

            float nearRoll = exp(d / (R * 1.5)) * 0.095 * darkScale * lift;
            float spineGrad = spread > 0.5 ? (exp(-abs(P.x - spineX) / 0.03) * 0.06 * darkScale * lift) : 0.0;
            col *= (1.0 - nearRoll - spineGrad);
            return float4(clamp(col, 0.0, 1.0), 1.0);
        }

        if (P.x >= spineX) {
            float3 col = frontTex.sample(samp, in.uv).rgb;
            float rollShadow = exp(d / (R * 1.8)) * 0.14 * darkScale * lift;
            float spineGrad = spread > 0.5 ? (exp(-abs(P.x - spineX) / 0.025) * 0.05 * darkScale * lift) : 0.0;
            return float4(col * (1.0 - rollShadow - spineGrad), 1.0);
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
        self.clearColor = MTLClearColor(red:0,green:0,blue:0,alpha:0)
        self.colorPixelFormat = .bgra8Unorm
        #if os(macOS)
        self.layer?.isOpaque = false
        #else
        self.isOpaque = false
        self.backgroundColor = .clear
        self.isUserInteractionEnabled = false
        #endif
        self.isHidden = true
        setupPipeline()
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    #if os(macOS)
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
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

    func makeTexture(from image: PlatformBookImage) -> MTLTexture? {
        guard let dev = device else { return nil }
        #if os(macOS)
        var rect = NSRect(origin:.zero,size:image.size)
        guard let cg = image.cgImage(forProposedRect:&rect,context:nil,hints:nil) else { return nil }
        #else
        guard let cg = image.cgImage else { return nil }
        #endif
        let width = cg.width
        let height = cg.height
        guard width > 0, height > 0 else { return nil }
        let bytesPerRow = width * 4
        var raw = [UInt8](repeating:0,count:bytesPerRow * height)
        let cs = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(data:&raw,width:width,height:height,bitsPerComponent:8,bytesPerRow:bytesPerRow,space:cs,bitmapInfo:bitmapInfo) else { return nil }
        ctx.draw(cg,in:CGRect(x:0,y:0,width:width,height:height))
        let texDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:width,height:height,mipmapped:false)
        texDesc.usage = .shaderRead
        guard let tex = dev.makeTexture(descriptor:texDesc) else { return nil }
        tex.replace(region:MTLRegionMake2D(0,0,width,height),mipmapLevel:0,withBytes:raw,bytesPerRow:bytesPerRow)
        return tex
    }

    func prepare(front: MTLTexture, back: MTLTexture, initialProgress: Float, angle: Float, isSpread: Bool, isDark: Bool) {
        stopAnimation()
        self.frontTexture = front
        self.backTexture = back
        self.progress = max(0,min(1,initialProgress))
        self.curlAngle = angle
        self.isSpread = isSpread
        self.isDark = isDark
        self.isHidden = false
        triggerRedraw()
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
        animStartTime = CACurrentMediaTime()
        animDuration = max(0.14,duration)
        animFrom = progress
        animTo = max(0,min(1,target))
        animStartAngle = curlAngle
        animCompletion = completion
        let timer = Timer(timeInterval:1.0 / 120.0,repeats:true) { [weak self] _ in
            self?.tickAnimation()
        }
        RunLoop.main.add(timer,forMode:.common)
        animTimer = timer
    }

    func stopAnimation() {
        animTimer?.invalidate()
        animTimer = nil
        animCompletion = nil
    }

    func hideAndRelease() {
        stopAnimation()
        isHidden = true
        frontTexture = nil
        backTexture = nil
    }

    private func tickAnimation() {
        let elapsed = CACurrentMediaTime() - animStartTime
        let raw = Float(min(1.0,max(0.0,elapsed / animDuration)))
        let eased: Float = raw < 0.5
            ? 4.0 * raw * raw * raw
            : 1.0 - pow(-2.0 * raw + 2.0, 3.0) / 2.0
        progress = animFrom + (animTo - animFrom) * eased
        curlAngle = animStartAngle * (1.0 - eased * 0.35)
        triggerRedraw()
        if raw >= 1.0 {
            let done = animCompletion
            stopAnimation()
            done?()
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
        var uniforms = Uniforms(
            progress:progress,
            aspect:w / h,
            radius:0.108,
            angle:curlAngle,
            isSpread:isSpread ? 1.0 : 0.0,
            isDark:isDark ? 1.0 : 0.0,
            pad0:0,
            pad1:0
        )
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&uniforms,length:MemoryLayout<Uniforms>.stride,index:0)
        enc.setFragmentTexture(frontTexture,index:0)
        enc.setFragmentTexture(backTexture,index:1)
        enc.setFragmentSamplerState(sampler,index:0)
        enc.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}
