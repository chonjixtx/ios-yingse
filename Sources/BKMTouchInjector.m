#import "BKMTouchInjector.h"
#import <UIKit/UIKit.h>
#import <mach/mach_time.h>
#import <dlfcn.h>

// iOS SDK 不公开这些 IOHIDEvent C API，手动声明
typedef double IOHIDFloat;
typedef uint32_t IOHIDDigitizerEventMask;
typedef uint32_t IOHIDEventField;
typedef struct IOHIDEvent * IOHIDEventRef;
typedef struct IOHIDEventSystemClient * IOHIDEventSystemClientRef;

static IOHIDEventRef (*BKMIOHIDEventCreateDigitizerEvent)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, IOHIDDigitizerEventMask, uint32_t, IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, bool, bool, uint32_t);
static IOHIDEventRef (*BKMIOHIDEventCreateDigitizerFingerEvent)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, IOHIDDigitizerEventMask, IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, bool, bool, uint32_t);
static void (*BKMIOHIDEventAppendEvent)(IOHIDEventRef, IOHIDEventRef);
static void (*BKMIOHIDEventSetIntegerValue)(IOHIDEventRef, IOHIDEventField, int);
static void (*BKMIOHIDEventSetFloatValue)(IOHIDEventRef, IOHIDEventField, IOHIDFloat);
static void (*BKMIOHIDEventSetSenderID)(IOHIDEventRef, uint64_t);
static IOHIDEventSystemClientRef (*BKMIOHIDEventSystemClientCreate)(CFAllocatorRef);
static void (*BKMIOHIDEventSystemClientDispatchEvent)(IOHIDEventSystemClientRef, IOHIDEventRef);

// digitizer 枚举 / 字段
static const uint32_t kBKMTransducerHand   = 3;
static const uint32_t kBKMEventMaskTouch   = 0x00000002;
static const uint32_t kBKMEventMaskRange   = 0x00000001;
static const uint32_t kBKMEventMaskPosition= 0x00000004;
// kIOHIDEventFieldDigitizerX = kIOHIDEventTypeDigitizer(11)<<16 = 720896，后续字段顺序递增
static const IOHIDEventField kBKMFieldX = 720896 + 0;
static const IOHIDEventField kBKMFieldY = 720896 + 1;
static const IOHIDEventField kBKMFieldIsDisplayIntegrated = 720896 + 25;
static const IOHIDEventField kBKMFieldMajorRadius = 720896 + 20;
static const IOHIDEventField kBKMFieldMinorRadius = 720896 + 21;
static const uint64_t kBKMSenderID = 0x0000000100000194;

// BackBoardServices：给事件绑定目标 window 的 contextID，UIKit 才能把事件投递到游戏视图
typedef void (*BKSHIDEventSetDigitizerInfoFn)(IOHIDEventRef, uint32_t, uint8_t, uint8_t, CFStringRef, CFTimeInterval, float);
static BKSHIDEventSetDigitizerInfoFn gSetDigitizerInfo = NULL;

// 默认只走 App 内 enqueue 路径。若某些 Unity 游戏读原始 IOHIDEvent 导致点击无效，
// 把它改成 YES 重新编译，开启系统级分发（可能与 enqueue 叠加成双击，需实测）。
static BOOL gUseSystemDispatch = NO;

@interface UIApplication (BKMPrivate)
- (void)_enqueueHIDEvent:(IOHIDEventRef)event;
@end

@interface BKMTouchInjector ()
@property (nonatomic, strong) NSMutableSet<NSNumber *> *activeSlots;
@property (nonatomic, assign) IOHIDEventSystemClientRef client;
@end

@implementation BKMTouchInjector

+ (instancetype)shared {
    static BKMTouchInjector *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[self alloc] init]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        _activeSlots = [NSMutableSet set];
        [self loadSymbols];
    }
    return self;
}

- (void)loadSymbols {
    void *io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
    if (io) {
        BKMIOHIDEventCreateDigitizerEvent = (void *)dlsym(io, "IOHIDEventCreateDigitizerEvent");
        BKMIOHIDEventCreateDigitizerFingerEvent = (void *)dlsym(io, "IOHIDEventCreateDigitizerFingerEvent");
        BKMIOHIDEventAppendEvent = (void *)dlsym(io, "IOHIDEventAppendEvent");
        BKMIOHIDEventSetIntegerValue = (void *)dlsym(io, "IOHIDEventSetIntegerValue");
        BKMIOHIDEventSetFloatValue = (void *)dlsym(io, "IOHIDEventSetFloatValue");
        BKMIOHIDEventSetSenderID = (void *)dlsym(io, "IOHIDEventSetSenderID");
        BKMIOHIDEventSystemClientCreate = (void *)dlsym(io, "IOHIDEventSystemClientCreate");
        BKMIOHIDEventSystemClientDispatchEvent = (void *)dlsym(io, "IOHIDEventSystemClientDispatchEvent");
        if (BKMIOHIDEventSystemClientCreate) {
            _client = BKMIOHIDEventSystemClientCreate(kCFAllocatorDefault);
        }
    }
    void *bbs = dlopen("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", RTLD_NOW);
    if (bbs) {
        gSetDigitizerInfo = (BKSHIDEventSetDigitizerInfoFn)dlsym(bbs, "BKSHIDEventSetDigitizerInfo");
    }
}

- (NSInteger)activeTouchCount {
    return self.activeSlots.count;
}

