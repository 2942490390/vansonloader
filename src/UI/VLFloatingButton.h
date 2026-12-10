/**
 * VansonLoader L2.3 - 悬浮按钮
 */

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface VLLDFloatingButton : UIButton

+ (instancetype)sharedButton;
+ (UIImage *)iconImage;

@end

// 兼容别名
typedef VLLDFloatingButton VFloatingButton;

NS_ASSUME_NONNULL_END
