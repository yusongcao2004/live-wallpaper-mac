// live-wallpaper v2 plays a video on one macOS desktop screen.
//
// Build:
//   clang -fobjc-arc -O2 -Wall -Wextra -Werror \
//     -framework AppKit -framework AVFoundation \
//     -framework QuartzCore -framework CoreGraphics \
//     -framework CoreMedia \
//     -o live-wallpaper live-wallpaper.m
//
// Usage: live-wallpaper <video-file> [screen-index]

#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <sysexits.h>
#include <sys/stat.h>
#include <unistd.h>

@interface PlayerView : NSView
@property(nonatomic, strong) AVPlayerLayer *playerLayer;
@end

@implementation PlayerView

- (instancetype)initWithPlayer:(AVPlayer *)player {
    self = [super initWithFrame:NSZeroRect];
    if (self) {
        self.wantsLayer = YES;
        self.layerContentsRedrawPolicy =
            NSViewLayerContentsRedrawNever;
        self.layer.opaque = YES;
        _playerLayer =
            [AVPlayerLayer playerLayerWithPlayer:player];
        _playerLayer.opaque = YES;
        _playerLayer.videoGravity =
            AVLayerVideoGravityResizeAspectFill;
        [self.layer addSublayer:_playerLayer];
    }
    return self;
}

- (BOOL)isOpaque {
    return YES;
}

- (void)layout {
    [super layout];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.playerLayer.frame = self.bounds;
    [CATransaction commit];
}

@end

@interface AppDelegate : NSObject <NSApplicationDelegate>
@property(nonatomic, strong) AVURLAsset *videoAsset;
@property(nonatomic, assign) NSUInteger screenIndex;
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic, strong) AVQueuePlayer *player;
@property(nonatomic, strong) AVPlayerLooper *looper;
@property(nonatomic, assign) CMTime lastWatchdogTime;
@property(nonatomic, assign) NSInteger lastLoopCount;
@property(nonatomic, assign) int stallStrikes;
@property(nonatomic, assign) BOOL targetScreenAttached;
@property(nonatomic, assign) BOOL playbackActive;
@property(nonatomic, assign) BOOL sessionActive;
@property(nonatomic, assign) BOOL systemAwake;
@property(nonatomic, assign) BOOL screensAwake;
@end

@implementation AppDelegate

- (void)setPlaybackActive:(BOOL)active
                   reason:(NSString *)reason {
    if (self.playbackActive == active)
        return;
    self.playbackActive = active;
    self.stallStrikes = 0;
    self.lastWatchdogTime = self.player.currentTime;
    self.lastLoopCount = self.looper.loopCount;
    if (active) {
        [self.player play];
        printf("play (%s)\n", reason.UTF8String);
    } else {
        [self.player pause];
        printf("pause (%s)\n", reason.UTF8String);
    }
    fflush(stdout);
}

- (void)reevaluatePlayback:(NSString *)reason {
    BOOL visible =
        self.window.visible &&
        ((self.window.occlusionState &
          NSWindowOcclusionStateVisible) != 0);
    BOOL shouldPlay =
        self.targetScreenAttached &&
        self.sessionActive &&
        self.systemAwake &&
        self.screensAwake &&
        visible;
    [self setPlaybackActive:shouldPlay reason:reason];
}

- (void)updatePlacement {
    NSArray<NSScreen *> *screens = NSScreen.screens;
    if (self.screenIndex < screens.count) {
        NSScreen *screen = screens[self.screenIndex];
        self.targetScreenAttached = YES;
        [self.window setFrame:screen.frame display:NO];
        if (!self.window.visible) {
            [self.window orderFrontRegardless];
            printf("placed on screen %lu: %dx%d scale=%.0f\n",
                   (unsigned long)self.screenIndex,
                   (int)screen.frame.size.width,
                   (int)screen.frame.size.height,
                   screen.backingScaleFactor);
            fflush(stdout);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self reevaluatePlayback:@"placement"];
        });
    } else {
        self.targetScreenAttached = NO;
        [self setPlaybackActive:NO reason:@"screen detached"];
        if (self.window.visible)
            [self.window orderOut:nil];
        fprintf(stderr,
                "screen %lu detached; waiting for return\n",
                (unsigned long)self.screenIndex);
        fflush(stderr);
    }
}

