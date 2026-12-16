#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import "Sources/BKMConfig.h"
#import "Sources/BKMInputTap.h"
#import "Sources/BKMOverlay.h"

static BOOL BKMTargetProcess(void) {
    NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
    return [bundleID isEqualToString:@"com.juzi.balls"];
}

%group BallKeyMapperHooks

// 拦截所有事件：键盘 press、鼠标 pointer、取坐标的真实触摸
%hook UIApplication
- (void)sendEvent:(UIEvent *)event {
    BOOL consumed = [[BKMInputTap shared] handleEvent:event];
    if (consumed) return;
    %orig;
}
%end

%end

static void BKMInitialize(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        [[BKMConfig shared] load];
        // App 切后台时释放所有按住的触点，避免"卡住不放"
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationWillResignActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            [[BKMInputTap shared] releaseAllActiveKeys];
        }];

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if ([BKMConfig shared].showOverlay) {
                [[BKMOverlay shared] install];
            }
        });
    });
}

%ctor {
    @autoreleasepool {
        // RootHide/Logos 构造器安全：只做 bundle id 判断，不碰目标 App 的类
        if (!BKMTargetProcess()) return;

        // CydiaSubstrate 弱链接判空，避免 Roohide 缺 rpath 时跳 NULL 崩溃
        BOOL hasSubstrate = (dlsym(RTLD_DEFAULT, "MSHookMessageEx") != NULL &&
                             dlsym(RTLD_DEFAULT, "MSHookFunction") != NULL);
        if (!hasSubstrate) {
            NSLog(@"[BKM] 当前进程无 CydiaSubstrate，跳过 hook");
            return;
        }

        %init(BallKeyMapperHooks);

        // 推迟到 App 生命周期真正就绪后再初始化 UI/输入引擎
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            BKMInitialize();
        }];
    }
}
