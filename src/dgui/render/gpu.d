/**
 * wgpu-native GPU renderer backend (Metal first on macOS arm64).
 *
 * `GpuRenderer` implements the same `Renderer` contract and display list as
 * the Cairo reference backend, using a single WGSL pipeline:
 *
 * - shapes (rectangles, rounded rectangles, fills and strokes) are instanced
 *   as quads with a signed-distance-field fragment shader (anti-aliased via
 *   screen-space derivatives), solid or up-to-4-stop linear gradients;
 * - text is drawn from an R8 glyph atlas (FreeType coverage bitmaps packed on
 *   demand, keyed by face, physical pixel height and glyph id) as textured
 *   quads at physical pixel resolution;
 * - images registered with `addImage` are RGBA8 textures sampled with a
 *   clamp-to-edge linear sampler;
 * - clipping uses per-batch scissor rectangles (logical clip rects
 *   transformed to physical pixels); affine transforms are baked into vertex
 *   positions, with SDF evaluation in local shape space;
 * - window mode presents into the Metal layer of an `SdlPlatform` window;
 *   offscreen mode renders to a BGRA8Unorm texture, copies it to a readback
 *   buffer and exposes `framePixels` for golden tests.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.render.gpu;

import dgui.color : Color, Paint, PaintKind;
import dgui.geometry : Mat2D, Rect, Size, Vec2;
import dgui.internal.c.sdl;
import dgui.internal.c.wgpu;
import dgui.platform.sdl : SdlPlatform;
import dgui.render.displaylist : Command, CommandKind, DisplayList;
import dgui.render.renderer : LiveResizeRenderer, Renderer, RenderException;
import dgui.text : FontFace, GlyphBitmap, ShapedText;
import std.math : ceil, fabs, floor, round;
import std.string : toStringz;

version (OSX) static import cocoa = dgui.internal.c.cocoa;

private enum int atlasSize = 2048;

// ---------------------------------------------------------------------------
// Callback plumbing (single-threaded; wgpu-native callbacks are synchronous
// with device poll / callback mode handling)
// ---------------------------------------------------------------------------

private __gshared WGPUAdapter cbAdapter;
private __gshared WGPUDevice cbDevice;
private __gshared WGPUMapAsyncStatus cbMapStatus;
private __gshared string cbError;

private string viewToString(WGPUStringView view)
{
    if (view.data is null || view.length == 0)
        return "";
    return view.data[0 .. view.length].idup;
}

extern (C) private void onRequestAdapter(WGPURequestAdapterStatus status,
        WGPUAdapter adapter, WGPUStringView message, void* userdata1, void* userdata2)
{
    if (status == WGPURequestAdapterStatus_Success)
        cbAdapter = adapter;
    else
        cbError = "adapter request failed: " ~ viewToString(message);
}

extern (C) private void onRequestDevice(WGPURequestDeviceStatus status,
        WGPUDevice device, WGPUStringView message, void* userdata1, void* userdata2)
{
    if (status == WGPURequestDeviceStatus_Success)
        cbDevice = device;
    else
        cbError = "device request failed: " ~ viewToString(message);
}

extern (C) private void onBufferMap(WGPUMapAsyncStatus status,
        WGPUStringView message, void* userdata1, void* userdata2)
{
    cast(void) message;
    cbMapStatus = status;
}

private WGPUStringView stringView(string text)
{
    WGPUStringView view;
    view.data = text.ptr;
    view.length = text.length;
    return view;
}

private uint alignUp(uint value, uint alignment)
{
    return (value + alignment - 1) & ~(alignment - 1);
}

// ---------------------------------------------------------------------------
// Vertex layout: 38 floats = 152 bytes per vertex
// ---------------------------------------------------------------------------

private struct Vertex
{
    float clipX, clipY; // loc 0
    float localX, localY; // loc 1
    float worldX, worldY; // loc 2
    float u, v; // loc 3
    float boxHalfX, boxHalfY; // loc 4
    float radius, strokeWidth, mode, stopCount; // loc 5
    float c0r, c0g, c0b, c0a; // loc 6
    float c1r, c1g, c1b, c1a; // loc 7
    float g0x, g0y; // loc 8
    float g1x, g1y; // loc 9
    float s0, s1, s2, s3; // loc 10
    float c2r, c2g, c2b, c2a; // loc 11
    float c3r, c3g, c3b, c3a; // loc 12
}

private enum uint vertexStride = 152;
private enum int vertexAttributeCount = 13;

private void setupVertexAttributes(ref WGPUVertexAttribute[vertexAttributeCount] attrs)
{
    static immutable struct AttrDef
    {
        uint offset;
        WGPUVertexFormat format;
        uint location;
    }

    static immutable AttrDef[vertexAttributeCount] defs = [
        AttrDef(0, WGPUVertexFormat_Float32x2, 0),
        AttrDef(8, WGPUVertexFormat_Float32x2, 1),
        AttrDef(16, WGPUVertexFormat_Float32x2, 2),
        AttrDef(24, WGPUVertexFormat_Float32x2, 3),
        AttrDef(32, WGPUVertexFormat_Float32x2, 4),
        AttrDef(40, WGPUVertexFormat_Float32x4, 5),
        AttrDef(56, WGPUVertexFormat_Float32x4, 6),
        AttrDef(72, WGPUVertexFormat_Float32x4, 7),
        AttrDef(88, WGPUVertexFormat_Float32x2, 8),
        AttrDef(96, WGPUVertexFormat_Float32x2, 9),
        AttrDef(104, WGPUVertexFormat_Float32x4, 10),
        AttrDef(120, WGPUVertexFormat_Float32x4, 11),
        AttrDef(136, WGPUVertexFormat_Float32x4, 12),
    ];
    foreach (i, def; defs)
    {
        attrs[i].nextInChain = null;
        attrs[i].format = def.format;
        attrs[i].offset = def.offset;
        attrs[i].shaderLocation = def.location;
    }
}

private enum string vertexShader = `
struct VsIn {
    @location(0) clip: vec2<f32>,
    @location(1) local: vec2<f32>,
    @location(2) world: vec2<f32>,
    @location(3) uv: vec2<f32>,
    @location(4) boxHalf: vec2<f32>,
    @location(5) params: vec4<f32>,
    @location(6) color0: vec4<f32>,
    @location(7) color1: vec4<f32>,
    @location(8) grad0: vec2<f32>,
    @location(9) grad1: vec2<f32>,
    @location(10) stops: vec4<f32>,
    @location(11) color2: vec4<f32>,
    @location(12) color3: vec4<f32>,
};

struct VsOut {
    @builtin(position) clip: vec4<f32>,
    @location(0) local: vec2<f32>,
    @location(1) world: vec2<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) boxHalf: vec2<f32>,
    @location(4) params: vec4<f32>,
    @location(5) color0: vec4<f32>,
    @location(6) color1: vec4<f32>,
    @location(7) grad0: vec2<f32>,
    @location(8) grad1: vec2<f32>,
    @location(9) stops: vec4<f32>,
    @location(10) color2: vec4<f32>,
    @location(11) color3: vec4<f32>,
};

@vertex
fn vs_main(input: VsIn) -> VsOut {
    var output: VsOut;
    output.clip = vec4<f32>(input.clip, 0.0, 1.0);
    output.local = input.local;
    output.world = input.world;
    output.uv = input.uv;
    output.boxHalf = input.boxHalf;
    output.params = input.params;
    output.color0 = input.color0;
    output.color1 = input.color1;
    output.grad0 = input.grad0;
    output.grad1 = input.grad1;
    output.stops = input.stops;
    output.color2 = input.color2;
    output.color3 = input.color3;
    return output;
}

@group(0) @binding(0) var texture0: texture_2d<f32>;
@group(0) @binding(1) var sampler0: sampler;

fn gradientColor(input: VsOut) -> vec4<f32> {
    let count = i32(input.params.w + 0.5);
    if (count <= 1) {
        return input.color0;
    }
    let d = input.grad1 - input.grad0;
    let denom = dot(d, d);
    var t: f32 = 0.0;
    if (denom > 0.0000001) {
        t = clamp(dot(input.world - input.grad0, d) / denom, 0.0, 1.0);
    }
    if (t <= input.stops.y) {
        let span = max(input.stops.y - input.stops.x, 0.00001);
        return mix(input.color0, input.color1, clamp((t - input.stops.x) / span, 0.0, 1.0));
    }
    if (count <= 2) {
        return input.color1;
    }
    if (t <= input.stops.z) {
        let span = max(input.stops.z - input.stops.y, 0.00001);
        return mix(input.color1, input.color2, clamp((t - input.stops.y) / span, 0.0, 1.0));
    }
    if (count <= 3) {
        return input.color2;
    }
    let span = max(input.stops.w - input.stops.z, 0.00001);
    return mix(input.color2, input.color3, clamp((t - input.stops.z) / span, 0.0, 1.0));
}

@fragment
fn fs_main(input: VsOut) -> @location(0) vec4<f32> {
    let mode = i32(input.params.z + 0.5);
    if (mode == 0) {
        let radius = input.params.x;
        let strokeWidth = input.params.y;
        let p = abs(input.local) - (input.boxHalf - vec2<f32>(radius));
        let sdf = length(max(p, vec2<f32>(0.0))) + min(max(p.x, p.y), 0.0) - radius;
        let fw = max(abs(dpdx(sdf)) + abs(dpdy(sdf)), 0.0001);
        var coverage: f32 = 0.0;
        if (strokeWidth > 0.0) {
            coverage = clamp(0.5 - (abs(sdf) - strokeWidth * 0.5) / fw, 0.0, 1.0);
        } else {
            coverage = clamp(0.5 - sdf / fw, 0.0, 1.0);
        }
        let col = gradientColor(input);
        let alpha = col.a * coverage;
        return vec4<f32>(col.rgb * alpha, alpha);
    } else if (mode == 1) {
        let mask = textureSample(texture0, sampler0, input.uv).r * input.color0.a;
        return vec4<f32>(input.color0.rgb * mask, mask);
    } else {
        let tex = textureSample(texture0, sampler0, input.uv);
        let alpha = tex.a * input.color0.a;
        return vec4<f32>(tex.rgb * alpha, alpha);
    }
}
`;

// ---------------------------------------------------------------------------
// GPU renderer
// ---------------------------------------------------------------------------

private enum TextureKind
{
    dummy,
    atlas,
    image,
}

private struct TextureRef
{
    TextureKind kind = TextureKind.dummy;
    uint imageId = 0;
}

private struct Batch
{
    uint firstVertex;
    uint vertexCount;
    TextureRef texture;
    uint scissorX, scissorY, scissorWidth, scissorHeight;
}

private struct GlyphKey
{
    uint faceId;
    int pixelHeight;
    uint glyphId;
}

private struct GlyphRegion
{
    float u0, v0, u1, v1;
    int left, top, width, height;
}

private struct GpuImage
{
    uint id;
    int width, height;
    WGPUTexture texture;
    WGPUTextureView view;
    WGPUBindGroup bindGroup;
}

private struct State
{
    Mat2D transform;
    Rect clip;
}

version (OSX)
{
    private extern (C) void* sel_registerName(const(char)* name);
    private extern (C) void* objc_msgSend();
}

/**
 * wgpu-native renderer implementing {@link dgui.render.renderer.Renderer}.
 *
 * Construct with no arguments for offscreen rendering (golden tests, readback
 * via `framePixels`) or with an open `SdlPlatform` for Metal-layer window
 * presentation. Call `close()` when done (before closing the platform).
 */
