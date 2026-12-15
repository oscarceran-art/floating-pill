import MetalKit
import SwiftUI

// A fixed time also makes the exact same GPU shader available to offscreen previews.
private struct SampleTimeKey: EnvironmentKey {
    static let defaultValue: Float? = nil
}

extension EnvironmentValues {
    var metalSampleTime: Float? {
        get { self[SampleTimeKey.self] }
        set { self[SampleTimeKey.self] = newValue }
    }
}

struct LiquidMetal: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.metalSampleTime) private var sampleTime

    var body: some View {
        Group {
            if let engine = MetalEngine.shared {
                if let sampleTime {
                    GeometryReader { proxy in
                        if let image = engine.snapshot(size: proxy.size, time: sampleTime) {
                            Image(decorative: image, scale: 2).resizable()
                        }
                    }
                } else {
                    MetalView(engine: engine, paused: reduceMotion)
                }
            } else {
                // Keep reflections moving on machines where Metal is unavailable.
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || sampleTime != nil)) { clock in
                    let time = sampleTime.map(Double.init) ?? (reduceMotion ? 0 : clock.date.timeIntervalSinceReferenceDate)
                    let center = UnitPoint(x: 0.65 + sin(time * 0.6) * 0.26, y: 0.4 + cos(time * 0.5) * 0.3)
                    AngularGradient(colors: [.black, .gray, .white, .gray, .black, .gray, .white, .black],
                                    center: center, angle: .radians(time * 0.28))
                        .blur(radius: 5).clipped()
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct MetalView: NSViewRepresentable {
    let engine: MetalEngine
    let paused: Bool

    func makeCoordinator() -> Renderer { Renderer(engine) }

    func makeNSView(context: Context) -> Surface {
        let view = Surface(frame: .zero, device: engine.device)
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 60
        view.delegate = context.coordinator
        view.motionDisabled = paused
        return view
    }

    func updateNSView(_ view: Surface, context: Context) {
        view.motionDisabled = paused
    }

    static func dismantleNSView(_ view: Surface, coordinator: Renderer) {
        view.isPaused = true
        view.delegate = nil
    }

    final class Surface: MTKView {
        var motionDisabled = false { didSet { if oldValue != motionDisabled { updatePlayback() } } }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(updatePlayback),
                    name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
            updatePlayback()
        }

        @objc func updatePlayback() {
            let visible = window?.occlusionState.contains(.visible) == true
            isPaused = !visible || motionDisabled
            enableSetNeedsDisplay = motionDisabled
            if motionDisabled && visible { needsDisplay = true }
        }
    }

    final class Renderer: NSObject, MTKViewDelegate {
        let engine: MetalEngine
        init(_ engine: MetalEngine) {
            self.engine = engine
        }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        func draw(in view: MTKView) {
            guard let drawable = view.currentDrawable else { return }
            let time = Float(CACurrentMediaTime() - engine.epoch)
            guard let buffer = engine.render(into: drawable.texture, time: time) else { return }
            buffer.present(drawable)
            buffer.commit()
        }
    }
}

/// One shared library, pipeline, queue and clock for every visible metal surface.
final class MetalEngine {
    static let shared = MetalEngine()
    let epoch = CACurrentMediaTime()
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        do {
            let library = try device.makeLibrary(source: Self.source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "vs_main")
            descriptor.fragmentFunction = library.makeFunction(name: "fs_main")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            NSLog("Liquid metal unavailable: %@", error.localizedDescription)
            return nil
        }
    }

    func render(into target: MTLTexture, time: Float) -> MTLCommandBuffer? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        let width = Float(target.width), height = Float(target.height)
        // The original silver preset uses milliseconds and a 0.3 time multiplier.
        var uniforms = SelectorShaderUniforms(
            frameData: SIMD4(time * 1_000, width, height, height / 2),
            inputDimsData: SIMD4(width, height, 0, 0),
            color1: SIMD4(32.0 / 255, 32.0 / 255, 32.0 / 255, 1),
            color2: SIMD4(222.0 / 255, 222.0 / 255, 222.0 / 255, 1),
            color3: SIMD4(100.0 / 255, 100.0 / 255, 100.0 / 255, 1),
            color4: SIMD4(206.0 / 255, 206.0 / 255, 206.0 / 255, 1),
            seed: SIMD4(348, 0, 0, 0),
            speed: SIMD4(1.6, 0, 0, 0),
            featureScale: SIMD4(0.53, 0, 0, 0),
            amplitude: .zero,
            frequency: SIMD4(0.92, 0, 0, 0),
            definition: SIMD4(6, 0, 0, 0),
            bands: SIMD4(1.7, 0, 0, 0),
            grain: SIMD4(0.04, 0, 0, 0),
            exposure: SIMD4(1, 0, 0, 0),
            contrastAmt: SIMD4(1.2, 0, 0, 0),
            saturation: SIMD4(1, 0, 0, 0)
        )
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout.size(ofValue: uniforms), index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        return buffer
    }

    // Used only by the snapshot tests. The live path never reads back GPU pixels.
    func snapshot(size: CGSize, time: Float) -> CGImage? {
        let w = max(1, Int(size.width * 2)), h = max(1, Int(size.height * 2))
        let info = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        info.usage = .renderTarget
        info.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: info),
              let buffer = render(into: texture, time: time) else { return nil }
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed else { return nil }
        var bytes = Data(count: w * h * 4)
        bytes.withUnsafeMutableBytes { raw in
            texture.getBytes(raw.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }
        guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        let format = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format, provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static let source = """
        #include <metal_stdlib>
        using namespace metal;

        struct Uniforms {
            float4 frameData;
            float4 inputDimsData;
            float4 color1;
            float4 color2;
            float4 color3;
            float4 color4;
            float4 seed;
            float4 speed;
            float4 featureScale;
            float4 amplitude;
            float4 frequency;
            float4 definition;
            float4 bands;
            float4 grain;
            float4 exposure;
            float4 contrastAmt;
            float4 saturation;
        };

        struct VsOut {
            float4 position [[position]];
            float2 uv;
        };

        float srgbToLinear(float c) {
            if (c <= 0.04045) return c / 12.92;
            return pow((c + 0.055) / 1.055, 2.4);
        }

        float linearToSrgb(float c) {
            if (c <= 0.0031308) return c * 12.92;
            return 1.055 * pow(c, 1.0 / 2.4) - 0.055;
        }

        float3 srgb3ToLinear(float3 c) {
            return float3(srgbToLinear(c.x), srgbToLinear(c.y), srgbToLinear(c.z));
        }

        float3 linear3ToSrgb(float3 c) {
            return float3(linearToSrgb(c.x), linearToSrgb(c.y), linearToSrgb(c.z));
        }

        float3 linearToOklab(float3 c) {
            float l = 0.4122214708 * c.x + 0.5363325363 * c.y + 0.0514459929 * c.z;
            float m = 0.2119034982 * c.x + 0.6806995451 * c.y + 0.1073969566 * c.z;
            float s = 0.0883024619 * c.x + 0.2817188376 * c.y + 0.6299787005 * c.z;
            float l_ = pow(max(l, 0.0), 1.0 / 3.0);
            float m_ = pow(max(m, 0.0), 1.0 / 3.0);
            float s_ = pow(max(s, 0.0), 1.0 / 3.0);
            return float3(
                0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
                1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
                0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
            );
        }

        float3 oklabToLinear(float3 c) {
            float l_ = c.x + 0.3963377774 * c.y + 0.2158037573 * c.z;
            float m_ = c.x - 0.1055613458 * c.y - 0.0638541728 * c.z;
            float s_ = c.x - 0.0894841775 * c.y - 1.2914855480 * c.z;
            float l = l_ * l_ * l_;
            float m = m_ * m_ * m_;
            float s = s_ * s_ * s_;
            return float3(
                4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
            );
        }

        float3 oklabToLch(float3 lab) {
            return float3(lab.x, sqrt(lab.y * lab.y + lab.z * lab.z), atan2(lab.z, lab.y));
        }

        float3 lchToOklab(float3 lch) {
            return float3(lch.x, lch.y * cos(lch.z), lch.y * sin(lch.z));
        }

        float3 mixOklch(float3 a, float3 b, float t) {
            float3 lchA = oklabToLch(linearToOklab(a));
            float3 lchB = oklabToLch(linearToOklab(b));
            float dh = lchB.z - lchA.z;
            if (dh > 3.14159265) dh -= 6.28318530;
            if (dh < -3.14159265) dh += 6.28318530;
            float3 lch = float3(
                mix(lchA.x, lchB.x, t),
                mix(lchA.y, lchB.y, t),
                lchA.z + dh * t
            );
            return oklabToLinear(lchToOklab(lch));
        }

        vertex VsOut vs_main(uint vertexID [[vertex_id]]) {
            constexpr float2 positions[3] = {
                float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0)
            };
            constexpr float2 uvs[3] = {
                float2(0.0, 1.0), float2(2.0, 1.0), float2(0.0, -1.0)
            };
            VsOut out;
            out.position = float4(positions[vertexID], 0.0, 1.0);
            out.uv = uvs[vertexID];
            return out;
        }

        fragment float4 fs_main(
            VsOut in [[stage_in]],
            constant Uniforms& u [[buffer(0)]]
        ) {
            float time = u.frameData.x;
            float2 outputUv = in.uv;
            float2 dims = max(u.frameData.yz, float2(1.0));
            float2 inputDims = max(u.inputDimsData.xy, float2(1.0));
            float2 uv = outputUv;
            float aspect = inputDims.x / max(inputDims.y, 1.0);
            float4 color1 = u.color1;
            float4 color2 = u.color2;
            float4 color3 = u.color3;
            float4 color4 = u.color4;
            float seed = u.seed.x;
            float speed = u.speed.x;
            float featureScale = u.featureScale.x;
            float amplitude = u.amplitude.x;
            float frequency = u.frequency.x;
            int maxIter = int(u.definition.x);
            float bands = u.bands.x;
            float grain = u.grain.x;
            float exposure = u.exposure.x;
            float contrastAmt = u.contrastAmt.x;
            float saturation = u.saturation.x;
            float T = time * 0.001 * 0.3 * speed;

            float2 p0 = float2((uv.x * 2.0 - 1.0) * aspect, -(uv.y * 2.0 - 1.0));
            p0.y += T * 0.0;

            float ang = seed * 2.3999632;
            float ca = cos(ang);
            float sa = sin(ang);
            float2 p = float2(ca * p0.x + sa * p0.y, -sa * p0.x + ca * p0.y) * featureScale;

            float3 so = float3(0.185610, 0.435062, 0.842443);
            float3 so2 = float3(0.640671, 0.186654, 0.946699);
            float2 q = p;
            float a_acc = 0.883862;
            float d_acc = -1.968811;

            for (int j = 2; j < 13; ++j) {
                if (j >= maxIter) break;
                float fj = float(j);
                q += amplitude * sin(q.yx * frequency * fj + T + float2(a_acc, d_acc) + so.xy * fj) / fj;
                a_acc += cos(fj + d_acc * 1.2 + q.x * 2.0 - T + so2.z);
                d_acc += sin(fj * q.y + a_acc + so.z + T + so2.y);
            }

            float L = length(q.yx + float2(a_acc, d_acc) * 0.2) * bands + so.x;
            float s1 = 0.5 + 0.5 * sin(L + 1.0);
            float s2 = 0.5 + 0.5 * sin(L + 4.0);
            float s3 = 0.5 + 0.5 * sin(L + 9.0);
            float val = (s1 * 0.5 + s2 + s3 * 0.5) * 0.5;
            val = clamp((val - 0.3) / 0.4, 0.0, 1.0);

            float2 pix = floor(uv * dims);
            float ign = fract(52.9829189 * fract(dot(pix, float2(0.06711056, 0.00583715))));
            val = clamp(val + (ign - 0.5) * grain, 0.0, 1.0);

            float3 lin1 = srgb3ToLinear(color1.rgb);
            float3 lin2 = srgb3ToLinear(color2.rgb);
            float3 lin3 = srgb3ToLinear(color3.rgb);
            float3 lin4 = srgb3ToLinear(color4.rgb);
            float3 col;
            if (val < 0.333333) {
                col = mixOklch(lin1, lin2, val * 3.0);
            } else if (val < 0.666667) {
                col = mixOklch(lin2, lin3, (val - 0.333333) * 3.0);
            } else {
                col = mixOklch(lin3, lin4, (val - 0.666667) * 3.0);
            }

            col *= exposure;
            float3 lab = linearToOklab(col);
            lab = float3(
                clamp((lab.x - 0.5) * contrastAmt + 0.5, 0.0, 1.0),
                lab.y * saturation,
                lab.z * saturation
            );
            col = oklabToLinear(lab);

            float mx = max(col.x, max(col.y, col.z));
            float mn = min(col.x, min(col.y, col.z));
            if (mn < 0.0 || mx > 1.0) {
                float3 g = linearToOklab(max(col, float3(0.0)));
                float gl = clamp(g.x, 0.0, 1.0);
                float gc = length(g.yz);
                float gh = atan2(g.z, g.y);
                float maxC = 0.4 * (1.0 - pow(abs(2.0 * gl - 1.0), 2.0));
                float knee = maxC * 0.7;
                if (gc > knee) {
                    gc = knee + (maxC - knee) * tanh((gc - knee) / (maxC - knee + 0.001));
                }
                col = clamp(
                    oklabToLinear(float3(gl, gc * cos(gh), gc * sin(gh))),
                    float3(0.0),
                    float3(1.0)
                );
            }

            col = linear3ToSrgb(clamp(col, float3(0.0), float3(1.0)));
            return float4(col, 1.0);
        }
        """
}

private struct SelectorShaderUniforms {
    var frameData: SIMD4<Float>
    var inputDimsData: SIMD4<Float>
    var color1: SIMD4<Float>
    var color2: SIMD4<Float>
    var color3: SIMD4<Float>
    var color4: SIMD4<Float>
    var seed: SIMD4<Float>
    var speed: SIMD4<Float>
    var featureScale: SIMD4<Float>
    var amplitude: SIMD4<Float>
    var frequency: SIMD4<Float>
    var definition: SIMD4<Float>
    var bands: SIMD4<Float>
    var grain: SIMD4<Float>
    var exposure: SIMD4<Float>
    var contrastAmt: SIMD4<Float>
    var saturation: SIMD4<Float>
}
