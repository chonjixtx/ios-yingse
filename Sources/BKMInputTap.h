#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface BKMInputTap : NSObject
+ (instancetype)shared;

// 主线程调用，传入 UIApplication 收到的事件。返回 YES 表示事件已被 mapping 消费，不要传给游戏
- (BOOL)handleEvent:(UIEvent *)event;

// 采集坐标模式：开启后下一次真实屏幕点击会被捕获而不是映射
@property (nonatomic, assign) BOOL waitingForCoordinate;
@property (nonatomic, copy, nullable) void (^coordinateHandler)(CGPoint normalizedPoint);

// 采集键码模式：开启后下一次按键只记录键码，不触发映射
@property (nonatomic, assign) BOOL waitingForKeyCode;
@property (nonatomic, copy, nullable) void (^keyCodeHandler)(NSInteger keyCode);

- (void)releaseAllActiveKeys;
@end

NS_ASSUME_NONNULL_END