final class GpuRenderer : Renderer, LiveResizeRenderer
{
    private bool _onScreen;
    private SdlPlatform _platform;
    private SDL_MetalView _metalView;

    private WGPUInstance _instance;
    private WGPUSurface _surface;
    private WGPUDevice _device;
    private WGPUQueue _queue;
    private WGPUBindGroupLayout _bindGroupLayout;
    private WGPUPipelineLayout _pipelineLayout;
    private WGPUShaderModule _shader;
    private WGPUSampler _sampler;
    private WGPURenderPipeline _pipeline;
    private WGPUTextureFormat _pipelineFormat;
    private WGPUBindGroup _dummyBindGroup;
    private WGPUTexture _dummyTexture;
    private WGPUTextureView _dummyView;

    private WGPUTextureFormat _surfaceFormat;
    private WGPUCompositeAlphaMode _alphaMode;
    private bool _immediateSupported;
    private bool _vsync = true;
    private bool _liveResize;
    version (OSX) private void* _metalLayer;
    private int _surfaceWidth;
    private int _surfaceHeight;

    // Offscreen target/readback.
    private WGPUTexture _targetTexture;
    private WGPUTextureView _targetView;
    private WGPUBuffer _readbackBuffer;
    private uint _readbackBytesPerRow;
    private uint _readbackSize;
    private int _targetWidth;
    private int _targetHeight;
    private ubyte[] _pixels;
    private bool _hasFrame;

    // Vertex buffer + retired buffers.
    private WGPUBuffer _vertexBuffer;
    private uint _vertexBufferSize;
    private WGPUBuffer[] _retiredBuffers;

    // Frame state.
    private bool _inFrame;
    private Size _pixelSize;
    private Size _logicalSize;
    private double _dpr = 1.0;
    private Mat2D _transform = Mat2D.identity;
    private Rect _clip;
    private State[] _stateStack;
    private Vertex[] _vertices;
    private Batch[] _batches;

    // Images.
    private GpuImage[] _images;
    private uint _nextImageId = 1;

    // Glyph atlas.
    private WGPUTexture _atlasTexture;
    private WGPUTextureView _atlasView;
    private WGPUBindGroup _atlasBindGroup;
    private int _atlasX;
    private int _atlasY;
    private int _atlasRowHeight;
    private GlyphRegion[GlyphKey] _glyphRegions;
    private ulong _atlasResetCount;

    /// Creates an offscreen GPU renderer (Metal device, BGRA8Unorm target).
    this()
    {
        _onScreen = false;
        scope (failure)
            close();
        _instance = wgpuCreateInstance(null);
        if (_instance is null)
            throw new RenderException("wgpuCreateInstance failed");
        initDevice();
        createDeviceResources();
    }

    /**
     * Creates an on-screen renderer presenting into `platform`'s window via a
     * Metal layer surface. `platform` must be open.
     */
    this(SdlPlatform platform, bool vsync = true)
    {
        if (platform is null || !platform.isOpen)
            throw new RenderException("GpuRenderer requires an open SdlPlatform");
        auto window = platform.sdlWindow();
        if (window is null)
            throw new RenderException("SdlPlatform has no window");
        _onScreen = true;
        _platform = platform;
        scope (failure)
            close();

        _instance = wgpuCreateInstance(null);
        if (_instance is null)
            throw new RenderException("wgpuCreateInstance failed");

        _metalView = SDL_Metal_CreateView(window);
        if (_metalView is null)
            throw new RenderException("SDL_Metal_CreateView failed");
        void* layer = SDL_Metal_GetLayer(_metalView);
        if (layer is null)
            throw new RenderException("SDL_Metal_GetLayer failed");

        WGPUSurfaceSourceMetalLayer source;
        source.chain.next = null;
        source.chain.sType = WGPUSType_SurfaceSourceMetalLayer;
        source.layer = layer;
        WGPUSurfaceDescriptor descriptor;
        descriptor.nextInChain = &source.chain;
        descriptor.label = WGPUStringView.init;
        _surface = wgpuInstanceCreateSurface(_instance, &descriptor);
        if (_surface is null)
            throw new RenderException("wgpuInstanceCreateSurface failed");
        initDevice();
        version (OSX)
        {
            attachMetalDevice(layer);
            cocoa.pinLayerContents(layer);
            _metalLayer = layer;
        }
        createDeviceResources();
        // vsync false maps to Immediate present mode when available.
        _vsync = vsync;
    }

    version (OSX)
    {
        private void attachMetalDevice(void* layer)
        {
            auto mtlDevice = wgpuDeviceGetNativeMetalDevice(_device);
            if (mtlDevice is null || layer is null)
                return;
            // SDL_Metal_CreateView does not assign an MTLDevice to the layer;
            // without one CAMetalLayer.nextDrawable returns nil (surface
            // reports "occluded"), so bind the wgpu device's MTLDevice here.
            auto selector = sel_registerName(toStringz("setDevice:"));
            auto setDevice = cast(void function(void*, void*, void*))&objc_msgSend;
            setDevice(layer, selector, mtlDevice);
        }
    }

