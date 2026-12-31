#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <MediaToolbox/MediaToolbox.h>
#import <AudioToolbox/AudioToolbox.h>
#import <dlfcn.h>
#import <math.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <stdatomic.h>
#import <stdlib.h>

static NSString *const PreferencesPath = @"/var/mobile/Library/Preferences/com.meow.ios20ss.plist";
static NSString *const BackupPreferencesPath = @"/var/mobile/Library/Application Support/iOs20sS/settings-backup.plist";
static CFStringRef const SettingsDomain = CFSTR("com.meow.ios20ss");
static CFStringRef const SettingsChanged = CFSTR("com.meow.ios20ss.settings-changed");

static atomic_bool boostEnabled = false;
static atomic_int boostPercent = 200;
static os_unfair_lock stateLock = OS_UNFAIR_LOCK_INIT;
static NSHashTable *alertControllers;
static NSHashTable<AVPlayer *> *activeAlarmPlayers;
static NSMutableDictionary<NSString *, NSNumber *> *savedVolumes;

static char boostedItemKey;
static char boostLoadingKey;

static Ivar ivarQueuePlayer;
static Ivar ivarStateDescriptor;
static Ivar ivarPlayingAlert;
static Ivar ivarSetupAlert;

static NSString *(*stringFromTLAlertType)(NSInteger);

static id (*originalTLQPCInit)(id, SEL);
static void (*originalPlay)(AVPlayer *, SEL);
static void (*originalPause)(AVPlayer *, SEL);
static void (*originalSetRate)(AVPlayer *, SEL, float);
static void (*originalSetVolume)(AVPlayer *, SEL, float);
static void (*originalReplaceItem)(AVPlayer *, SEL, AVPlayerItem *);
static void (*originalInsertItem)(AVQueuePlayer *, SEL, AVPlayerItem *, AVPlayerItem *);
static void (*originalSetAudioMix)(AVPlayerItem *, SEL, AVAudioMix *);

typedef struct {
    AudioStreamBasicDescription format;
    BOOL prepared;
} TapContext;

static BOOL readBoostSetting(void) {
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:PreferencesPath];
    if (!prefs.count) prefs = [NSDictionary dictionaryWithContentsOfFile:BackupPreferencesPath];
    id value = prefs[@"AlarmBoostEnabled"];
    if (!value) {
        value = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("AlarmBoostEnabled"), SettingsDomain));
    }
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;
}

static void refreshSettings(void) {
    BOOL enabled = readBoostSetting();
    atomic_store_explicit(&boostEnabled, enabled, memory_order_relaxed);
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:PreferencesPath];
    if (!prefs.count) prefs = [NSDictionary dictionaryWithContentsOfFile:BackupPreferencesPath];
    id levelValue = prefs[@"AlarmBoostLevel"];
    if (!levelValue) {
        levelValue = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("AlarmBoostLevel"), SettingsDomain));
    }
    int level = [levelValue respondsToSelector:@selector(intValue)] ? [levelValue intValue] : 200;
    level = MAX(100, MIN(400, level));
    atomic_store_explicit(&boostPercent, level, memory_order_relaxed);
    if (!enabled) {
        Class cls = NSClassFromString(@"AVSystemController");
        id controller = (cls && [cls respondsToSelector:@selector(sharedInstance)])
            ? ((id (*)(id, SEL))objc_msgSend)(cls, @selector(sharedInstance)) : nil;
        SEL setSel = NSSelectorFromString(@"setVolumeTo:forCategory:");
        os_unfair_lock_lock(&stateLock);
        NSDictionary<NSString *, NSNumber *> *saved = [savedVolumes copy];
        [savedVolumes removeAllObjects];
        [activeAlarmPlayers removeAllObjects];
        os_unfair_lock_unlock(&stateLock);
        if (controller && [controller respondsToSelector:setSel]) {
            BOOL (*setVol)(id, SEL, float, NSString *) = (void *)objc_msgSend;
            for (NSString *category in saved) {
                setVol(controller, setSel, saved[category].floatValue, category);
            }
        }
    }
}

