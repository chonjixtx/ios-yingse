#import "BKMConfig.h"
#import <UIKit/UIKit.h>

NSInteger const kBKMMouseLeft  = 90001;
NSInteger const kBKMMouseRight = 90002;

static NSString * const kBKMConfigFile = @"BallKeyMapper.plist";

@implementation BKMMacroStep

- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:self.kind forKey:@"kind"];
    [c encodeDouble:self.x forKey:@"x"];
    [c encodeDouble:self.y forKey:@"y"];
    [c encodeInteger:self.ms forKey:@"ms"];
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if ((self = [super init])) {
        _kind = [c decodeObjectForKey:@"kind"] ?: @"tap";
        _x = [c decodeDoubleForKey:@"x"];
        _y = [c decodeDoubleForKey:@"y"];
        _ms = [c decodeIntegerForKey:@"ms"];
    }
    return self;
}

@end

@implementation BKMKeyBinding

- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeInteger:self.keyCode forKey:@"keyCode"];
    [c encodeObject:self.label forKey:@"label"];
    [c encodeInteger:self.action forKey:@"action"];
    [c encodeDouble:self.x forKey:@"x"];
    [c encodeDouble:self.y forKey:@"y"];
    [c encodeInteger:self.holdMs forKey:@"holdMs"];
    [c encodeObject:self.steps forKey:@"steps"];
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if ((self = [super init])) {
        _keyCode = [c decodeIntegerForKey:@"keyCode"];
        _label = [c decodeObjectForKey:@"label"] ?: @"";
        _action = (BKMActionType)[c decodeIntegerForKey:@"action"];
        _x = [c decodeDoubleForKey:@"x"];
        _y = [c decodeDoubleForKey:@"y"];
        _holdMs = [c decodeIntegerForKey:@"holdMs"] ?: 80;
        _steps = [c decodeObjectForKey:@"steps"] ?: @[];
    }
    return self;
}

@end

@interface BKMConfig ()
@property (nonatomic, strong) NSString *path;
@end

@implementation BKMConfig

+ (instancetype)shared {
    static BKMConfig *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[self alloc] init]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        // RootHide 下不要硬编码越狱路径；写入 App 沙盒 Documents，稳定可写
        NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        _path = [docs stringByAppendingPathComponent:kBKMConfigFile];
        _enabled = YES;
        _showOverlay = YES;
        _bindings = [NSMutableArray array];
        [self load];
    }
    return self;
}

- (void)load {
    NSData *data = [NSData dataWithContentsOfFile:self.path];
    if (data) {
        @try {
            NSArray *saved = [NSKeyedUnarchiver unarchiveObjectWithData:data];
            if ([saved isKindOfClass:[NSArray class]]) {
                self.bindings = [saved mutableCopy];
                return;
            }
        } @catch (__unused NSException *e) { /* 配置损坏则回退默认 */ }
    }
    [self resetToDefaults];
}

- (void)save {
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:self.bindings];
    [data writeToFile:self.path atomically:YES];
}

- (BKMKeyBinding *)bindingForKeyCode:(NSInteger)keyCode {
    for (BKMKeyBinding *b in self.bindings) {
        if (b.keyCode == keyCode) return b;
    }
    return nil;
}

- (void)addBinding:(BKMKeyBinding *)binding {
    BKMKeyBinding *old = [self bindingForKeyCode:binding.keyCode];
    if (old) [self.bindings removeObject:old];
    [self.bindings addObject:binding];
    [self save];
}

- (void)removeBinding:(BKMKeyBinding *)binding {
    [self.bindings removeObject:binding];
    [self save];
}

