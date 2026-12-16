#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface BKMOverlay : NSObject
+ (instancetype)shared;
- (void)install;
- (void)setVisible:(BOOL)visible;
@end

NS_ASSUME_NONNULL_END