static void settingsChanged(__unused CFNotificationCenterRef center, __unused void *observer,
    __unused CFNotificationName name, __unused const void *object, __unused CFDictionaryRef info) {
    refreshSettings();
}

static void tapInit(__unused MTAudioProcessingTapRef tap, __unused void *clientInfo, void **tapStorageOut) {
    *tapStorageOut = calloc(1, sizeof(TapContext));
}

static void tapFinalize(MTAudioProcessingTapRef tap) {
    free(MTAudioProcessingTapGetStorage(tap));
}

static void tapPrepare(MTAudioProcessingTapRef tap, __unused CMItemCount maxFrames,
    const AudioStreamBasicDescription *processingFormat) {
    TapContext *ctx = (TapContext *)MTAudioProcessingTapGetStorage(tap);
    if (!ctx || !processingFormat) return;
    ctx->format = *processingFormat;
    ctx->prepared = YES;
}

static void tapUnprepare(MTAudioProcessingTapRef tap) {
    TapContext *ctx = (TapContext *)MTAudioProcessingTapGetStorage(tap);
    if (ctx) ctx->prepared = NO;
}

static void tapProcess(MTAudioProcessingTapRef tap, CMItemCount numberFrames, __unused MTAudioProcessingTapFlags flags,
    AudioBufferList *bufferListInOut, CMItemCount *numberFramesOut, MTAudioProcessingTapFlags *flagsOut) {
    OSStatus status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, NULL, numberFramesOut);
    if (status != noErr || !numberFramesOut || *numberFramesOut == 0) return;
    if (!atomic_load_explicit(&boostEnabled, memory_order_relaxed)) return;

    TapContext *ctx = (TapContext *)MTAudioProcessingTapGetStorage(tap);
    if (!ctx || !ctx->prepared) return;

    const AudioStreamBasicDescription *fmt = &ctx->format;
    float gain = (float)atomic_load_explicit(&boostPercent, memory_order_relaxed) / 100.0f;
    if ((fmt->mFormatFlags & kAudioFormatFlagIsFloat) && fmt->mBitsPerChannel == 32) {
        for (UInt32 i = 0; i < bufferListInOut->mNumberBuffers; i++) {
            AudioBuffer *buf = &bufferListInOut->mBuffers[i];
            if (!buf->mData) continue;
            float *samples = (float *)buf->mData;
            size_t count = buf->mDataByteSize / sizeof(float);
            for (size_t s = 0; s < count; s++) {
                samples[s] = tanhf(samples[s] * gain);
            }
        }
    } else if ((fmt->mFormatFlags & kAudioFormatFlagIsSignedInteger) && fmt->mBitsPerChannel == 16) {
        for (UInt32 i = 0; i < bufferListInOut->mNumberBuffers; i++) {
            AudioBuffer *buf = &bufferListInOut->mBuffers[i];
            if (!buf->mData) continue;
            int16_t *samples = (int16_t *)buf->mData;
            size_t count = buf->mDataByteSize / sizeof(int16_t);
            for (size_t s = 0; s < count; s++) {
                float norm = (float)samples[s] / 32768.0f;
                float boosted = tanhf(norm * gain) * 32767.0f;
                if (boosted > 32767.0f) boosted = 32767.0f;
                else if (boosted < -32768.0f) boosted = -32768.0f;
                samples[s] = (int16_t)lrintf(boosted);
            }
        }
    }
}