- (UIWindow *)keyWindow {
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) return w;
    }
    return [UIApplication sharedApplication].keyWindow;
}

- (uint32_t)contextIDOfKeyWindow {
    UIWindow *window = [self keyWindow];
    if (!window) return 0;
    // _contextId 是私有属性，用 KVC 读取，避免直接访问 ivar 造成签名问题
    id ctx = [window valueForKey:@"_contextId"];
    return [ctx respondsToSelector:@selector(unsignedIntValue)] ? [ctx unsignedIntValue] : 0;
}

- (void)postDigitizerEvent:(IOHIDEventRef)event {
    if (!event) return;
    UIApplication *app = [UIApplication sharedApplication];
    uint32_t ctx = [self contextIDOfKeyWindow];
    if (gSetDigitizerInfo && ctx != 0) {
        gSetDigitizerInfo(event, ctx, 0, 0, NULL, 0, 0);
    }

    // 主路径：直接 enqueue 到 App 的事件队列（RootHide 注入目标进程内可用）
    if ([app respondsToSelector:@selector(_enqueueHIDEvent:)]) {
        [app _enqueueHIDEvent:event];
        return;
    }
    // 兜底路径：enqueue 选择器不可用时才投到系统 HID
    if (gUseSystemDispatch && BKMIOHIDEventSystemClientDispatchEvent && _client) {
        BKMIOHIDEventSystemClientDispatchEvent(_client, event);
    }
}

- (void)emitPhase:(NSString *)phase point:(CGPoint)normalizedPoint slot:(NSInteger)slot {
    if (!BKMIOHIDEventCreateDigitizerEvent || !BKMIOHIDEventCreateDigitizerFingerEvent) return;

    uint64_t now = mach_absolute_time();
    UIWindow *window = [self keyWindow];
    CGSize size = window ? window.bounds.size : [UIScreen mainScreen].bounds.size;
    CGFloat px = normalizedPoint.x * size.width;
    CGFloat py = normalizedPoint.y * size.height;

    IOHIDDigitizerEventMask eventMask;
    bool isTouch;
    bool isRange;

    if ([phase isEqualToString:@"down"]) {
        eventMask = kBKMEventMaskTouch | kBKMEventMaskRange;
        isTouch = true;  isRange = true;
        [self.activeSlots addObject:@(slot)];
    } else if ([phase isEqualToString:@"up"]) {
        eventMask = kBKMEventMaskTouch | kBKMEventMaskRange;
        isTouch = false; isRange = false;
        [self.activeSlots removeObject:@(slot)];
    } else { // move
        eventMask = kBKMEventMaskPosition;
        isTouch = true;  isRange = true;
    }

    IOHIDEventRef parent = BKMIOHIDEventCreateDigitizerEvent(
        kCFAllocatorDefault, now, kBKMTransducerHand,
        0, 0, kBKMEventMaskTouch, 0,
        0, 0, 0, 0, 0,
        true, true, 0);
    if (!parent) return;
    if (BKMIOHIDEventSetIntegerValue) {
        BKMIOHIDEventSetIntegerValue(parent, kBKMFieldIsDisplayIntegrated, 1);
    }
    if (BKMIOHIDEventSetSenderID) {
        BKMIOHIDEventSetSenderID(parent, kBKMSenderID);
    }

    uint32_t fingerIndex = (uint32_t)MAX(1, MIN(slot, 5));
    IOHIDEventRef finger = BKMIOHIDEventCreateDigitizerFingerEvent(
        kCFAllocatorDefault, now,
        fingerIndex, fingerIndex, eventMask,
        px, py, 0, 0, 0,
        isRange, isTouch, 0);
    if (finger) {
        if (BKMIOHIDEventSetFloatValue) {
            BKMIOHIDEventSetFloatValue(finger, kBKMFieldMajorRadius, 0.04f);
            BKMIOHIDEventSetFloatValue(finger, kBKMFieldMinorRadius, 0.04f);
            BKMIOHIDEventSetFloatValue(finger, kBKMFieldX, px);
            BKMIOHIDEventSetFloatValue(finger, kBKMFieldY, py);
        }
        // 兼容部分 iOS 版本事件里 X/Y 走 integer 字段
        if (BKMIOHIDEventSetIntegerValue) {
            BKMIOHIDEventSetIntegerValue(finger, kBKMFieldX, (int)px);
            BKMIOHIDEventSetIntegerValue(finger, kBKMFieldY, (int)py);
        }
        if (BKMIOHIDEventAppendEvent) BKMIOHIDEventAppendEvent(parent, finger);
        CFRelease(finger);
    }

    [self postDigitizerEvent:parent];
    CFRelease(parent);
}

- (void)touchDown:(CGPoint)normalizedPoint slot:(NSInteger)slot {
    [self emitPhase:@"down" point:normalizedPoint slot:slot];
}
- (void)touchMove:(CGPoint)normalizedPoint slot:(NSInteger)slot {
    [self emitPhase:@"move" point:normalizedPoint slot:slot];
}
- (void)touchUp:(CGPoint)normalizedPoint slot:(NSInteger)slot {
    [self emitPhase:@"up" point:normalizedPoint slot:slot];
}

- (void)cancelAll {
    for (NSNumber *slot in [self.activeSlots copy]) {
        [self emitPhase:@"up" point:CGPointMake(0, 0) slot:slot.integerValue];
    }
    [self.activeSlots removeAllObjects];
}

@end
