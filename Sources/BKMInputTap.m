#import "BKMInputTap.h"
#import "BKMConfig.h"
#import "BKMTouchInjector.h"

// keyCode 是 UIPress iOS 9+ 公开属性，直接使用，不重复声明
@interface UITouch (BKMPrivate)
@property (nonatomic, readonly) NSInteger buttonMask;
@end

@interface BKMInputTap ()
// 当前按下的 trigger -> 占用的 finger slot
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *activeSlots;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *pressedKeys;
@property (nonatomic, assign) NSInteger nextSlot;
@end

@implementation BKMInputTap

+ (instancetype)shared {
    static BKMInputTap *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[self alloc] init]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        _activeSlots = [NSMutableDictionary dictionary];
        _pressedKeys = [NSMutableSet set];
        _nextSlot = 1;
    }
    return self;
}

- (NSInteger)allocateSlot {
    NSInteger slot = self.nextSlot;
    self.nextSlot = (self.nextSlot % 5) + 1;
    return slot;
}

- (NSInteger)slotForTrigger:(NSInteger)keyCode create:(BOOL)create {
    NSNumber *key = @(keyCode);
    NSNumber *existing = self.activeSlots[key];
    if (existing) return existing.integerValue;
    if (!create) return 0;
    NSInteger slot = [self allocateSlot];
    self.activeSlots[key] = @(slot);
    return slot;
}

#pragma mark - 事件入口

- (BOOL)handleEvent:(UIEvent *)event {
    if (![BKMConfig shared].enabled) return NO;

    // 采集模式：真实触摸 -> 归一化坐标
    if (self.waitingForCoordinate && event.type == UIEventTypeTouches) {
        UITouch *touch = event.allTouches.anyObject;
        if (touch.phase == UITouchPhaseBegan) {
            UIWindow *window = touch.window ?: [UIApplication sharedApplication].keyWindow;
            CGSize size = window.bounds.size;
            CGPoint p = [touch locationInView:window];
            CGPoint normalized = CGPointMake(size.width > 0 ? p.x / size.width : 0,
                                             size.height > 0 ? p.y / size.height : 0);
            void (^handler)(CGPoint) = self.coordinateHandler;
            self.waitingForCoordinate = NO;
            self.coordinateHandler = nil;
            if (handler) handler(normalized);
            return YES; // 吞掉这次点击，避免游戏误触
        }
    }

    // 键盘事件（外接键盘 / 蓝牙键盘）
    if (event.type == UIEventTypePresses) {
        return [self handlePressesEvent:event];
    }

    // 鼠标指针事件：iPadOS 鼠标会把按键作为 indirect pointer touch 上报
    if (event.type == UIEventTypeTouches && [self isPointerEvent:event]) {
        return [self handlePointerEvent:event];
    }

    return NO;
}

- (BOOL)isPointerEvent:(UIEvent *)event {
    for (UITouch *touch in event.allTouches) {
        if (touch.type == UITouchTypeIndirectPointer) return YES;
    }
    return NO;
}

#pragma mark - 键盘

- (BOOL)handlePressesEvent:(UIEvent *)event {
    BOOL consumed = NO;
    UIPressesEvent *pressesEvent = (UIPressesEvent *)event;

    for (UIPress *press in pressesEvent.allPresses) {
        NSInteger keyCode = press.keyCode;

        // 采集键码
        if (self.waitingForKeyCode && (press.phase == UIPressPhaseBegan)) {
            void (^handler)(NSInteger) = self.keyCodeHandler;
            self.waitingForKeyCode = NO;
            self.keyCodeHandler = nil;
            if (handler) handler(keyCode);
            consumed = YES;
            continue;
        }

        BKMKeyBinding *binding = [[BKMConfig shared] bindingForKeyCode:keyCode];
        if (!binding) continue;

        if (press.phase == UIPressPhaseBegan) {
            [self triggerDown:binding keyCode:keyCode];
            consumed = YES;
        } else if (press.phase == UIPressPhaseEnded || press.phase == UIPressPhaseCancelled) {
            [self triggerUp:binding keyCode:keyCode];
            consumed = YES;
        }
    }
    return consumed;
}

#pragma mark - 鼠标