static void attachBoost(AVPlayerItem *item) {
    if (!item || !atomic_load_explicit(&boostEnabled, memory_order_relaxed)) return;
    AVAudioMix *existing = objc_getAssociatedObject(item, &boostedItemKey);
    if (existing) {
        if (item.audioMix != existing && originalSetAudioMix) {
            originalSetAudioMix(item, @selector(setAudioMix:), existing);
        }
        return;
    }

    AVAsset *asset = item.asset;
    if (!asset) return;

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (asset.hasProtectedContent) return;
    NSArray<AVAssetTrack *> *tracks = [asset tracksWithMediaType:AVMediaTypeAudio];
#pragma clang diagnostic pop

    if (tracks.count == 0) {
        if (objc_getAssociatedObject(item, &boostLoadingKey)) return;
        objc_setAssociatedObject(item, &boostLoadingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak AVPlayerItem *weakItem = item;
        [asset loadValuesAsynchronouslyForKeys:@[@"tracks"] completionHandler:^{
            AVPlayerItem *strongItem = weakItem;
            if (!strongItem) return;
            objc_setAssociatedObject(strongItem, &boostLoadingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (!atomic_load_explicit(&boostEnabled, memory_order_relaxed)) return;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            if (strongItem.asset.hasProtectedContent) return;
            NSArray<AVAssetTrack *> *loadedTracks = [strongItem.asset tracksWithMediaType:AVMediaTypeAudio];
#pragma clang diagnostic pop
            if (loadedTracks.count == 0) return;
            attachBoost(strongItem);
        }];
        return;
    }

    NSMutableArray<AVAudioMixInputParameters *> *inputs = [NSMutableArray arrayWithCapacity:tracks.count];
    for (AVAssetTrack *track in tracks) {
        AVMutableAudioMixInputParameters *params = [AVMutableAudioMixInputParameters audioMixInputParametersWithTrack:track];
        MTAudioProcessingTapCallbacks callbacks;
        callbacks.version = kMTAudioProcessingTapCallbacksVersion_0;
        callbacks.clientInfo = NULL;
        callbacks.init = tapInit;
        callbacks.finalize = tapFinalize;
        callbacks.prepare = tapPrepare;
        callbacks.unprepare = tapUnprepare;
        callbacks.process = tapProcess;

        MTAudioProcessingTapRef tap = NULL;
        OSStatus status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
            kMTAudioProcessingTapCreationFlag_PreEffects, &tap);
        if (status == noErr && tap) {
            params.audioTapProcessor = tap;
            CFRelease(tap);
            [inputs addObject:params];
        }
    }
    if (inputs.count == 0) return;

    AVMutableAudioMix *mix = [AVMutableAudioMix audioMix];
    mix.inputParameters = inputs;
    objc_setAssociatedObject(item, &boostedItemKey, mix, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (originalSetAudioMix) {
        originalSetAudioMix(item, @selector(setAudioMix:), mix);
    }
}

static BOOL isAlarmAlert(id alert) {
    if (!alert) return NO;
    SEL configSel = NSSelectorFromString(@"configuration");
    if (![alert respondsToSelector:configSel]) return NO;
    id config = ((id (*)(id, SEL))objc_msgSend)(alert, configSel);
    if (!config) return NO;

    SEL topicSel = NSSelectorFromString(@"topic");
    if ([config respondsToSelector:topicSel]) {
        id topic = ((id (*)(id, SEL))objc_msgSend)(config, topicSel);
        if ([topic isKindOfClass:NSString.class] &&
            [topic rangeOfString:@"Alarm" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            return YES;
        }
    }

    SEL typeSel = NSSelectorFromString(@"type");
    if (stringFromTLAlertType && [config respondsToSelector:typeSel]) {
        NSInteger type = ((NSInteger (*)(id, SEL))objc_msgSend)(config, typeSel);
        NSString *typeName = stringFromTLAlertType(type);
        if ([typeName isKindOfClass:NSString.class] &&
            [typeName rangeOfString:@"Alarm" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            return YES;
        }
    }
    return NO;
}

static BOOL isAlarmPlayer(AVPlayer *player) {
    if (!player) return NO;
    os_unfair_lock_lock(&stateLock);
    NSArray *controllers = alertControllers.allObjects;
    os_unfair_lock_unlock(&stateLock);

    for (id controller in controllers) {
        if (!ivarQueuePlayer) ivarQueuePlayer = class_getInstanceVariable(object_getClass(controller), "_queuePlayer");
        if (!ivarQueuePlayer) continue;
        id queuePlayer = object_getIvar(controller, ivarQueuePlayer);
        if (queuePlayer != player) continue;

        if (!ivarStateDescriptor) ivarStateDescriptor = class_getInstanceVariable(object_getClass(controller), "_stateDescriptor");
        id descriptor = ivarStateDescriptor ? object_getIvar(controller, ivarStateDescriptor) : nil;
        if (!descriptor) continue;

        if (!ivarPlayingAlert) ivarPlayingAlert = class_getInstanceVariable(object_getClass(descriptor), "_playingAlert");
        if (!ivarSetupAlert) ivarSetupAlert = class_getInstanceVariable(object_getClass(descriptor), "_alertForAudioEnvironmentSetup");
        id playing = ivarPlayingAlert ? object_getIvar(descriptor, ivarPlayingAlert) : nil;
        id setup = ivarSetupAlert ? object_getIvar(descriptor, ivarSetupAlert) : nil;
        return isAlarmAlert(playing) || isAlarmAlert(setup);
    }
    return NO;
}

static void raiseAlarmVolume(void) {
    Class cls = NSClassFromString(@"AVSystemController");
    if (!cls || ![cls respondsToSelector:@selector(sharedInstance)]) return;
    id controller = ((id (*)(id, SEL))objc_msgSend)(cls, @selector(sharedInstance));
    SEL getSel = NSSelectorFromString(@"getVolume:forCategory:");
    SEL setSel = NSSelectorFromString(@"setVolumeTo:forCategory:");
    if (!controller || ![controller respondsToSelector:getSel] || ![controller respondsToSelector:setSel]) return;
    BOOL (*getVol)(id, SEL, float *, NSString *) = (void *)objc_msgSend;
    BOOL (*setVol)(id, SEL, float, NSString *) = (void *)objc_msgSend;

    os_unfair_lock_lock(&stateLock);
    for (NSString *category in @[@"Alarm", @"Ringtone"]) {
        float current = 0.0f;
        if (!getVol(controller, getSel, &current, category)) continue;
        if (!savedVolumes[category] && current < 0.999f) {
            savedVolumes[category] = @(current);
        }
        if (current < 0.999f) {
            setVol(controller, setSel, 1.0f, category);
        }
    }
    os_unfair_lock_unlock(&stateLock);
}

static void releaseAlarmPlayer(AVPlayer *player) {
    os_unfair_lock_lock(&stateLock);
    BOOL wasActive = [activeAlarmPlayers containsObject:player];
    [activeAlarmPlayers removeObject:player];
    BOOL shouldRestore = wasActive && activeAlarmPlayers.count == 0 && savedVolumes.count > 0;
    NSDictionary<NSString *, NSNumber *> *saved = shouldRestore ? [savedVolumes copy] : nil;
    if (shouldRestore) [savedVolumes removeAllObjects];
    os_unfair_lock_unlock(&stateLock);

    if (!shouldRestore) return;
    Class cls = NSClassFromString(@"AVSystemController");
    id controller = (cls && [cls respondsToSelector:@selector(sharedInstance)])
        ? ((id (*)(id, SEL))objc_msgSend)(cls, @selector(sharedInstance)) : nil;
    SEL setSel = NSSelectorFromString(@"setVolumeTo:forCategory:");
    if (!controller || ![controller respondsToSelector:setSel]) return;
    BOOL (*setVol)(id, SEL, float, NSString *) = (void *)objc_msgSend;
    for (NSString *category in saved) {
        setVol(controller, setSel, saved[category].floatValue, category);
    }
}

static void applyBoostToPlayer(AVPlayer *player, BOOL raiseVolume) {
    if (!atomic_load_explicit(&boostEnabled, memory_order_relaxed) || !isAlarmPlayer(player)) return;

    os_unfair_lock_lock(&stateLock);
    [activeAlarmPlayers addObject:player];
    os_unfair_lock_unlock(&stateLock);

    if (raiseVolume) raiseAlarmVolume();
    if (originalSetVolume) originalSetVolume(player, @selector(setVolume:), 1.0f);

    if (player.currentItem) attachBoost(player.currentItem);
    if ([player isKindOfClass:AVQueuePlayer.class]) {
        for (AVPlayerItem *item in ((AVQueuePlayer *)player).items) {
            attachBoost(item);
        }
    }
}

static id hookedTLQPCInit(id self, SEL selector) {
    id instance = originalTLQPCInit(self, selector);
    if (instance) {
        os_unfair_lock_lock(&stateLock);
        [alertControllers addObject:instance];
        os_unfair_lock_unlock(&stateLock);
    }
    return instance;
}

static void hookedPlay(AVPlayer *self, SEL selector) {
    applyBoostToPlayer(self, YES);
    originalPlay(self, selector);
}

static void hookedPause(AVPlayer *self, SEL selector) {
    originalPause(self, selector);
    releaseAlarmPlayer(self);
}

static void hookedSetRate(AVPlayer *self, SEL selector, float rate) {
    if (rate > 0.0f) applyBoostToPlayer(self, YES);
    originalSetRate(self, selector, rate);
    if (rate == 0.0f) releaseAlarmPlayer(self);
}

static void hookedSetVolume(AVPlayer *self, SEL selector, float volume) {
    if (atomic_load_explicit(&boostEnabled, memory_order_relaxed) && isAlarmPlayer(self)) {
        volume = 1.0f;
    }
    originalSetVolume(self, selector, volume);
}

static void hookedReplaceItem(AVPlayer *self, SEL selector, AVPlayerItem *item) {
    if (item && atomic_load_explicit(&boostEnabled, memory_order_relaxed) && isAlarmPlayer(self)) {
        attachBoost(item);
    }
    originalReplaceItem(self, selector, item);
}

static void hookedInsertItem(AVQueuePlayer *self, SEL selector, AVPlayerItem *item, AVPlayerItem *afterItem) {
    if (item && atomic_load_explicit(&boostEnabled, memory_order_relaxed) && isAlarmPlayer(self)) {
        attachBoost(item);
    }
    originalInsertItem(self, selector, item, afterItem);
}

static void hookedSetAudioMix(AVPlayerItem *self, SEL selector, AVAudioMix *audioMix) {
    if (atomic_load_explicit(&boostEnabled, memory_order_relaxed)) {
        AVAudioMix *boostMix = objc_getAssociatedObject(self, &boostedItemKey);
        if (boostMix) audioMix = boostMix;
    }
    originalSetAudioMix(self, selector, audioMix);
}

static IMP replace(Class cls, SEL selector, IMP replacement) {
    if (!cls) return NULL;
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NULL;
    IMP old = method_getImplementation(method);
    return class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)) ?: old;
}

__attribute__((constructor)) static void installAlarmBoost(void) {
    @autoreleasepool {
        alertControllers = [NSHashTable weakObjectsHashTable];
        activeAlarmPlayers = [NSHashTable weakObjectsHashTable];
        savedVolumes = [NSMutableDictionary dictionary];

        void *toneLib = dlopen("/System/Library/PrivateFrameworks/ToneLibrary.framework/ToneLibrary", RTLD_LAZY);
        if (toneLib) {
            stringFromTLAlertType = dlsym(toneLib, "NSStringFromTLAlertType");
        }
        refreshSettings();

        Class tlqpc = NSClassFromString(@"TLAlertQueuePlayerController");
        if (tlqpc) {
            originalTLQPCInit = (void *)replace(tlqpc, @selector(init), (IMP)hookedTLQPCInit);
        }

        Class player = AVPlayer.class;
        originalPlay = (void *)replace(player, @selector(play), (IMP)hookedPlay);
        originalPause = (void *)replace(player, @selector(pause), (IMP)hookedPause);
        originalSetRate = (void *)replace(player, @selector(setRate:), (IMP)hookedSetRate);
        originalSetVolume = (void *)replace(player, @selector(setVolume:), (IMP)hookedSetVolume);
        originalReplaceItem = (void *)replace(player, @selector(replaceCurrentItemWithPlayerItem:), (IMP)hookedReplaceItem);

        originalInsertItem = (void *)replace(AVQueuePlayer.class, @selector(insertItem:afterItem:), (IMP)hookedInsertItem);
        originalSetAudioMix = (void *)replace(AVPlayerItem.class, @selector(setAudioMix:), (IMP)hookedSetAudioMix);

        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, settingsChanged,
            SettingsChanged, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
}