    private bool _frameSkipped;

    /// True when this renderer presents into an SDL window.
    @property bool onScreen() const
    {
        return _onScreen;
    }

    /// True when the latest endFrame skipped presentation (surface occluded).
    @property bool frameSkipped() const
    {
        return _frameSkipped;
    }

    /// Internal/test: true once an offscreen frame is readable.
    package(dgui) @property bool hasFrame() const
    {
        return !_onScreen && _hasFrame;
    }

    /// Internal/test: physical pixel size of the latest offscreen frame.
    package(dgui) @property Size framePixelSize() const
    {
        return Size(_targetWidth, _targetHeight);
    }

    /// Internal/test: BGRA8 premultiplied pixels of the latest offscreen frame.
    package(dgui) const(ubyte)[] framePixels() const
    {
        return _pixels;
    }

    /// Releases GPU resources and the Metal view. Idempotent; call before
    /// closing the platform.
    @trusted void close()
    {
        foreach (ref image; _images)
        {
            if (image.bindGroup !is null)
                wgpuBindGroupRelease(image.bindGroup);
            if (image.view !is null)
                wgpuTextureViewRelease(image.view);
            if (image.texture !is null)
                wgpuTextureRelease(image.texture);
        }
        _images = null;
        if (_atlasBindGroup !is null)
            wgpuBindGroupRelease(_atlasBindGroup);
        if (_atlasView !is null)
            wgpuTextureViewRelease(_atlasView);
        if (_atlasTexture !is null)
            wgpuTextureRelease(_atlasTexture);
        _atlasBindGroup = null;
        _atlasView = null;
        _atlasTexture = null;
        _glyphRegions = null;

        if (_dummyBindGroup !is null)
            wgpuBindGroupRelease(_dummyBindGroup);
        if (_dummyView !is null)
            wgpuTextureViewRelease(_dummyView);
        if (_dummyTexture !is null)
            wgpuTextureRelease(_dummyTexture);
        _dummyBindGroup = null;
        _dummyView = null;
        _dummyTexture = null;

        if (_pipeline !is null)
            wgpuRenderPipelineRelease(_pipeline);
        _pipeline = null;
        if (_sampler !is null)
            wgpuSamplerRelease(_sampler);
        _sampler = null;
        if (_shader !is null)
            wgpuShaderModuleRelease(_shader);
        _shader = null;
        if (_pipelineLayout !is null)
            wgpuPipelineLayoutRelease(_pipelineLayout);
        _pipelineLayout = null;
        if (_bindGroupLayout !is null)
            wgpuBindGroupLayoutRelease(_bindGroupLayout);
        _bindGroupLayout = null;

        if (_readbackBuffer !is null)
            wgpuBufferRelease(_readbackBuffer);
        _readbackBuffer = null;
        if (_targetView !is null)
            wgpuTextureViewRelease(_targetView);
        if (_targetTexture !is null)
            wgpuTextureRelease(_targetTexture);
        _targetView = null;
        _targetTexture = null;
        if (_vertexBuffer !is null)
            wgpuBufferRelease(_vertexBuffer);
        _vertexBuffer = null;
        foreach (old; _retiredBuffers)
            wgpuBufferRelease(old);
        _retiredBuffers = null;

        if (_queue !is null)
            wgpuQueueRelease(_queue);
        _queue = null;
        if (_surface !is null)
            wgpuSurfaceRelease(_surface);
        _surface = null;
        if (_device !is null)
            wgpuDeviceRelease(_device);
        _device = null;
        if (_instance !is null)
            wgpuInstanceRelease(_instance);
        _instance = null;
        if (_metalView !is null)
        {
            SDL_Metal_DestroyView(_metalView);
            _metalView = null;
        }
        _inFrame = false;
        _hasFrame = false;
    }

    /**
     * Registers an RGBA8 image and returns its handle for `drawImage`.
     * Throws {@link RenderException} on invalid dimensions/data or GPU failure.
     */
    @trusted uint addImage(int width, int height, const(ubyte)[] rgba)
    {
        if (_device is null)
            throw new RenderException("GpuRenderer is closed");
        if (width <= 0 || height <= 0)
            throw new RenderException("image dimensions must be positive");
        if (rgba.length != cast(ulong) width * height * 4)
            throw new RenderException("image RGBA data length does not match dimensions");

        WGPUTexture texture = createTexture(width, height, WGPUTextureFormat_RGBA8Unorm,
                WGPUTextureUsage_TextureBinding | WGPUTextureUsage_CopyDst);
        if (texture is null)
            throw new RenderException("wgpu failed to create image texture");
        auto view = wgpuTextureCreateView(texture, null);
        if (view is null)
        {
            wgpuTextureRelease(texture);
            throw new RenderException("wgpu failed to create image texture view");
        }
        auto bindGroup = createBindGroup(view);
        if (bindGroup is null)
        {
            wgpuTextureViewRelease(view);
            wgpuTextureRelease(texture);
            throw new RenderException("wgpu failed to create image bind group");
        }
        // Queue writes may require a 256-byte row stride.
        const uint sourceRow = cast(uint) width * 4;
        const uint pitch = alignUp(sourceRow, 256);
        ubyte[] staged = new ubyte[](cast(ulong) pitch * height);
        foreach (row; 0 .. height)
        {
            const ulong srcOffset = cast(ulong) row * sourceRow;
            const ulong dstOffset = cast(ulong) row * pitch;
            staged[dstOffset .. dstOffset + sourceRow] = rgba[srcOffset .. srcOffset + sourceRow];
        }
        WGPUTexelCopyTextureInfo destination;
        destination.texture = texture;
        destination.mipLevel = 0;
        destination.origin.x = 0;
        destination.origin.y = 0;
        destination.origin.z = 0;
        destination.aspect = WGPUTextureAspect_All;
        WGPUTexelCopyBufferLayout layout;
        layout.offset = 0;
        layout.bytesPerRow = pitch;
        layout.rowsPerImage = height;
        WGPUExtent3D extent;
        extent.width = width;
        extent.height = height;
        extent.depthOrArrayLayers = 1;
        wgpuQueueWriteTexture(_queue, &destination, staged.ptr,
                staged.length, &layout, &extent);
        const uint id = _nextImageId++;
        GpuImage image;
        image.id = id;
        image.width = width;
        image.height = height;
        image.texture = texture;
        image.view = view;
        image.bindGroup = bindGroup;
        _images ~= image;
        return id;
    }

    /// Releases the image texture and bind group registered for `imageId`.
    @trusted void removeImage(uint imageId)
    {
        foreach (i, ref image; _images)
        {
            if (image.id != imageId)
                continue;
            if (image.bindGroup !is null)
                wgpuBindGroupRelease(image.bindGroup);
            if (image.view !is null)
                wgpuTextureViewRelease(image.view);
            if (image.texture !is null)
                wgpuTextureRelease(image.texture);
            _images = _images[0 .. i] ~ _images[i + 1 .. $];
            return;
        }
    }

    /// Starts a frame targeting `pixelSize` physical pixels at `devicePixelRatio`.
    @trusted void beginFrame(Size pixelSize, double devicePixelRatio)
    {
        if (_inFrame)
            throw new RenderException("GpuRenderer.beginFrame called while a frame is active");
        if (_device is null)
            throw new RenderException("GpuRenderer is closed");
        if (!(devicePixelRatio > 0))
            throw new RenderException("GpuRenderer requires a positive devicePixelRatio");
        const int width = cast(int)(pixelSize.width + 0.5);
        const int height = cast(int)(pixelSize.height + 0.5);
        if (width <= 0 || height <= 0)
            throw new RenderException("GpuRenderer requires a positive pixel size");
        _pixelSize = Size(width, height);
        _logicalSize = Size(width / devicePixelRatio, height / devicePixelRatio);
        _dpr = devicePixelRatio;
        // Nothing else refers to these, so their memory can be reused.
        _vertices.length = 0;
        _vertices.assumeSafeAppend();
        _batches.length = 0;
        _batches.assumeSafeAppend();
        _stateStack.length = 0;
        _transform = Mat2D.identity;
        _clip = Rect(0, 0, _logicalSize.width, _logicalSize.height);
        _frameSkipped = false;
        _inFrame = true;
        _hasFrame = false;
    }

