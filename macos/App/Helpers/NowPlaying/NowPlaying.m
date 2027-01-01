// PulseNotch's Now Playing helper: loaded into /usr/bin/perl by now-playing.pl (see there for why).
//
// `stream` prints one JSON line per change, in the shape AdapterReader.ingest expects:
//   {"type":"data","diff":true,"payload":{"title":…,"artist":…,"artworkData":"<base64>",…}}
// A key set to null is gone. The cover is sent only when it changes. Nothing is stored or sent
// anywhere but stdout. MediaRemote is private: every symbol is looked up at runtime, and a missing
// one makes the helper exit non-zero, which puts the app back in Limited mode.

#import <Foundation/Foundation.h>
#import <dlfcn.h>

typedef void (*GetInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*GetPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*GetClientFn)(dispatch_queue_t, void (^)(id));
typedef CFStringRef (*ClientStringFn)(id);
typedef void (*RegisterFn)(dispatch_queue_t);
typedef Boolean (*SendFn)(uint32_t, CFDictionaryRef);
typedef void (*SeekFn)(double);

static void *gLib;
static GetInfoFn gInfo;
static GetPlayingFn gPlaying;
static GetClientFn gClient;
static ClientStringFn gBundle, gParent;
static dispatch_queue_t gQueue;
static NSDictionary *gLast;      // last payload sent, without the cover
static NSData *gLastArt;         // last cover sent
static unsigned gGeneration;     // newest change; older follow-up reads stop

static BOOL load(void) {
    gLib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!gLib) return NO;
    gInfo = (GetInfoFn)dlsym(gLib, "MRMediaRemoteGetNowPlayingInfo");
    gPlaying = (GetPlayingFn)dlsym(gLib, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    gClient = (GetClientFn)dlsym(gLib, "MRMediaRemoteGetNowPlayingClient");
    gBundle = (ClientStringFn)dlsym(gLib, "MRNowPlayingClientGetBundleIdentifier");
    gParent = (ClientStringFn)dlsym(gLib, "MRNowPlayingClientGetParentAppBundleIdentifier");
    gQueue = dispatch_queue_create("app.pulsenotch.nowplaying", DISPATCH_QUEUE_SERIAL);
    return gInfo && gPlaying && gClient && gBundle;
}

static void emit(BOOL diff, NSDictionary *payload) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"type" : @"data", @"diff" : @(diff), @"payload" : payload}
                                                   options:0 error:nil];
    if (!json) return;
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    if (fflush(stdout) != 0) exit(0); // the app is gone
}

static void publish(NSDictionary *info, NSString *bundle, NSString *parent, BOOL playing) {
    NSString *title = info[@"kMRMediaRemoteNowPlayingInfoTitle"];
    if (![title isKindOfClass:NSString.class] || title.length == 0 || bundle.length == 0) {
        if (gLast) { gLast = nil; gLastArt = nil; emit(NO, @{}); }
        return;
    }
    NSMutableDictionary *p = [NSMutableDictionary dictionary];
    void (^text)(NSString *, NSString *) = ^(NSString *key, NSString *from) {
        id v = info[from];
        p[key] = [v isKindOfClass:NSString.class] ? v : NSNull.null;
    };
    void (^number)(NSString *, NSString *) = ^(NSString *key, NSString *from) {
        id v = info[from];
        // JSON has no infinity: live streams report one as their duration.
        p[key] = [v isKindOfClass:NSNumber.class] && isfinite([v doubleValue]) ? v : NSNull.null;
    };
    p[@"title"] = title;
    text(@"artist", @"kMRMediaRemoteNowPlayingInfoArtist");
    text(@"album", @"kMRMediaRemoteNowPlayingInfoAlbum");
    number(@"duration", @"kMRMediaRemoteNowPlayingInfoDuration");
    number(@"elapsedTime", @"kMRMediaRemoteNowPlayingInfoElapsedTime");
    number(@"playbackRate", @"kMRMediaRemoteNowPlayingInfoPlaybackRate");
    NSDate *stamp = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
    p[@"timestamp"] = [stamp isKindOfClass:NSDate.class] ? @(stamp.timeIntervalSince1970) : NSNull.null;
    p[@"playing"] = @(playing);
    p[@"bundleIdentifier"] = bundle;
    p[@"parentApplicationBundleIdentifier"] = parent ?: (id)NSNull.null;

    NSData *art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
    if (![art isKindOfClass:NSData.class] || art.length == 0) art = nil;
    BOOL sameSong = gLast && [gLast[@"title"] isEqual:p[@"title"]] && [gLast[@"artist"] isEqual:p[@"artist"]]
        && [gLast[@"bundleIdentifier"] isEqual:bundle];
    if (!art && sameSong) art = gLastArt; // a partial update doesn't take the cover away
    BOOL artChanged = !(art == gLastArt || [art isEqual:gLastArt]);
    if (!artChanged && [gLast isEqual:p]) return;

    gLast = [p copy];
    gLastArt = art;
    if (artChanged) p[@"artworkData"] = art ? [art base64EncodedStringWithOptions:0] : (id)NSNull.null;
    emit(YES, p);
}

