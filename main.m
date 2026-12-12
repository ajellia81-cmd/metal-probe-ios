#import <math.h>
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
@property BOOL pressed;
@end

@implementation Probe
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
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
    self.poll = [CADisplayLink displayLinkWithTarget:self selector:@selector(update:)];
    [self.poll addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [self.window makeKeyAndVisible];
    return YES;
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
    self.poll.paused = YES;
    self.view.paused = YES;
    [self.engine stopWithCompletionHandler:nil];
}
- (void)applicationDidBecomeActive:(UIApplication *)app {
    self.resumes++;
    self.pressed = self.pad.extendedGamepad.buttonA.isPressed;
    [self prepareHaptics];
    self.poll.paused = NO;
    self.view.paused = NO;
}
- (void)update:(CADisplayLink *)link {
    if (self.pad != GCController.controllers.firstObject) {
        self.pad = GCController.controllers.firstObject;
        self.pressed = self.pad.extendedGamepad.buttonA.isPressed;
        [self prepareHaptics];
    }
    GCExtendedGamepad *pad = self.pad.extendedGamepad;
    if (pad.buttonA.isPressed && !self.pressed && self.player) {
        NSError *error = nil;
        self.haptic = [self.player startAtTime:CHHapticTimeImmediate error:&error]
            ? @"pulse submitted" : (error.localizedDescription ?: @"pulse failed");
    }
    self.pressed = pad.buttonA.isPressed;
    CGSize size = self.view.drawableSize;
    self.status.text = [NSString stringWithFormat:
        @"Metal %@ | %.0f×%.0f | presented %lu | activations %lu\n"
        "Cyan 16:9 frame and square | violet full-width guides\n"
        "%@ | L %.2f %.2f R %.2f %.2f | A %d B %d X %d Y %d\n"
        "D-pad %.0f %.0f | triggers %.2f %.2f | shoulders %d %d\n"
        "A: controller haptics · %@",
        self.pipeline ? @"ready" : @"failed", size.width,size.height,
        (unsigned long)self.frames,(unsigned long)self.resumes,self.pad.vendorName ?: @"No controller",
        pad.leftThumbstick.xAxis.value,pad.leftThumbstick.yAxis.value,
        pad.rightThumbstick.xAxis.value,pad.rightThumbstick.yAxis.value,
        pad.buttonA.isPressed,pad.buttonB.isPressed,pad.buttonX.isPressed,pad.buttonY.isPressed,
        pad.dpad.xAxis.value,pad.dpad.yAxis.value,pad.leftTrigger.value,pad.rightTrigger.value,
        pad.leftShoulder.isPressed,pad.rightShoulder.isPressed,self.haptic ?: @"pending"];
}
- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {}
- (void)drawInMTKView:(MTKView *)view {
    MTLRenderPassDescriptor *pass = view.currentRenderPassDescriptor;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    CGSize size = view.drawableSize;
    if (!pass || !drawable || !self.pipeline || size.height <= 0 || size.width <= 0) return;
    float ratio = size.width/size.height;
    float w = fminf(1, (16.0f/9.0f)/ratio)*.94f, h = w*ratio/(16.0f/9.0f);
    float s = .16f/ratio;
    float outline[][2] = {{-w,-h},{w,-h},{w,h},{-w,h},{-w,-h}};
    float square[][2] = {{-s,-.16f},{s,-.16f},{s,.16f},{-s,.16f},{-s,-.16f}};
    float guides[][2] = {{-.99f,-.45f},{.99f,-.45f},{-.99f,.45f},{.99f,.45f}};
    float cyan[] = {.2,.9,1,1}, violet[] = {.74,.42,1,1};
    id<MTLCommandBuffer> cmd = [self.queue commandBuffer];
    id<MTLRenderCommandEncoder> enc = [cmd renderCommandEncoderWithDescriptor:pass];
    [enc setRenderPipelineState:self.pipeline];
    [enc setFragmentBytes:violet length:sizeof(violet) atIndex:0];
    [enc setVertexBytes:guides length:sizeof(guides) atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeLine vertexStart:0 vertexCount:4];
    [enc setFragmentBytes:cyan length:sizeof(cyan) atIndex:0];
    [enc setVertexBytes:outline length:sizeof(outline) atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeLineStrip vertexStart:0 vertexCount:5];
    [enc setVertexBytes:square length:sizeof(square) atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeLineStrip vertexStart:0 vertexCount:5];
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