    /**
     * Presents without waiting for the display while `active`. On macOS frames
     * then also reach the screen together with the new window size.
     */
    @trusted void setLiveResize(bool active)
    {
        if (_liveResize == active)
            return;
        _liveResize = active;
        // Zero never matches a frame, so the next one configures the surface
        // again with the matching present mode.
        _surfaceWidth = 0;
        _surfaceHeight = 0;
        version (OSX)
            cocoa.setPresentsWithTransaction(_metalLayer, active);
    }

    /// Records drawing commands into GPU vertices/batches in logical pixels.
    @trusted void draw(const DisplayList list)
    {
        if (!_inFrame)
            throw new RenderException("GpuRenderer.draw called without beginFrame");
        foreach (ref command; list.commands)
        {
            final switch (command.kind)
            {
            case CommandKind.fillRect:
                emitShape(command.rect, 0, command.paint, false, 0);
                break;
            case CommandKind.strokeRect:
                emitShape(command.rect, 0,
                        command.paint, true, command.lineWidth);
                break;
            case CommandKind.fillRoundedRect:
                emitShape(command.rect,
                        command.radius, command.paint, false, 0);
                break;
            case CommandKind.strokeRoundedRect:
                emitShape(command.rect,
                        command.radius, command.paint, true, command.lineWidth);
                break;
            case CommandKind.pushClipRect:
                pushState();
                _clip = intersectRect(_clip, transformRect(command.rect, _transform));
                break;
            case CommandKind.pushTransform:
                pushState();
                _transform = _transform * command.transform;
                break;
            case CommandKind.popClip:
            case CommandKind.popTransform:
                if (_stateStack.length > 0)
                {
                    const state = _stateStack[$ - 1];
                    _stateStack = _stateStack[0 .. $ - 1];
                    _transform = state.transform;
                    _clip = state.clip;
                }
                break;
            case CommandKind.drawImage:
                emitImage(command);
                break;
            case CommandKind.drawText:
                emitText(command);
                break;
            }
        }
    }

    /// Finishes the frame: encodes batches, renders/presents, and reads back
    /// offscreen frames.
    @trusted void endFrame()
    {
        if (!_inFrame)
            throw new RenderException("GpuRenderer.endFrame called without beginFrame");
        const uint vertexCount = cast(uint) _vertices.length;
        if (vertexCount > 0)
        {
            ensureVertexBuffer(vertexCount * vertexStride);
            wgpuQueueWriteBuffer(_queue, _vertexBuffer, 0, _vertices.ptr,
                    vertexCount * vertexStride);
        }

        WGPUTextureView targetView;
        WGPUTexture surfaceTexture;
        bool haveSurfaceTexture;
        if (_onScreen)
        {
            configureSurfaceIfNeeded();
            WGPUSurfaceTexture surfaceState;
            wgpuSurfaceGetCurrentTexture(_surface, &surfaceState);
            if (surfaceState.status != WGPUSurfaceGetCurrentTextureStatus_SuccessOptimal
                    && surfaceState.status != WGPUSurfaceGetCurrentTextureStatus_SuccessSuboptimal)
            {
                if (surfaceState.texture !is null)
                    wgpuTextureRelease(surfaceState.texture);
                _surfaceWidth = 0;
                _surfaceHeight = 0;
                configureSurfaceIfNeeded();
                wgpuSurfaceGetCurrentTexture(_surface, &surfaceState);
            }
            const bool occluded = surfaceState.status == cast(
                    WGPUSurfaceGetCurrentTextureStatus) 0x30001;
            if (surfaceState.status != WGPUSurfaceGetCurrentTextureStatus_SuccessOptimal
                    && surfaceState.status != WGPUSurfaceGetCurrentTextureStatus_SuccessSuboptimal)
            {
                if (surfaceState.texture !is null)
                    wgpuTextureRelease(surfaceState.texture);
                _inFrame = false;
                if (occluded)
                {
                    _frameSkipped = true;
                    return;
                }
                throw new RenderException("wgpu surface texture unavailable");
            }
            surfaceTexture = surfaceState.texture;
            haveSurfaceTexture = true;
            targetView = wgpuTextureCreateView(surfaceTexture, null);
            if (targetView is null)
            {
                wgpuTextureRelease(surfaceTexture);
                _inFrame = false;
                throw new RenderException("wgpu failed to create surface texture view");
            }
            ensurePipeline(_surfaceFormat);
        }
        else
        {
            ensureOffscreenTarget();
            targetView = _targetView;
            ensurePipeline(WGPUTextureFormat_BGRA8Unorm);
        }

        auto encoder = wgpuDeviceCreateCommandEncoder(_device, null);
        if (encoder is null)
        {
            if (haveSurfaceTexture)
            {
                wgpuTextureViewRelease(targetView);
                wgpuTextureRelease(surfaceTexture);
            }
            _inFrame = false;
            throw new RenderException("wgpu failed to create command encoder");
        }

        WGPURenderPassColorAttachment attachment;
        attachment.view = targetView;
        attachment.depthSlice = 0xFFFFFFFF;
        attachment.resolveTarget = null;
        attachment.loadOp = WGPULoadOp_Clear;
        attachment.storeOp = WGPUStoreOp_Store;
        attachment.clearValue.r = 0;
        attachment.clearValue.g = 0;
        attachment.clearValue.b = 0;
        attachment.clearValue.a = 0;
        WGPURenderPassDescriptor passDescriptor;
        passDescriptor.label = WGPUStringView.init;
        passDescriptor.colorAttachmentCount = 1;
        passDescriptor.colorAttachments = &attachment;
        passDescriptor.depthStencilAttachment = null;
        passDescriptor.occlusionQuerySet = null;
        passDescriptor.timestampWrites = null;
        auto pass = wgpuCommandEncoderBeginRenderPass(encoder, &passDescriptor);
        if (pass is null)
        {
            wgpuCommandEncoderRelease(encoder);
            if (haveSurfaceTexture)
            {
                wgpuTextureViewRelease(targetView);
                wgpuTextureRelease(surfaceTexture);
            }
            _inFrame = false;
            throw new RenderException("wgpu failed to begin render pass");
        }
        if (vertexCount > 0)
        {
            wgpuRenderPassEncoderSetPipeline(pass, _pipeline);
            wgpuRenderPassEncoderSetVertexBuffer(pass, 0, _vertexBuffer, 0,
                    vertexCount * vertexStride);
            uint lastX = 0xFFFFFFFF, lastY = 0xFFFFFFFF, lastW = 0, lastH = 0;
            WGPUBindGroup lastGroup;
            foreach (batch; _batches)
            {
                if (batch.scissorWidth == 0 || batch.scissorHeight == 0)
                    continue;
                if (batch.scissorX != lastX || batch.scissorY != lastY
                        || batch.scissorWidth != lastW || batch.scissorHeight != lastH)
                {
                    wgpuRenderPassEncoderSetScissorRect(pass, batch.scissorX,
                            batch.scissorY, batch.scissorWidth, batch.scissorHeight);
                    lastX = batch.scissorX;
                    lastY = batch.scissorY;
                    lastW = batch.scissorWidth;
                    lastH = batch.scissorHeight;
                }
                auto group = bindGroupFor(batch.texture);
                if (group is null)
                    continue;
                if (group !is lastGroup)
                {
                    wgpuRenderPassEncoderSetBindGroup(pass, 0, group, 0, null);
                    lastGroup = group;
                }
                wgpuRenderPassEncoderDraw(pass, batch.vertexCount, 1, batch.firstVertex, 0);
            }
        }
        wgpuRenderPassEncoderEnd(pass);
        wgpuRenderPassEncoderRelease(pass);

        if (!_onScreen)
        {
            WGPUTexelCopyTextureInfo source;
            source.texture = _targetTexture;
            source.mipLevel = 0;
            source.origin.x = 0;
            source.origin.y = 0;
            source.origin.z = 0;
            source.aspect = WGPUTextureAspect_All;
            WGPUTexelCopyBufferInfo destination;
            destination.layout.offset = 0;
            destination.layout.bytesPerRow = _readbackBytesPerRow;
            destination.layout.rowsPerImage = cast(uint) _targetHeight;
            destination.buffer = _readbackBuffer;
            WGPUExtent3D copySize;
            copySize.width = cast(uint) _targetWidth;
            copySize.height = cast(uint) _targetHeight;
            copySize.depthOrArrayLayers = 1;
            wgpuCommandEncoderCopyTextureToBuffer(encoder, &source, &destination, &copySize);
        }

        auto commandBuffer = wgpuCommandEncoderFinish(encoder, null);
        wgpuCommandEncoderRelease(encoder);
        if (commandBuffer is null)
        {
            if (haveSurfaceTexture)
            {
                wgpuTextureViewRelease(targetView);
                wgpuTextureRelease(surfaceTexture);
            }
            _inFrame = false;
            throw new RenderException("wgpu failed to finish command buffer");
        }
        wgpuQueueSubmit(_queue, 1, &commandBuffer);
        wgpuCommandBufferRelease(commandBuffer);

        if (_onScreen)
        {
            wgpuTextureViewRelease(targetView);
            if (wgpuSurfacePresent(_surface) != WGPUStatus_Success)
            {
                wgpuTextureRelease(surfaceTexture);
                _inFrame = false;
                throw new RenderException("wgpuSurfacePresent failed");
            }
            wgpuTextureRelease(surfaceTexture);
        }
        else
        {
            readBackOffscreen();
        }
        _inFrame = false;
    }