/// Reads app, play state and info together, on gQueue.
static void read_now(void) {
    gClient(gQueue, ^(id client) {
        CFStringRef b = client ? gBundle(client) : NULL, q = client && gParent ? gParent(client) : NULL;
        NSString *bundle = [(__bridge NSString *)b copy], *parent = [(__bridge NSString *)q copy];
        gPlaying(gQueue, ^(Boolean playing) {
            gInfo(gQueue, ^(CFDictionaryRef info) {
                @autoreleasepool { publish((__bridge NSDictionary *)info, bundle, parent, playing); }
            });
        });
    });
}

/// Something changed: read now, and again shortly after, because covers often arrive late (or the
/// previous song's cover is still attached) and macOS doesn't always announce the new one.
static void changed(void) {
    dispatch_async(gQueue, ^{
        unsigned mine = ++gGeneration;
        read_now();
        for (NSNumber *delay in @[ @0.4, @1.2, @3.0 ]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), gQueue, ^{
                if (mine == gGeneration) read_now();
            });
        }
    });
}

static void stream(void) {
    RegisterFn reg = (RegisterFn)dlsym(gLib, "MRMediaRemoteRegisterForNowPlayingNotifications");
    if (!reg) exit(1);
    // Quit with the app, even when it crashes and nothing is playing (no write, so no SIGPIPE).
    pid_t parent = getppid();
    dispatch_source_t gone = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)parent, DISPATCH_PROC_EXIT, gQueue);
    dispatch_source_set_event_handler(gone, ^{ exit(0); });
    dispatch_resume(gone);
    if (getppid() != parent) exit(0);

    reg(gQueue);
    for (NSString *name in @[ @"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                              @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
                              @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification" ]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil
                                                    usingBlock:^(NSNotification *n) { changed(); }];
    }
    changed();
    for (;;) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1e9, false), usleep(1000);
}

__attribute__((visibility("default"))) void pn_now_playing_main(void *interpreter, void *sub) {
    @autoreleasepool {
        // perl, script, library, mode, argument
        NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
        NSString *mode = args.count > 3 ? args[3] : @"";
        double value = args.count > 4 ? args[4].doubleValue : 0;
        if (!load()) exit(1);
        if ([mode isEqual:@"stream"]) {
            stream();
        } else if ([mode isEqual:@"test"]) {
            dispatch_semaphore_t done = dispatch_semaphore_create(0);
            gInfo(gQueue, ^(CFDictionaryRef info) { dispatch_semaphore_signal(done); });
            exit(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0 ? 0 : 1);
        } else if ([mode isEqual:@"send"]) {
            SendFn send = (SendFn)dlsym(gLib, "MRMediaRemoteSendCommand");
            if (!send || !send((uint32_t)value, NULL)) exit(1);
        } else if ([mode isEqual:@"seek"]) {
            SeekFn seek = (SeekFn)dlsym(gLib, "MRMediaRemoteSetElapsedTime");
            if (!seek) exit(1);
            seek(value / 1e6);
        } else {
            exit(2);
        }
        usleep(300000); // let the message leave before the process does
        exit(0);
    }
}