- (void)resetToDefaults {
    [self.bindings removeAllObjects];

    // 球球大作战默认方案：WASD = 摇杆方向，J 吐球，K 长按，空格连招，鼠标左右键
    // 坐标为示例值，务必用悬浮编辑器把点拖到你自己屏幕对应位置

    // HID usage: W=26 A=4 S=22 D=7 J=13 K=14 Space=44
    NSArray *joy = @[
        @{@"code":@(26), @"label":@"W 摇杆上", @"dx":@0.0,   @"dy":@-0.10},
        @{@"code":@(4),  @"label":@"A 摇杆左", @"dx":@-0.10, @"dy":@0.0},
        @{@"code":@(22), @"label":@"S 摇杆下", @"dx":@0.0,   @"dy":@0.10},
        @{@"code":@(7),  @"label":@"D 摇杆右", @"dx":@0.10,  @"dy":@0.0},
    ];

    for (NSDictionary *d in joy) {
        BKMKeyBinding *b = [[BKMKeyBinding alloc] init];
        b.keyCode = [d[@"code"] integerValue];
        b.label = d[@"label"];
        b.action = BKMActionTypeHold;   // 摇杆方向用按住语义
        b.x = 0.18; b.y = 0.78;         // 摇杆中心（默认，需用悬浮编辑器校准）
        b.x += [d[@"dx"] doubleValue];
        b.y += [d[@"dy"] doubleValue];
        b.holdMs = 0;
        [self.bindings addObject:b];
    }

    // J：吐球（单击）；K：长按吐球；Space：三连吐球宏；鼠标左右键
    BKMKeyBinding *j = [BKMKeyBinding new];
    j.keyCode = 13; j.label = @"J 吐球(单击)"; j.action = BKMActionTypeTap;
    j.x = 0.78; j.y = 0.74; j.holdMs = 90;
    [self.bindings addObject:j];

    BKMKeyBinding *k = [BKMKeyBinding new];
    k.keyCode = 14; k.label = @"K 长按吐球"; k.action = BKMActionTypeHold;
    k.x = 0.78; k.y = 0.74; k.holdMs = 100;
    [self.bindings addObject:k];

    BKMKeyBinding *space = [BKMKeyBinding new];
    space.keyCode = 44; space.label = @"空格 连招(3连吐)"; space.action = BKMActionTypeMacro;
    space.x = 0.78; space.y = 0.74;
    NSMutableArray *steps = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        BKMMacroStep *s = [BKMMacroStep new];
        s.kind = @"tap"; s.x = space.x; s.y = space.y; s.ms = 70;
        [steps addObject:s];
        BKMMacroStep *w = [BKMMacroStep new];
        w.kind = @"wait"; w.ms = 90;
        [steps addObject:w];
    }
    space.steps = steps;
    [self.bindings addObject:space];

    BKMKeyBinding *ml = [BKMKeyBinding new];
    ml.keyCode = kBKMMouseLeft; ml.label = @"鼠标左键 点击"; ml.action = BKMActionTypeTap;
    ml.x = 0.78; ml.y = 0.74; ml.holdMs = 80;
    [self.bindings addObject:ml];

    BKMKeyBinding *mr = [BKMKeyBinding new];
    mr.keyCode = kBKMMouseRight; mr.label = @"鼠标右键 按住"; mr.action = BKMActionTypeHold;
    mr.x = 0.78; mr.y = 0.74; mr.holdMs = 100;
    [self.bindings addObject:mr];

    [self save];
}

- (NSString *)displayNameForKeyCode:(NSInteger)keyCode {
    if (keyCode == kBKMMouseLeft) return @"鼠标左键";
    if (keyCode == kBKMMouseRight) return @"鼠标右键";
    NSDictionary *names = @{
        @(4):@"A", @(5):@"B", @(6):@"C", @(7):@"D", @(8):@"E", @(9):@"F",
        @(10):@"G", @(11):@"H", @(12):@"I", @(13):@"J", @(14):@"K", @(15):@"L",
        @(16):@"M", @(17):@"N", @(18):@"O", @(19):@"P", @(20):@"Q", @(21):@"R",
        @(22):@"S", @(23):@"T", @(24):@"U", @(25):@"V", @(26):@"W", @(27):@"X",
        @(28):@"Y", @(29):@"Z", @(44):@"空格", @(40):@"回车", @(41):@"Esc",
        @(79):@"→", @(80):@"←", @(81):@"↓", @(82):@"↑"
    };
    return names[@(keyCode)] ?: [NSString stringWithFormat:@"键 %ld", (long)keyCode];
}

@end
