#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, BKMActionType) {
    BKMActionTypeTap   = 0, // 单击：按下后固定时长抬起
    BKMActionTypeHold  = 1, // 长按：按下保持，松开才抬起（鼠标按住不动）
    BKMActionTypeMacro = 2, // 连招：一串带延时的步骤
};

@class BKMKeyBinding, BKMMacroStep;

@interface BKMKeyBinding : NSObject <NSCoding>
@property (nonatomic, assign) NSInteger keyCode;      // HID usage；鼠标见 kBKMMouseLeft/Right
@property (nonatomic, copy)   NSString *label;
@property (nonatomic, assign) BKMActionType action;
@property (nonatomic, assign) CGFloat x;              // 归一化 0~1
@property (nonatomic, assign) CGFloat y;
@property (nonatomic, assign) NSInteger holdMs;       // tap 的点按时长 / hold 的最小按下时长
@property (nonatomic, strong) NSArray<BKMMacroStep *> *steps;
@end

@interface BKMMacroStep : NSObject <NSCoding>
@property (nonatomic, copy) NSString *kind;  // tap | hold | wait
@property (nonatomic, assign) CGFloat x;
@property (nonatomic, assign) CGFloat y;
@property (nonatomic, assign) NSInteger ms;  // hold/wait 的时长
@end

@interface BKMConfig : NSObject
+ (instancetype)shared;

@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL showOverlay;
@property (nonatomic, strong) NSMutableArray<BKMKeyBinding *> *bindings;

- (void)load;
- (void)save;
- (void)resetToDefaults;
- (nullable BKMKeyBinding *)bindingForKeyCode:(NSInteger)keyCode;
- (void)addBinding:(BKMKeyBinding *)binding;
- (void)removeBinding:(BKMKeyBinding *)binding;
- (NSString *)displayNameForKeyCode:(NSInteger)keyCode;
@end

// 鼠标虚拟键码（不与 HID keyboard usage 冲突）
FOUNDATION_EXPORT NSInteger const kBKMMouseLeft;
FOUNDATION_EXPORT NSInteger const kBKMMouseRight;

NS_ASSUME_NONNULL_END
