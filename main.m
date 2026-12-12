#import <math.h>
#import <AVFoundation/AVFoundation.h>
#import "bridge.h"
#import "host.h"
#import <stdatomic.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <MetalKit/MetalKit.h>
#import <GameController/GameController.h>
#import <CoreHaptics/CoreHaptics.h>

@interface Probe : UIResponder <UIApplicationDelegate, MTKViewDelegate>
@property (strong) UIWindow *window;
@property (strong) MTKView *view;
@property (strong) UILabel *status;
@property (strong) CADisplayLink *poll;
@property (strong) id<MTLCommandQueue> queue;
@property (strong) id<MTLRenderPipelineState> pipeline;
@property (strong) GCController *pad;
@property (strong) CHHapticEngine *engine;
@property (strong) id<CHHapticPatternPlayer> player;
@property (strong) NSString *haptic;
@property NSUInteger frames, resumes;
@property (strong) UIButton *touchButton;
@property (strong) AVAudioEngine *audioEngine;
@property (strong) AVAudioSourceNode *audioSource;
@property (copy) NSString *audioStatus;
@property BOOL toneEnabled;
- (void)syncAudio;
- (void)audioInterrupted:(NSNotification *)note;
@end

@implementation Probe {
    ProbeState _state;
    HostIO _host;
    MockHost _mock;
    _Atomic uint64_t _audioUnderruns;
}
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    if (host_init(&_host, mock_callbacks, &_mock)) return NO;
    self.toneEnabled = YES;
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *root = [UIViewController new];
    self.window.rootViewController = root;
    self.view = [[MTKView alloc] initWithFrame:root.view.bounds device:MTLCreateSystemDefaultDevice()];
    self.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.view.clearColor = MTLClearColorMake(.015,.03,.055,1);
    self.view.preferredFramesPerSecond = 60;
    self.queue = [self.view.device newCommandQueue];
    NSError *error = nil;
    NSURL *shaderURL = [NSBundle.mainBundle URLForResource:@"default" withExtension:@"metallib"];
    id<MTLLibrary> library = shaderURL ? [self.view.device newLibraryWithURL:shaderURL error:&error] : nil;
    MTLRenderPipelineDescriptor *desc = [MTLRenderPipelineDescriptor new];
    desc.vertexFunction = [library newFunctionWithName:@"vs"];
    desc.fragmentFunction = [library newFunctionWithName:@"fs"];
    desc.colorAttachments[0].pixelFormat = self.view.colorPixelFormat;
    if (library) self.pipeline = [self.view.device newRenderPipelineStateWithDescriptor:desc error:&error];
    if (error) NSLog(@"Metal: %@", error);
    self.view.delegate = self;
    [root.view addSubview:self.view];
    self.status = [UILabel new];
    self.status.translatesAutoresizingMaskIntoConstraints = NO;
    self.status.numberOfLines = 0;
    self.status.textColor = UIColor.whiteColor;
    self.status.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.status.backgroundColor = [UIColor colorWithWhite:0 alpha:.78];
    [root.view addSubview:self.status];
    [NSLayoutConstraint activateConstraints:@[
        [self.status.leadingAnchor constraintEqualToAnchor:root.view.safeAreaLayoutGuide.leadingAnchor constant:12],
        [self.status.trailingAnchor constraintLessThanOrEqualToAnchor:root.view.safeAreaLayoutGuide.trailingAnchor constant:-12],
        [self.status.topAnchor constraintEqualToAnchor:root.view.safeAreaLayoutGuide.topAnchor constant:8]
    ]];
    self.touchButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.touchButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.touchButton setTitle:@"Touch A" forState:UIControlStateNormal];
    self.touchButton.backgroundColor = UIColor.whiteColor;
    [self.touchButton addTarget:self action:@selector(toggleTone) forControlEvents:UIControlEventTouchUpInside];
    [root.view addSubview:self.touchButton];
    [NSLayoutConstraint activateConstraints:@[
        [self.touchButton.trailingAnchor constraintEqualToAnchor:root.view.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [self.touchButton.bottomAnchor constraintEqualToAnchor:root.view.safeAreaLayoutGuide.bottomAnchor constant:-16],
        [self.touchButton.widthAnchor constraintEqualToConstant:88],
        [self.touchButton.heightAnchor constraintEqualToConstant:48]
    ]];
    self.audioEngine = [AVAudioEngine new];
    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:HOST_SAMPLE_RATE channels:1];
    HostIO *io = &_host;
    _Atomic uint64_t *underruns = &_audioUnderruns;
    self.audioSource = [[AVAudioSourceNode alloc] initWithFormat:format
        renderBlock:^OSStatus(BOOL *silence, const AudioTimeStamp *stamp,
                             AVAudioFrameCount frames, AudioBufferList *buffers) {
            size_t copied = host_pcm_read(io, buffers->mBuffers[0].mData, frames);
            *silence = copied == 0;
            if (copied < frames) atomic_fetch_add_explicit(underruns, 1, memory_order_relaxed);
            return noErr;
        }];
    [self.audioEngine attachNode:self.audioSource];
    [self.audioEngine connect:self.audioSource to:self.audioEngine.mainMixerNode format:format];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(audioInterrupted:)
        name:AVAudioSessionInterruptionNotification object:AVAudioSession.sharedInstance];
    self.poll = [CADisplayLink displayLinkWithTarget:self selector:@selector(update:)];
    [self.poll addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [self.window makeKeyAndVisible];
    return YES;
}
- (void)toggleTone {
    self.toneEnabled = !self.toneEnabled;
    [self syncAudio];
}
- (void)syncAudio {
    [self.audioEngine stop];
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (!probe_audio_allowed(_state) || !self.toneEnabled) {
        [session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
        self.audioStatus = self.toneEnabled ? @"paused" : @"off";
        return;
    }
    NSError *error = nil;
    if (![session setCategory:AVAudioSessionCategoryAmbient error:&error] ||
        ![session setActive:YES error:&error] || ![self.audioEngine startAndReturnError:&error]) {
        self.audioStatus = error.localizedDescription ?: @"unavailable";
        [session setActive:NO error:nil];
        return;
    }
    self.audioStatus = @"PCM active";
}
- (void)audioInterrupted:(NSNotification *)note {
    BOOL began = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] ==
        AVAudioSessionInterruptionTypeBegan;
    BOOL shouldResume = ([note.userInfo[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue] &
        AVAudioSessionInterruptionOptionShouldResume) != 0;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_state.interrupted = began;
        if (!began && !shouldResume) self.toneEnabled = NO;
        [self syncAudio];
    });
}
- (void)prepareHaptics {
    [self.engine stopWithCompletionHandler:nil];
    self.engine = nil;
    self.player = nil;
    self.haptic = @"unsupported";
    if (!self.pad.haptics) return;
    NSString *locality = [self.pad.haptics.supportedLocalities containsObject:GCHapticsLocalityDefault]
        ? GCHapticsLocalityDefault : self.pad.haptics.supportedLocalities.anyObject;
    if (!locality) return;
    self.engine = [self.pad.haptics createEngineWithLocality:locality];
    NSError *error = nil;
    CHHapticEvent *pulse = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticTransient
        parameters:@[[[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity value:.65]]
        relativeTime:0];
    CHHapticPattern *pattern = [[CHHapticPattern alloc] initWithEvents:@[pulse] parameters:@[] error:&error];
    if (pattern && [self.engine startAndReturnError:&error]) {
        self.player = [self.engine createPlayerWithPattern:pattern error:&error];
    }
    self.haptic = self.player ? @"ready" : (error.localizedDescription ?: @"engine unavailable");
}
- (void)applicationWillResignActive:(UIApplication *)app {
    probe_activity(&_state, false);
    host_set_active(&_host, false);
    [self syncAudio];
    self.poll.paused = YES;
    self.view.paused = YES;
    [self.engine stopWithCompletionHandler:nil];
}
- (void)applicationDidBecomeActive:(UIApplication *)app {
    self.resumes++;
    probe_activity(&_state, true);
    host_set_active(&_host, true);
    [self syncAudio];
    probe_controller(&_state, self.pad.extendedGamepad != nil, self.pad.extendedGamepad.buttonA.isPressed);
    [self prepareHaptics];
    self.poll.paused = NO;
    self.view.paused = NO;
}
- (void)update:(CADisplayLink *)link {
    if (self.pad != GCController.controllers.firstObject) {
        self.pad = GCController.controllers.firstObject;
        probe_controller(&_state, self.pad.extendedGamepad != nil, self.pad.extendedGamepad.buttonA.isPressed);
        [self prepareHaptics];
    }
    GCExtendedGamepad *pad = self.pad.extendedGamepad;
    host_set_input(&_host, (HostInput){pad.leftThumbstick.xAxis.value,
        pad.rightTrigger.value, pad.leftTrigger.value});
    self.touchButton.hidden = !probe_touch_visible(_state);
    if (probe_button(&_state, pad.buttonA.isPressed)) {
        [self toggleTone];
        if (self.player) {
            NSError *error = nil;
            self.haptic = [self.player startAtTime:CHHapticTimeImmediate error:&error]
                ? @"pulse submitted" : (error.localizedDescription ?: @"pulse failed");
        }
    }
    CGSize size = self.view.drawableSize;
    self.status.text = [NSString stringWithFormat:
        @"Metal %@ | %.0f×%.0f | presented %lu | activations %lu\n"
        "3D full screen | HUD 16:9 | ticks %llu | PCM underruns %llu\n"
        "%@ | L %.2f %.2f R %.2f %.2f | A %d B %d X %d Y %d\n"
        "D-pad %.0f %.0f | triggers %.2f %.2f | shoulders %d %d\n"
        "A: audio toggle and controller haptics · %@ | audio %@",
        self.pipeline ? @"ready" : @"failed", size.width,size.height,
        (unsigned long)self.frames,(unsigned long)self.resumes,
        (unsigned long long)_mock.ticks,(unsigned long long)atomic_load_explicit(&_audioUnderruns,memory_order_relaxed),self.pad.vendorName ?: @"No controller",
        pad.leftThumbstick.xAxis.value,pad.leftThumbstick.yAxis.value,
        pad.rightThumbstick.xAxis.value,pad.rightThumbstick.yAxis.value,
        pad.buttonA.isPressed,pad.buttonB.isPressed,pad.buttonX.isPressed,pad.buttonY.isPressed,
        pad.dpad.xAxis.value,pad.dpad.yAxis.value,pad.leftTrigger.value,pad.rightTrigger.value,
        pad.leftShoulder.isPressed,pad.rightShoulder.isPressed,self.haptic ?: @"pending", self.audioStatus ?: @"off"];
}
- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {}
- (void)drawInMTKView:(MTKView *)view {
    MTLRenderPassDescriptor *pass = view.currentRenderPassDescriptor;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    CGSize size = view.drawableSize;
    if (!pass || !drawable || !self.pipeline || size.height <= 0 || size.width <= 0) return;
    HostFrame frame;
    if (!host_advance(&_host, CACurrentMediaTime(), &frame)) return;
    ProbeRect hud = probe_fit(size.width, size.height, 16.0/9.0);
    HostLayer layers[] = {frame.scene, frame.hud};
    MTLViewport viewports[] = {{0,0,size.width,size.height,0,1},
                               {hud.x,hud.y,hud.width,hud.height,0,1}};
    id<MTLCommandBuffer> cmd = [self.queue commandBuffer];
    id<MTLRenderCommandEncoder> enc = [cmd renderCommandEncoderWithDescriptor:pass];
    [enc setRenderPipelineState:self.pipeline];
    for (NSUInteger i = 0; i < 2; i++) {
        HostLayer layer = layers[i];
        if (!layer.vertices || !layer.count || layer.count % 3 ||
            layer.count > NSUIntegerMax / sizeof(HostVertex)) continue;
        id<MTLBuffer> buffer = [view.device newBufferWithBytes:layer.vertices
            length:layer.count * sizeof(HostVertex) options:MTLResourceStorageModeShared];
        if (!buffer) continue;
        [enc setViewport:viewports[i]];
        [enc setVertexBuffer:buffer offset:0 atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:layer.count];
    }
    [enc endEncoding];
    [drawable addPresentedHandler:^(id<MTLDrawable> shown) {
        if (shown.presentedTime > 0) dispatch_async(dispatch_get_main_queue(), ^{ self.frames++; });
    }];
    [cmd presentDrawable:drawable];
    [cmd commit];
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(Probe.class)); }
}