    // -----------------------------------------------------------------------
    // Initialization
    // -----------------------------------------------------------------------

    private void initDevice()
    {
        WGPURequestAdapterOptions options;
        options.compatibleSurface = _surface;
        cbAdapter = null;
        cbDevice = null;
        cbError = null;
        WGPURequestAdapterCallbackInfo adapterInfo;
        adapterInfo.callback = &onRequestAdapter;
        wgpuInstanceRequestAdapter(_instance, &options, adapterInfo);
        if (cbAdapter is null)
            throw new RenderException(cbError.length > 0 ? cbError : "wgpu adapter request failed");
        auto adapter = cbAdapter;
        scope (exit)
            wgpuAdapterRelease(adapter);

        WGPURequestDeviceCallbackInfo deviceInfo;
        deviceInfo.callback = &onRequestDevice;
        wgpuAdapterRequestDevice(adapter, null, deviceInfo);
        if (cbDevice is null)
            throw new RenderException(cbError.length > 0 ? cbError : "wgpu device request failed");
        _device = cbDevice;
        _queue = wgpuDeviceGetQueue(_device);
        if (_queue is null)
            throw new RenderException("wgpuDeviceGetQueue failed");

        if (_onScreen)
        {
            WGPUSurfaceCapabilities caps;
            const status = wgpuSurfaceGetCapabilities(_surface, adapter, &caps);
            if (status != WGPUStatus_Success)
                throw new RenderException("wgpuSurfaceGetCapabilities failed");
            scope (exit)
                wgpuSurfaceCapabilitiesFreeMembers(caps);
            bool haveFormat;
            _surfaceFormat = caps.formats[0];
            foreach (i; 0 .. caps.formatCount)
            {
                const fmt = caps.formats[i];
                if (fmt == WGPUTextureFormat_BGRA8Unorm)
                {
                    _surfaceFormat = fmt;
                    haveFormat = true;
                    break;
                }
            }
            if (!haveFormat)
            {
                foreach (i; 0 .. caps.formatCount)
                {
                    if (caps.formats[i] == WGPUTextureFormat_RGBA8Unorm)
                    {
                        _surfaceFormat = caps.formats[i];
                        break;
                    }
                }
            }
            _alphaMode = caps.alphaModeCount > 0 ? caps.alphaModes[0] : WGPUCompositeAlphaMode_Auto;
            foreach (i; 0 .. caps.presentModeCount)
            {
                if (caps.presentModes[i] == WGPUPresentMode_Immediate)
                    _immediateSupported = true;
            }
        }
    }

    private void createDeviceResources()
    {
        // Sampler.
        WGPUSamplerDescriptor samplerDescriptor;
        samplerDescriptor.addressModeU = WGPUAddressMode_ClampToEdge;
        samplerDescriptor.addressModeV = WGPUAddressMode_ClampToEdge;
        samplerDescriptor.addressModeW = WGPUAddressMode_ClampToEdge;
        samplerDescriptor.magFilter = WGPUFilterMode_Linear;
        samplerDescriptor.minFilter = WGPUFilterMode_Linear;
        samplerDescriptor.mipmapFilter = WGPUMipmapFilterMode_Nearest;
        samplerDescriptor.lodMinClamp = 0;
        samplerDescriptor.lodMaxClamp = 1;
        samplerDescriptor.maxAnisotropy = 1;
        _sampler = wgpuDeviceCreateSampler(_device, &samplerDescriptor);
        if (_sampler is null)
            throw new RenderException("wgpuDeviceCreateSampler failed");

        // Bind group layout: texture + sampler.
        WGPUBindGroupLayoutEntry[2] entries;
        entries[0].binding = 0;
        entries[0].visibility = WGPUShaderStage_Fragment;
        entries[0].texture.sampleType = WGPUTextureSampleType_Float;
        entries[0].texture.viewDimension = WGPUTextureViewDimension_2D;
        entries[1].binding = 1;
        entries[1].visibility = WGPUShaderStage_Fragment;
        entries[1].sampler.type = WGPUSamplerBindingType_Filtering;
        WGPUBindGroupLayoutDescriptor layoutDescriptor;
        layoutDescriptor.entryCount = 2;
        layoutDescriptor.entries = entries.ptr;
        _bindGroupLayout = wgpuDeviceCreateBindGroupLayout(_device, &layoutDescriptor);
        if (_bindGroupLayout is null)
            throw new RenderException("wgpuDeviceCreateBindGroupLayout failed");
        WGPUPipelineLayoutDescriptor pipelineLayoutDescriptor;
        pipelineLayoutDescriptor.bindGroupLayoutCount = 1;
        pipelineLayoutDescriptor.bindGroupLayouts = &_bindGroupLayout;
        _pipelineLayout = wgpuDeviceCreatePipelineLayout(_device, &pipelineLayoutDescriptor);
        if (_pipelineLayout is null)
            throw new RenderException("wgpuDeviceCreatePipelineLayout failed");

        // WGSL shader module.
        WGPUShaderSourceWGSL wgsl;
        wgsl.chain.next = null;
        wgsl.chain.sType = WGPUSType_ShaderSourceWGSL;
        wgsl.code = stringView(vertexShader);
        WGPUShaderModuleDescriptor shaderDescriptor;
        shaderDescriptor.nextInChain = &wgsl.chain;
        shaderDescriptor.label = WGPUStringView.init;
        _shader = wgpuDeviceCreateShaderModule(_device, &shaderDescriptor);
        if (_shader is null)
            throw new RenderException("wgpuDeviceCreateShaderModule failed (WGSL compile error?)");

        // 1x1 dummy texture for shape batches.
        _dummyTexture = createTexture(1, 1, WGPUTextureFormat_R8Unorm,
                WGPUTextureUsage_TextureBinding | WGPUTextureUsage_CopyDst);
        if (_dummyTexture is null)
            throw new RenderException("wgpu failed to create dummy texture");
        _dummyView = wgpuTextureCreateView(_dummyTexture, null);
        _dummyBindGroup = createBindGroup(_dummyView);
        if (_dummyBindGroup is null)
            throw new RenderException("wgpu failed to create dummy bind group");
        const ubyte white = 255;
        writeTextureRegion(_dummyTexture, 0, 0, 1, 1, &white, 1, 1);

        // Glyph atlas (R8Unorm).
        _atlasTexture = createTexture(atlasSize, atlasSize, WGPUTextureFormat_R8Unorm,
                WGPUTextureUsage_TextureBinding | WGPUTextureUsage_CopyDst);
        if (_atlasTexture is null)
            throw new RenderException("wgpu failed to create glyph atlas texture");
        _atlasView = wgpuTextureCreateView(_atlasTexture, null);
        _atlasBindGroup = createBindGroup(_atlasView);
        if (_atlasBindGroup is null)
            throw new RenderException("wgpu failed to create glyph atlas bind group");
        _atlasX = 0;
        _atlasY = 0;
        _atlasRowHeight = 0;

        if (!_onScreen)
            ensurePipeline(WGPUTextureFormat_BGRA8Unorm);
    }