- (void)watchdogTick {
    if (!self.playbackActive) {
        self.lastWatchdogTime = self.player.currentTime;
        self.stallStrikes = 0;
        return;
    }

    CMTime now = self.player.currentTime;
    NSInteger loopCount = self.looper.loopCount;
    BOOL advancing =
        CMTimeCompare(now, self.lastWatchdogTime) != 0 ||
        loopCount != self.lastLoopCount;
    self.lastWatchdogTime = now;
    self.lastLoopCount = loopCount;
    if (advancing) {
        if (self.player.timeControlStatus !=
            AVPlayerTimeControlStatusPlaying) {
            [self.player play];
        }
        self.stallStrikes = 0;
        return;
    }

    ++self.stallStrikes;
    fprintf(stderr,
            "watchdog: visible playback stalled (strike %d)\n",
            self.stallStrikes);
    fflush(stderr);
    if (self.stallStrikes == 1) {
        [self.player play];
    } else {
        fprintf(stderr,
                "watchdog: still stalled; exiting for launchd restart\n");
        fflush(stderr);
        exit(5);
    }
}

- (void)installLifecycleObservers:(NSNotificationCenter *)workspaceCenter {
    __weak typeof(self) weakSelf = self;
    NSNotificationCenter *center =
        NSNotificationCenter.defaultCenter;
    [center
        addObserverForName:
            NSApplicationDidChangeScreenParametersNotification
        object:nil
        queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            (void)note;
            [weakSelf updatePlacement];
        }];
    [center
        addObserverForName:
            NSWindowDidChangeOcclusionStateNotification
        object:self.window
        queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            (void)note;
            [weakSelf reevaluatePlayback:@"occlusion"];
        }];

    [workspaceCenter
        addObserverForName:NSWorkspaceWillSleepNotification
        object:nil
        queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            (void)note;
            weakSelf.systemAwake = NO;
            [weakSelf reevaluatePlayback:@"system sleep"];
        }];
    [workspaceCenter
        addObserverForName:NSWorkspaceScreensDidSleepNotification
        object:nil
        queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            (void)note;
            weakSelf.screensAwake = NO;
            [weakSelf reevaluatePlayback:@"screens sleep"];
        }];
    [workspaceCenter
        addObserverForName:NSWorkspaceDidWakeNotification
        object:nil
        queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            (void)note;
            weakSelf.systemAwake = YES;
            [weakSelf reevaluatePlayback:@"system wake"];
        }];
    [workspaceCenter
        addObserverForName:NSWorkspaceScreensDidWakeNotification
        object:nil
        queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            (void)note;
            weakSelf.screensAwake = YES;
            [weakSelf reevaluatePlayback:@"screens wake"];
        }];
    [workspaceCenter
        addObserverForName:
            NSWorkspaceSessionDidResignActiveNotification
        object:nil
        queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            (void)note;
            weakSelf.sessionActive = NO;
            [weakSelf reevaluatePlayback:@"session inactive"];
        }];
    [workspaceCenter
        addObserverForName:
            NSWorkspaceSessionDidBecomeActiveNotification
        object:nil
        queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            (void)note;
            weakSelf.sessionActive = YES;
            [weakSelf reevaluatePlayback:@"session active"];
        }];
}

