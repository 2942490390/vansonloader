/**
 * VansonLoader L2.3 - 关于页
 */

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface VLLDAbout : NSObject

+ (void)setupAboutView:(UIView *)container;
+ (void)setupAboutView:(UIView *)container fullMode:(BOOL)fullMode;
+ (void)loadLogoIntoView:(UIView *)logoBox size:(CGFloat)logoSize;
+ (void)checkDisclaimerOnLaunch;
+ (void)onDisclaimerTapped;

@end

// 兼容别名
typedef VLLDAbout VAbout;

NS_ASSUME_NONNULL_END