    private WGPUTexture createTexture(int width, int height,
            WGPUTextureFormat format, WGPUTextureUsage usage)
    {
        WGPUTextureDescriptor descriptor;
        descriptor.usage = usage;
        descriptor.dimension = WGPUTextureDimension_2D;
        descriptor.size.width = cast(uint) width;
        descriptor.size.height = cast(uint) height;
        descriptor.size.depthOrArrayLayers = 1;
        descriptor.format = format;
        descriptor.mipLevelCount = 1;
        descriptor.sampleCount = 1;
        return wgpuDeviceCreateTexture(_device, &descriptor);
    }

    private WGPUBindGroup createBindGroup(WGPUTextureView view)
    {
        WGPUBindGroupEntry[2] entries;
        entries[0].binding = 0;
        entries[0].textureView = view;
        entries[1].binding = 1;
        entries[1].sampler = _sampler;
        WGPUBindGroupDescriptor descriptor;
        descriptor.layout = _bindGroupLayout;
        descriptor.entryCount = 2;
        descriptor.entries = entries.ptr;
        return wgpuDeviceCreateBindGroup(_device, &descriptor);
    }

    private void ensurePipeline(WGPUTextureFormat format)
    {
        if (_pipeline !is null && _pipelineFormat == format)
            return;
        if (_pipeline !is null)
            wgpuRenderPipelineRelease(_pipeline);
        _pipeline = null;

        WGPUVertexAttribute[vertexAttributeCount] attributes;
        setupVertexAttributes(attributes);
        WGPUVertexBufferLayout bufferLayout;
        bufferLayout.stepMode = WGPUVertexStepMode_Vertex;
        bufferLayout.arrayStride = vertexStride;
        bufferLayout.attributeCount = vertexAttributeCount;
        bufferLayout.attributes = attributes.ptr;

        WGPUVertexState vertexState;
        __traits(getMember, vertexState, "module") = _shader;
        vertexState.entryPoint = stringView("vs_main");
        vertexState.bufferCount = 1;
        vertexState.buffers = &bufferLayout;

        WGPUBlendState blend;
        blend.color.operation = WGPUBlendOperation_Add;
        blend.color.srcFactor = WGPUBlendFactor_One;
        blend.color.dstFactor = WGPUBlendFactor_OneMinusSrcAlpha;
        blend.alpha.operation = WGPUBlendOperation_Add;
        blend.alpha.srcFactor = WGPUBlendFactor_One;
        blend.alpha.dstFactor = WGPUBlendFactor_OneMinusSrcAlpha;
        WGPUColorTargetState target;
        target.format = format;
        target.blend = &blend;
        target.writeMask = WGPUColorWriteMask_All;
        WGPUFragmentState fragmentState;
        __traits(getMember, fragmentState, "module") = _shader;
        fragmentState.entryPoint = stringView("fs_main");
        fragmentState.targetCount = 1;
        fragmentState.targets = &target;

        WGPUPrimitiveState primitive;
        primitive.topology = WGPUPrimitiveTopology_TriangleList;
        primitive.frontFace = WGPUFrontFace_CCW;
        primitive.cullMode = WGPUCullMode_None;

        WGPUMultisampleState multisample;
        multisample.count = 1;
        multisample.mask = 0xFFFFFFFF;

        WGPURenderPipelineDescriptor descriptor;
        descriptor.layout = _pipelineLayout;
        descriptor.vertex = vertexState;
        descriptor.fragment = &fragmentState;
        descriptor.primitive = primitive;
        descriptor.multisample = multisample;
        _pipeline = wgpuDeviceCreateRenderPipeline(_device, &descriptor);
        if (_pipeline is null)
            throw new RenderException("wgpuDeviceCreateRenderPipeline failed");
        _pipelineFormat = format;
    }

    private void configureSurfaceIfNeeded()
    {
        const int width = cast(int) _pixelSize.width;
        const int height = cast(int) _pixelSize.height;
        if (_surfaceWidth == width && _surfaceHeight == height)
            return;
        WGPUSurfaceConfiguration config;
        config.device = _device;
        config.format = _surfaceFormat;
        config.usage = WGPUTextureUsage_RenderAttachment;
        config.width = cast(uint) width;
        config.height = cast(uint) height;
        config.presentMode = _immediateSupported && (!_vsync || _liveResize)
            ? WGPUPresentMode_Immediate : WGPUPresentMode_Fifo;
        config.alphaMode = _alphaMode;
        wgpuSurfaceConfigure(_surface, &config);
        _surfaceWidth = width;
        _surfaceHeight = height;
    }

    private void ensureOffscreenTarget()
    {
        const int width = cast(int) _pixelSize.width;
        const int height = cast(int) _pixelSize.height;
        if (_targetTexture !is null && _targetWidth == width && _targetHeight == height)
            return;
        if (_targetView !is null)
            wgpuTextureViewRelease(_targetView);
        if (_targetTexture !is null)
            wgpuTextureRelease(_targetTexture);
        if (_readbackBuffer !is null)
            wgpuBufferRelease(_readbackBuffer);
        _targetView = null;
        _targetTexture = null;
        _readbackBuffer = null;

        _targetTexture = createTexture(width, height, WGPUTextureFormat_BGRA8Unorm,
                WGPUTextureUsage_RenderAttachment | WGPUTextureUsage_CopySrc);
        if (_targetTexture is null)
            throw new RenderException("wgpu failed to create offscreen target texture");
        _targetView = wgpuTextureCreateView(_targetTexture, null);
        if (_targetView is null)
            throw new RenderException("wgpu failed to create offscreen target view");
        _readbackBytesPerRow = alignUp(cast(uint) width * 4, 256);
        _readbackSize = _readbackBytesPerRow * cast(uint) height;
        WGPUBufferDescriptor bufferDescriptor;
        bufferDescriptor.size = _readbackSize;
        bufferDescriptor.usage = WGPUBufferUsage_CopyDst | WGPUBufferUsage_MapRead;
        bufferDescriptor.mappedAtCreation = false;
        _readbackBuffer = wgpuDeviceCreateBuffer(_device, &bufferDescriptor);
        if (_readbackBuffer is null)
            throw new RenderException("wgpu failed to create readback buffer");
        _targetWidth = width;
        _targetHeight = height;
        _pixels = new ubyte[](cast(ulong) width * height * 4);
    }

    private void ensureVertexBuffer(uint needed)
    {
        if (_vertexBuffer !is null && _vertexBufferSize >= needed)
            return;
        uint capacity = 4096;
        while (capacity < needed)
            capacity *= 2;
        WGPUBufferDescriptor descriptor;
        descriptor.size = capacity;
        descriptor.usage = WGPUBufferUsage_Vertex | WGPUBufferUsage_CopyDst;
        descriptor.mappedAtCreation = false;
        if (_vertexBuffer !is null)
            _retiredBuffers ~= _vertexBuffer;
        _vertexBuffer = wgpuDeviceCreateBuffer(_device, &descriptor);
        if (_vertexBuffer is null)
            throw new RenderException("wgpu failed to create vertex buffer");
        _vertexBufferSize = capacity;
    }

    private void readBackOffscreen()
    {
        cbMapStatus = cast(WGPUMapAsyncStatus) 0;
        WGPUBufferMapCallbackInfo mapInfo;
        mapInfo.callback = &onBufferMap;
        wgpuBufferMapAsync(_readbackBuffer, WGPUMapMode_Read, 0, _readbackSize, mapInfo);
        wgpuDevicePoll(_device, true, null);
        if (cbMapStatus != WGPUMapAsyncStatus_Success)
            throw new RenderException("wgpu buffer map failed");
        const auto mapped = cast(const(ubyte)*) wgpuBufferGetMappedRange(_readbackBuffer,
                0, _readbackSize);
        if (mapped is null)
            throw new RenderException("wgpu mapped range unavailable");
        const ulong rowBytes = cast(ulong) _targetWidth * 4;
        foreach (row; 0 .. _targetHeight)
        {
            const ulong source = cast(ulong) row * _readbackBytesPerRow;
            const ulong destination = cast(ulong) row * rowBytes;
            _pixels[destination .. destination + rowBytes] = mapped[source .. source + rowBytes];
        }
        wgpuBufferUnmap(_readbackBuffer);
        _hasFrame = true;
    }

