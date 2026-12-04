#define main wallpaperMain
#import "../live-wallpaper.m"
#undef main
#include <assert.h>

// These stand-ins let the real delegate receive notifications without a GUI.
@interface TestWindow : NSObject
@end
@implementation TestWindow
- (BOOL)isVisible { return YES; }
- (NSWindowOcclusionState)occlusionState { return NSWindowOcclusionStateVisible; }
@end

@interface TestPlayer : NSObject
@property(nonatomic) int playCalls;
@property(nonatomic) AVPlayerTimeControlStatus timeControlStatus;
@end
@implementation TestPlayer
- (CMTime)currentTime { return kCMTimeZero; }
- (void)play {
    self.playCalls++;
    self.timeControlStatus = AVPlayerTimeControlStatusPlaying;
}
- (void)pause { self.timeControlStatus = AVPlayerTimeControlStatusPaused; }
@end

@interface TestLooper : NSObject
@property(nonatomic) NSInteger loopCount;
@end
@implementation TestLooper
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        const char *path = "tests/fixtures/black.mp4";
        NSURL *url = [NSURL fileURLWithPath:@(path)];
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
        assert(validateVideoAsset(asset, path) == 0);

        TestPlayer *player = [TestPlayer new];
        TestLooper *looper = [TestLooper new];
        AppDelegate *delegate = [AppDelegate new];
        delegate.window = (id)[TestWindow new];
        delegate.player = (id)player;
        delegate.looper = (id)looper;
        delegate.targetScreenAttached = YES;
        delegate.sessionActive = YES;
        delegate.systemAwake = YES;
        delegate.screensAwake = YES;
        NSNotificationCenter *events = [NSNotificationCenter new];
        [delegate installLifecycleObservers:events];
        [delegate reevaluatePlayback:@"test"];
        assert(delegate.playbackActive && player.playCalls == 1);

        [events postNotificationName:NSWorkspaceScreensDidSleepNotification object:nil];
        [events postNotificationName:NSWorkspaceWillSleepNotification object:nil];
        [events postNotificationName:NSWorkspaceDidWakeNotification object:nil];
        assert(!delegate.playbackActive);
        [events postNotificationName:NSWorkspaceScreensDidWakeNotification object:nil];
        assert(delegate.playbackActive && player.playCalls == 2);

        // The next loop can reach exactly the same timestamp between samples.
        looper.loopCount++;
        [delegate watchdogTick];
        assert(delegate.stallStrikes == 0);
        [player pause];
        [delegate watchdogTick];
        assert(delegate.stallStrikes == 1 && player.playCalls == 3);
        looper.loopCount++;
        [delegate watchdogTick];
        assert(delegate.stallStrikes == 0);
        if (argc == 2 && strcmp(argv[1], "stall") == 0) {
            [delegate watchdogTick];
            [delegate watchdogTick];
            return 1;
        }
    }
    return 0;
}
