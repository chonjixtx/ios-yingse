#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

@interface BKMTouchInjector : NSObject
+ (instancetype)shared;

// 归一化坐标 0~1 会被换算成屏幕点坐标；slot 区分不同手指（1~5）
- (void)touchDown:(CGPoint)normalizedPoint slot:(NSInteger)slot;
- (void)touchMove:(CGPoint)normalizedPoint slot:(NSInteger)slot;
- (void)touchUp:(CGPoint)normalizedPoint slot:(NSInteger)slot;
- (void)cancelAll;

// 当前活跃的手指数（调试用）
@property (nonatomic, readonly) NSInteger activeTouchCount;
@end

NS_ASSUME_NONNULL_END