    private void writeTextureRegion(WGPUTexture texture, int x, int y, int width,
            int height, const(ubyte)* data, uint bytesPerRow, uint rows)
    {
        WGPUTexelCopyTextureInfo destination;
        destination.texture = texture;
        destination.mipLevel = 0;
        destination.origin.x = cast(uint) x;
        destination.origin.y = cast(uint) y;
        destination.origin.z = 0;
        destination.aspect = WGPUTextureAspect_All;
        WGPUTexelCopyBufferLayout layout;
        layout.offset = 0;
        layout.bytesPerRow = bytesPerRow;
        layout.rowsPerImage = rows;
        WGPUExtent3D extent;
        extent.width = cast(uint) width;
        extent.height = cast(uint) height;
        extent.depthOrArrayLayers = 1;
        wgpuQueueWriteTexture(_queue, &destination, data,
                cast(ulong) bytesPerRow * rows, &layout, &extent);
    }

    // -----------------------------------------------------------------------
    // Geometry / vertex emission
    // -----------------------------------------------------------------------

    private void pushState()
    {
        _stateStack ~= State(_transform, _clip);
    }

    private static Rect intersectRect(Rect a, Rect b)
    {
        const double left = a.x > b.x ? a.x : b.x;
        const double top = a.y > b.y ? a.y : b.y;
        const double right = (a.x + a.width) < (b.x + b.width) ? a.x + a.width : b.x + b.width;
        const double bottom = (a.y + a.height) < (b.y + b.height) ? a.y + a.height : b.y + b.height;
        return Rect(left, top, right > left ? right - left : 0, bottom > top ? bottom - top : 0);
    }

    private static Rect transformRect(Rect rect, Mat2D transform)
    {
        const p0 = transform.apply(Vec2(rect.x, rect.y));
        const p1 = transform.apply(Vec2(rect.x + rect.width, rect.y));
        const p2 = transform.apply(Vec2(rect.x + rect.width, rect.y + rect.height));
        const p3 = transform.apply(Vec2(rect.x, rect.y + rect.height));
        double minX = p0.x, maxX = p0.x, minY = p0.y, maxY = p0.y;
        foreach (p; [p1, p2, p3])
        {
            if (p.x < minX)
                minX = p.x;
            if (p.x > maxX)
                maxX = p.x;
            if (p.y < minY)
                minY = p.y;
            if (p.y > maxY)
                maxY = p.y;
        }
        return Rect(minX, minY, maxX - minX, maxY - minY);
    }

    private struct Scissor
    {
        uint x, y, width, height;
    }

    private Scissor currentScissor() const
    {
        const double sx = _clip.x * _dpr;
        const double sy = _clip.y * _dpr;
        const double ex = (_clip.x + _clip.width) * _dpr;
        const double ey = (_clip.y + _clip.height) * _dpr;
        int x0 = cast(int) floor(sx);
        int y0 = cast(int) floor(sy);
        int x1 = cast(int) ceil(ex);
        int y1 = cast(int) ceil(ey);
        if (x0 < 0)
            x0 = 0;
        if (y0 < 0)
            y0 = 0;
        if (x1 > _pixelSize.width)
            x1 = cast(int) _pixelSize.width;
        if (y1 > _pixelSize.height)
            y1 = cast(int) _pixelSize.height;
        if (x1 <= x0 || y1 <= y0)
            return Scissor(0, 0, 0, 0);
        return Scissor(cast(uint) x0, cast(uint) y0, cast(uint)(x1 - x0), cast(uint)(y1 - y0));
    }

    private void addQuad(const ref Vertex[4] corners, TextureRef texture)
    {
        const scissor = currentScissor();
        if (scissor.width == 0 || scissor.height == 0)
            return;
        const uint first = cast(uint) _vertices.length;
        const Vertex[6] triangles = [
            corners[0], corners[1], corners[2], corners[0], corners[2], corners[3]
        ];
        _vertices ~= triangles[];
        if (_batches.length > 0)
        {
            auto previous = &_batches[$ - 1];
            if (previous.firstVertex + previous.vertexCount == first && previous.texture.kind == texture.kind
                    && previous.texture.imageId == texture.imageId && previous.scissorX == scissor.x
                    && previous.scissorY == scissor.y && previous.scissorWidth == scissor.width
                    && previous.scissorHeight == scissor.height)
            {
                previous.vertexCount += 6;
                return;
            }
        }
        _batches ~= Batch(first, 6, texture, scissor.x, scissor.y, scissor.width, scissor.height);
    }

    private Vec2 toClip(Vec2 worldPoint) const
    {
        const double x = worldPoint.x * _dpr / _pixelSize.width * 2.0 - 1.0;
        const double y = 1.0 - worldPoint.y * _dpr / _pixelSize.height * 2.0;
        return Vec2(x, y);
    }

    private void fillColorVertex(ref Vertex v, Color color)
    {
        v.c0r = color.r;
        v.c0g = color.g;
        v.c0b = color.b;
        v.c0a = color.a;
    }

    private void emitShape(const ref Rect rect, double radius, const ref Paint paint,
            bool stroke, double lineWidth)
    {
        if (rect.width <= 0 || rect.height <= 0)
            return;
        const double halfW = rect.width / 2;
        const double halfH = rect.height / 2;
        double r = radius;
        if (r < 0)
            r = 0;
        if (r > halfW)
            r = halfW;
        if (r > halfH)
            r = halfH;
        const double pad = (stroke ? lineWidth / 2 : 0) + 2.0;
        const double quadW = halfW + pad;
        const double quadH = halfH + pad;
        const Vec2 center = Vec2(rect.x + halfW, rect.y + halfH);

        Vertex base;
        base.boxHalfX = cast(float) halfW;
        base.boxHalfY = cast(float) halfH;
        base.radius = cast(float) r;
        base.strokeWidth = stroke ? cast(float) lineWidth : 0;
        base.mode = 0;
        int stopCount = 0;
        if (paint.kind == PaintKind.linearGradient && paint.stops.length >= 2)
        {
            const uint available = cast(uint) paint.stops.length;
            const uint count = available > 4 ? 4 : available;
            stopCount = cast(int) count;
            float[4] offsets = [1, 1, 1, 1];
            Color[4] colors;
            foreach (i; 0 .. count)
            {
                const uint index = count == available ? i : cast(uint) round(
                        cast(double) i * (available - 1) / (count - 1));
                offsets[i] = cast(float) paint.stops[index].offset;
                colors[i] = paint.stops[index].color;
            }
            base.s0 = offsets[0];
            base.s1 = offsets[1];
            base.s2 = offsets[2];
            base.s3 = offsets[3];
            base.c0r = colors[0].r;
            base.c0g = colors[0].g;
            base.c0b = colors[0].b;
            base.c0a = colors[0].a;
            base.c1r = colors[1].r;
            base.c1g = colors[1].g;
            base.c1b = colors[1].b;
            base.c1a = colors[1].a;
            base.c2r = colors[2].r;
            base.c2g = colors[2].g;
            base.c2b = colors[2].b;
            base.c2a = colors[2].a;
            base.c3r = colors[3].r;
            base.c3g = colors[3].g;
            base.c3b = colors[3].b;
            base.c3a = colors[3].a;
            const g0 = _transform.apply(paint.start);
            const g1 = _transform.apply(paint.end);
            base.g0x = cast(float) g0.x;
            base.g0y = cast(float) g0.y;
            base.g1x = cast(float) g1.x;
            base.g1y = cast(float) g1.y;
        }
        else
        {
            fillColorVertex(base, paint.color);
        }
        base.stopCount = cast(float) stopCount;

        Vertex[4] corners;
        const double[4] lx = [-quadW, quadW, quadW, -quadW];
        const double[4] ly = [-quadH, -quadH, quadH, quadH];
        foreach (i; 0 .. 4)
        {
            auto v = base;
            const Vec2 local = Vec2(lx[i], ly[i]);
            v.localX = cast(float) local.x;
            v.localY = cast(float) local.y;
            const world = _transform.apply(center + local);
            v.worldX = cast(float) world.x;
            v.worldY = cast(float) world.y;
            const clip = toClip(world);
            v.clipX = cast(float) clip.x;
            v.clipY = cast(float) clip.y;
            corners[i] = v;
        }
        addQuad(corners, TextureRef(TextureKind.dummy, 0));
    }

