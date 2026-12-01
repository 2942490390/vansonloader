/**
 * VansonLoader L2.3 - VLOverlayWindow 实现
 * 高层级覆盖窗口，确保悬浮按钮和面板不被其他窗口遮挡
 */

#import "VLOverlayWindow.h"

#pragma mark - VLOverlayViewController

@interface VLOverlayViewController : UIViewController
@end

@implementation VLOverlayViewController

- (BOOL)shouldAutorotate {
    return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    UIInterfaceOrientation orientation = self.view.window.windowScene.interfaceOrientation;
    if (UIInterfaceOrientationIsLandscape(orientation)) {
        return UIInterfaceOrientationMaskLandscape;
    }
    if (UIInterfaceOrientationIsPortrait(orientation)) {
        return UIInterfaceOrientationMaskPortrait;
    }
    return UIInterfaceOrientationMaskAll;
}

- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation {
    UIInterfaceOrientation orientation = self.view.window.windowScene.interfaceOrientation;
    if (orientation != UIInterfaceOrientationUnknown) {
        return orientation;
    }
    return UIInterfaceOrientationPortrait;
}

@end

#pragma mark - VLOverlayWindow

@implementation VLOverlayWindow

static UIWindowScene *VLActiveWindowScene(void) {
    if (@available(iOS 13.0, *)) {
        UIWindowScene *bestScene = nil;
        NSInteger bestScore = NSIntegerMin;
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            if ([scene.session.persistentIdentifier isEqualToString:@"com.apple.springboard.bringup"]) {
                return (UIWindowScene *)scene;
            }
        }
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            NSInteger score = 0;
            if ([scene.session.role isEqualToString:UIWindowSceneSessionRoleApplication]) score += 1000;
            if (scene.activationState == UISceneActivationStateForegroundActive) score += 400;
            if (scene.activationState == UISceneActivationStateForegroundInactive) score += 200;
            for (UIWindow *candidate in windowScene.windows) {
                if (candidate.isKeyWindow) score += 300;
                if (!candidate.hidden && candidate.rootViewController) score += 10;
            }
            if (!bestScene || score > bestScore) {
                bestScene = windowScene;
                bestScore = score;
            }
        }
        return bestScene;
    }
    return nil;
}

+ (instancetype)shared {
    static VLOverlayWindow *window = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        if (@available(iOS 13.0, *)) {
            UIWindowScene *scene = VLActiveWindowScene();
            if (scene) {
                window = [[VLOverlayWindow alloc] initWithWindowScene:scene];
            }
        }
        if (!window) {
            window = [[VLOverlayWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        }
        [window setup];
    });
    return window;
}

- (void)attachActiveSceneIfNeeded {
    CGRect targetFrame = [UIScreen mainScreen].bounds;
    if (@available(iOS 13.0, *)) {
        UIWindowScene *scene = VLActiveWindowScene();
        if (scene && self.windowScene != scene) {
            @try {
                self.windowScene = scene;
            } @catch (__unused NSException *exception) {
                scene = self.windowScene;
            }
        }
        if (scene) {
            UIWindow *referenceWindow = nil;
            for (UIWindow *candidate in scene.windows) {
                if (candidate == self || candidate.hidden || !candidate.rootViewController) continue;
                if ([NSStringFromClass(candidate.class) isEqualToString:@"SBHomeScreenWindow"]) {
                    referenceWindow = candidate;
                    break;
                }
                if (!referenceWindow && candidate.isKeyWindow) {
                    referenceWindow = candidate;
                }
            }
            targetFrame = referenceWindow ? referenceWindow.bounds : scene.coordinateSpace.bounds;
        }
    }
    if (!CGRectIsEmpty(targetFrame)) {
        self.frame = targetFrame;
    }
    self.rootViewController.view.frame = self.bounds;
    self.rootViewController.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.alpha = 1.0;
}

- (void)setup {
    [self attachActiveSceneIfNeeded];

    // 设置超高层级，确保在所有窗口之上
    // UIWindowLevelAlert = 2000, 我们用 2100
    self.windowLevel = UIWindowLevelAlert + 100;

    // 透明背景，不阻挡下层
    self.backgroundColor = [UIColor clearColor];

    // 设置 rootViewController (iOS 13+ 必需)
    // 使用自定义 VC，不干扰应用的屏幕方向
    VLOverlayViewController *vc = [[VLOverlayViewController alloc] init];
    vc.view.backgroundColor = [UIColor clearColor];
    vc.view.userInteractionEnabled = YES;
    vc.view.frame = self.bounds;
    vc.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.rootViewController = vc;
    [self attachActiveSceneIfNeeded];

    self.hidden = NO;

    // 监听其他窗口变化，保持在最顶层
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(windowDidBecomeVisible:)
                                                 name:UIWindowDidBecomeVisibleNotification
                                               object:nil];
}

- (void)windowDidBecomeVisible:(NSNotification *)notification {
    [self attachActiveSceneIfNeeded];
    self.windowLevel = UIWindowLevelAlert + 100;
    self.hidden = NO;
}

+ (void)bringToFront {
    VLOverlayWindow *overlay = [self shared];
    [overlay attachActiveSceneIfNeeded];

    overlay.windowLevel = UIWindowLevelAlert + 100;
    overlay.hidden = NO;
}

// 只响应有子视图的区域，其他区域穿透
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hitView = [super hitTest:point withEvent:event];

    // 如果点击的是窗口本身或 rootViewController 的 view，则穿透
    if (hitView == self || hitView == self.rootViewController.view) {
        return nil;
    }

    return hitView;
}

@end