- (void)applicationDidFinishLaunching:
    (NSNotification *)notification {
    (void)notification;
    AVQueuePlayer *player = [AVQueuePlayer new];
    player.muted = YES;
    player.preventsDisplaySleepDuringVideoPlayback = NO;
    AVPlayerItem *item =
        [AVPlayerItem playerItemWithAsset:self.videoAsset];
    self.looper =
        [AVPlayerLooper playerLooperWithPlayer:player
                                  templateItem:item];
    self.player = player;

    NSWindow *window = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, 100, 100)
                  styleMask:NSWindowStyleMaskBorderless
                    backing:NSBackingStoreBuffered
                      defer:NO];
    window.level =
        CGWindowLevelForKey(kCGDesktopWindowLevelKey);
    window.opaque = YES;
    window.backgroundColor = NSColor.blackColor;
    window.hasShadow = NO;
    window.ignoresMouseEvents = YES;
    window.releasedWhenClosed = NO;
    window.collectionBehavior =
        NSWindowCollectionBehaviorCanJoinAllSpaces |
        NSWindowCollectionBehaviorStationary |
        NSWindowCollectionBehaviorIgnoresCycle;
    window.contentView =
        [[PlayerView alloc] initWithPlayer:player];
    self.window = window;

    self.sessionActive = YES;
    self.systemAwake = YES;
    self.screensAwake = YES;
    self.lastWatchdogTime = kCMTimeInvalid;
    [self installLifecycleObservers:NSWorkspace.sharedWorkspace.notificationCenter];
    [self updatePlacement];

    NSTimer *watchdog =
        [NSTimer timerWithTimeInterval:30.0
                               repeats:YES
                                 block:^(NSTimer *timer) {
        (void)timer;
        [self watchdogTick];
    }];
    [NSRunLoop.mainRunLoop
        addTimer:watchdog
        forMode:NSRunLoopCommonModes];

    printf("live-wallpaper v2 started, target screen %lu, "
           "video: %s\n",
           (unsigned long)self.screenIndex,
           self.videoAsset.URL.lastPathComponent.UTF8String);
    fflush(stdout);
}

@end

static int validateVideoAsset(AVAsset *asset, const char *path) {
    CMTime duration = asset.duration;
    if (!CMTIME_IS_NUMERIC(duration) || CMTimeCompare(duration, kCMTimeZero) <= 0) {
        fprintf(stderr, "video has no positive duration: %s\n", path);
        return EX_DATAERR;
    }
    if (asset.playable) {
        for (AVAssetTrack *track in asset.tracks) {
            if ([track.mediaType isEqualToString:AVMediaTypeVideo] && track.playable)
                return 0;
        }
    }
    fprintf(stderr, "expected a playable video track: %s\n", path);
    return EX_DATAERR;
}

static int runPlayer(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 2 || argc > 3) {
            fprintf(stderr,
                    "usage: live-wallpaper <video-file> "
                    "[screen-index]\n");
            return EX_USAGE;
        }
        NSUInteger screenIndex = 0;
        if (argc == 3) {
            const char *number = argv[2];
            char *end;
            errno = 0;
            screenIndex = strtoul(number, &end, 10);
            if (*number < '0' || *number > '9' || *end != '\0' ||
                errno == ERANGE) {
                fprintf(stderr, "invalid screen index: expected a nonnegative decimal integer\n");
                return EX_USAGE;
            }
        }

        NSString *path = [NSString stringWithUTF8String:argv[1]];
        if (path.length == 0) {
            fprintf(stderr, "expected a nonempty UTF-8 video path\n");
            return EX_USAGE;
        }
        struct stat info;
        if (stat(argv[1], &info) == -1 || access(argv[1], R_OK) == -1) {
            fprintf(stderr, "cannot read video: %s: %s\n", argv[1], strerror(errno));
            return EX_NOINPUT;
        }
        if (!S_ISREG(info.st_mode)) {
            fprintf(stderr, "expected a regular video file: %s\n", argv[1]);
            return EX_NOINPUT;
        }
        if (info.st_size == 0) {
            fprintf(stderr, "empty video file: %s\n", argv[1]);
            return EX_DATAERR;
        }
        NSURL *url = [NSURL fileURLWithPath:path isDirectory:NO];
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
        int mediaStatus = validateVideoAsset(asset, argv[1]);
        if (mediaStatus != 0)
            return mediaStatus;
        NSApplication *application =
            NSApplication.sharedApplication;
        [application setActivationPolicy:
            NSApplicationActivationPolicyAccessory];
        AppDelegate *delegate = [AppDelegate new];
        delegate.videoAsset = asset;
        delegate.screenIndex = screenIndex;
        application.delegate = delegate;
        [application run];
    }
    return 0;
}

int main(int argc, const char *argv[]) {
    int status = runPlayer(argc, argv);
    const char *loginJob = getenv("LIVE_WALLPAPER_LOGIN_JOB");
    // A clean launchd exit waits for the user to fix the clip and restart.
    if (loginJob && strcmp(loginJob, "1") == 0 &&
        (status == EX_USAGE || status == EX_DATAERR || status == EX_NOINPUT))
        return EXIT_SUCCESS;
    return status;
}