    private void emitText(const ref Command command)
    {
        const auto text = command.text;
        if (text.font is null)
            return;
        auto face = cast(FontFace) text.font;
        const double physicalSize = text.size * _dpr;
        foreach (glyph; text.glyphs)
        {
            const GlyphRegion* region = atlasGlyph(face, glyph.glyphId, physicalSize);
            if (region is null)
                continue;
            // Snap pen/baseline to the physical pixel grid (same policy as
            // the Cairo backend) so glyph texels map 1:1 to framebuffer pixels.
            const double penX = round((command.origin.x + glyph.x) * _dpr) / _dpr;
            const double penY = round((command.origin.y + glyph.y) * _dpr) / _dpr;
            const double x = penX + region.left / _dpr;
            const double y = penY - region.top / _dpr;
            const double w = region.width / _dpr;
            const double h = region.height / _dpr;
            const double[4] ux = [x, x + w, x + w, x];
            const double[4] uy = [y, y, y + h, y + h];
            const float[4] us = [region.u0, region.u1, region.u1, region.u0];
            const float[4] vs = [region.v0, region.v0, region.v1, region.v1];
            Vertex base;
            base.mode = 1;
            fillColorVertex(base, command.paint.color);
            Vertex[4] corners;
            foreach (i; 0 .. 4)
            {
                auto v = base;
                const world = _transform.apply(Vec2(ux[i], uy[i]));
                const clip = toClip(world);
                v.worldX = cast(float) world.x;
                v.worldY = cast(float) world.y;
                v.clipX = cast(float) clip.x;
                v.clipY = cast(float) clip.y;
                v.u = us[i];
                v.v = vs[i];
                corners[i] = v;
            }
            addQuad(corners, TextureRef(TextureKind.atlas, 0));
        }
    }

    private void emitImage(const ref Command command)
    {
        GpuImage* image;
        foreach (ref candidate; _images)
        {
            if (candidate.id == command.imageId)
            {
                image = &candidate;
                break;
            }
        }
        if (image is null)
            return;
        const src = command.srcRect;
        const dst = command.rect;
        if (src.width <= 0 || src.height <= 0 || dst.width <= 0 || dst.height <= 0)
            return;
        const float u0 = cast(float)(src.x / image.width);
        const float v0 = cast(float)(src.y / image.height);
        const float u1 = cast(float)((src.x + src.width) / image.width);
        const float v1 = cast(float)((src.y + src.height) / image.height);
        const double[4] ux = [dst.x, dst.x + dst.width, dst.x + dst.width, dst.x];
        const double[4] uy = [
            dst.y, dst.y, dst.y + dst.height, dst.y + dst.height
        ];
        const float[4] us = [u0, u1, u1, u0];
        const float[4] vs = [v0, v0, v1, v1];
        Vertex base;
        base.mode = 2;
        fillColorVertex(base, Color(1, 1, 1, command.paint.color.a));
        Vertex[4] corners;
        foreach (i; 0 .. 4)
        {
            auto v = base;
            const world = _transform.apply(Vec2(ux[i], uy[i]));
            const clip = toClip(world);
            v.worldX = cast(float) world.x;
            v.worldY = cast(float) world.y;
            v.clipX = cast(float) clip.x;
            v.clipY = cast(float) clip.y;
            v.u = us[i];
            v.v = vs[i];
            corners[i] = v;
        }
        addQuad(corners, TextureRef(TextureKind.image, image.id));
    }

    /// Clears cached glyph regions and restarts atlas packing; existing atlas
    /// pixels become unused. Called automatically when the atlas fills.
    void resetGlyphAtlas()
    {
        _glyphRegions = null;
        _atlasX = 0;
        _atlasY = 0;
        _atlasRowHeight = 0;
        _atlasResetCount++;
    }

    /// Number of times the glyph atlas was reset manually or on overflow.
    @property ulong atlasResetCount() const
    {
        return _atlasResetCount;
    }

    private GlyphRegion* atlasGlyph(FontFace face, uint glyphId, double physicalSize)
    {
        const int pixelHeight = physicalSize >= 1 ? cast(int)(physicalSize + 0.5) : 1;
        const GlyphKey key = GlyphKey(face.cacheId, pixelHeight, glyphId);
        if (auto existing = key in _glyphRegions)
            return existing.width > 0 ? existing : null;

        const GlyphBitmap bitmap = face.rasterizeGlyph(glyphId, physicalSize);
        if (bitmap.width <= 0 || bitmap.height <= 0 || bitmap.coverage.length == 0)
        {
            // Remember blank glyphs such as spaces, too.
            _glyphRegions[key] = GlyphRegion.init;
            return null;
        }
        const int gw = bitmap.width + 2;
        const int gh = bitmap.height + 2;
        if (_atlasX + gw > atlasSize)
        {
            _atlasX = 0;
            _atlasY += _atlasRowHeight;
            _atlasRowHeight = 0;
        }
        if (_atlasY + gh > atlasSize)
        {
            resetGlyphAtlas();
            if (_atlasX + gw > atlasSize || _atlasY + gh > atlasSize)
                throw new RenderException("wgpu glyph atlas is full");
        }
        const uint pitch = alignUp(cast(uint) gw, 256);
        ubyte[] staged = new ubyte[](cast(ulong) pitch * gh);
        foreach (row; 0 .. bitmap.height)
        {
            const ulong source = cast(ulong) row * bitmap.width;
            const ulong destination = cast(ulong)(row + 1) * pitch + 1;
            staged[destination .. destination + bitmap.width] = bitmap
                .coverage[source .. source + bitmap.width];
        }
        writeTextureRegion(_atlasTexture, _atlasX, _atlasY, gw, gh,
                staged.ptr, pitch, cast(uint) gh);
        GlyphRegion region;
        const float inv = 1.0f / atlasSize;
        region.u0 = (_atlasX + 1) * inv;
        region.v0 = (_atlasY + 1) * inv;
        region.u1 = (_atlasX + 1 + bitmap.width) * inv;
        region.v1 = (_atlasY + 1 + bitmap.height) * inv;
        region.left = bitmap.left;
        region.top = bitmap.top;
        region.width = bitmap.width;
        region.height = bitmap.height;
        _atlasX += gw;
        if (gh > _atlasRowHeight)
            _atlasRowHeight = gh;
        _glyphRegions[key] = region;
        return key in _glyphRegions;
    }

    private WGPUBindGroup bindGroupFor(TextureRef textureRef)
    {
        final switch (textureRef.kind)
        {
        case TextureKind.dummy:
            return _dummyBindGroup;
        case TextureKind.atlas:
            return _atlasBindGroup;
        case TextureKind.image:
            foreach (image; _images)
            {
                if (image.id == textureRef.imageId)
                    return image.bindGroup;
            }
            return null;
        }
    }
}

unittest
{
    import dgui.color : Color;
    import dgui.geometry : Vec2;
    import dgui.text : shapeText, TextStyle;

    // Blank glyphs are cached like all others, and frames of changing size
    // work during a live resize.
    auto renderer = new GpuRenderer();
    scope (exit)
        renderer.close();
    auto font = FontFace.load("tests/fonts/DejaVuSans.ttf");
    DisplayList list;
    list.drawText(shapeText(TextStyle.make(font, 14), "a b"), Vec2(2, 2),
            Paint.solid(Color.black));
    renderer.setLiveResize(true);
    renderer.setLiveResize(true);
    foreach (width; [80, 60, 100])
    {
        renderer.beginFrame(Size(width, 40), 1);
        renderer.draw(list);
        renderer.endFrame();
        assert(renderer.framePixels.length == width * 40 * 4);
        assert(renderer._glyphRegions.length == 3);
    }
    renderer.setLiveResize(false);
}