- (BOOL)handlePointerEvent:(UIEvent *)event {
    BOOL consumed = NO;
    for (UITouch *touch in event.allTouches) {
        if (touch.type != UITouchTypeIndirectPointer) continue;

        NSInteger buttonMask = 0;
        @try { buttonMask = touch.buttonMask; } @catch (__unused NSException *e) { buttonMask = 0; }
        // 1 = 左键, 2 = 右键（部分系统 0 表示左键）
        NSInteger keyCode = (buttonMask & 2) ? kBKMMouseRight : kBKMMouseLeft;
        BKMKeyBinding *binding = [[BKMConfig shared] bindingForKeyCode:keyCode];
        if (!binding) continue;

        if (touch.phase == UITouchPhaseBegan) {
            [self triggerDown:binding keyCode:keyCode];
            consumed = YES;
        } else if (touch.phase == UITouchPhaseEnded || touch.phase == UITouchPhaseCancelled) {
            [self triggerUp:binding keyCode:keyCode];
            consumed = YES;
        }
    }
    return consumed;
}

#pragma mark - 动作执行

- (CGPoint)pointOfBinding:(BKMKeyBinding *)binding {
    return CGPointMake(binding.x, binding.y);
}

- (void)triggerDown:(BKMKeyBinding *)binding keyCode:(NSInteger)keyCode {
    if ([self.pressedKeys containsObject:@(keyCode)]) return; // 防重复
    [self.pressedKeys addObject:@(keyCode)];

    CGPoint point = [self pointOfBinding:binding];

    switch (binding.action) {
        case BKMActionTypeTap: {
            NSInteger slot = [self slotForTrigger:keyCode create:YES];
            [[BKMTouchInjector shared] touchDown:point slot:slot];
            NSInteger holdMs = binding.holdMs > 0 ? binding.holdMs : 80;
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(holdMs * NSEC_PER_MSEC)),
                           dispatch_get_main_queue(), ^{
                [weakSelf finishTapForTrigger:keyCode point:point];
            });
            break;
        }
        case BKMActionTypeHold: {
            NSInteger slot = [self slotForTrigger:keyCode create:YES];
            [[BKMTouchInjector shared] touchDown:point slot:slot];
            break;
        }
        case BKMActionTypeMacro: {
            [self runMacro:binding.steps fromIndex:0 keyCode:keyCode];
            break;
        }
    }
}

- (void)triggerUp:(BKMKeyBinding *)binding keyCode:(NSInteger)keyCode {
    [self.pressedKeys removeObject:@(keyCode)];

    // 长按 / 单击都在这里抬起。tap 可能已由定时器抬起，重复 up 无害（幂等）
    NSInteger slot = [self slotForTrigger:keyCode create:NO];
    if (slot > 0) {
        [[BKMTouchInjector shared] touchUp:[self pointOfBinding:binding] slot:slot];
        [self.activeSlots removeObject:@(keyCode)];
    }
}

- (void)finishTapForTrigger:(NSInteger)keyCode point:(CGPoint)point {
    NSInteger slot = [self slotForTrigger:keyCode create:NO];
    if (slot > 0) {
        [[BKMTouchInjector shared] touchUp:point slot:slot];
        [self.activeSlots removeObject:@(keyCode)];
    }
}

- (void)runMacro:(NSArray<BKMMacroStep *> *)steps fromIndex:(NSUInteger)index keyCode:(NSInteger)keyCode {
    if (index >= steps.count) {
        [self.pressedKeys removeObject:@(keyCode)];
        return;
    }
    BKMMacroStep *step = steps[index];
    NSInteger slot = [self slotForTrigger:keyCode create:YES];

    if ([step.kind isEqualToString:@"wait"]) {
        NSInteger ms = step.ms > 0 ? step.ms : 50;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(ms * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{
            [weakSelf runMacro:steps fromIndex:index + 1 keyCode:keyCode];
        });
    } else if ([step.kind isEqualToString:@"hold"]) {
        CGPoint p = CGPointMake(step.x, step.y);
        [[BKMTouchInjector shared] touchDown:p slot:slot];
        NSInteger ms = step.ms > 0 ? step.ms : 80;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(ms * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{
            [[BKMTouchInjector shared] touchUp:p slot:slot];
            [weakSelf runMacro:steps fromIndex:index + 1 keyCode:keyCode];
        });
    } else { // tap
        CGPoint p = CGPointMake(step.x, step.y);
        [[BKMTouchInjector shared] touchDown:p slot:slot];
        NSInteger ms = step.ms > 0 ? step.ms : 60;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(ms * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{
            [[BKMTouchInjector shared] touchUp:p slot:slot];
            [weakSelf runMacro:steps fromIndex:index + 1 keyCode:keyCode];
        });
    }
}

- (void)releaseAllActiveKeys {
    [self.pressedKeys removeAllObjects];
    [self.activeSlots removeAllObjects];
    [[BKMTouchInjector shared] cancelAll];
}

@end
