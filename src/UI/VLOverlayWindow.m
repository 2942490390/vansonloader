/**
 * VansonLoader L2.3 - VLLDOverlayWindow 实现
 * 高层级覆盖窗口，确保悬浮按钮和面板不被其他窗口遮挡
 */

#import "VLOverlayWindow.h"
#import <math.h>

#pragma mark - VLLDOverlayViewController

@interface VLLDOverlayViewController : UIViewController
@end

@implementation VLLDOverlayViewController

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

#pragma mark - VLLDOverlayWindow

@implementation VLLDOverlayWindow

// 与其它注入插件（如 VansonHUDPro）共存时，把覆盖窗口层级抬到常规 alert 之上，
// 避免被对方的 overlay 窗口压在下面；类名/协议名已用独立前缀隔离，不再发生注册覆盖。
// UIWindowLevelAlert = 2000，这里取 3000，高于常规 alert 悬浮窗。
static const CGFloat kVLOverlayWindowLevel = 3000.0;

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
    static VLLDOverlayWindow *window = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        if (@available(iOS 13.0, *)) {
            UIWindowScene *scene = VLActiveWindowScene();
            if (scene) {
                window = [[VLLDOverlayWindow alloc] initWithWindowScene:scene];
            }
        }
        if (!window) {
            window = [[VLLDOverlayWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        }
        [window setup];
    });
    return window;
}

// UIScreen.bounds 永远返回「竖屏归一化」的尺寸，不随界面旋转变化。
// 直接拿它当窗口 frame，在横屏前台就是竖屏形状的窗口，面板按竖屏算尺寸 → 首次打开偏小。
static CGSize VLNaturalScreenSize(void) {
    CGSize s = [UIScreen mainScreen].bounds.size;
    if (s.width < 1 || s.height < 1) return CGSizeMake(390, 844);
    return CGSizeMake(MIN(s.width, s.height), MAX(s.width, s.height));
}

- (CGRect)frameForScene:(UIWindowScene *)scene {
    CGSize natural = VLNaturalScreenSize();
    UIInterfaceOrientation orientation = scene.interfaceOrientation;
    BOOL landscape = UIInterfaceOrientationIsLandscape(orientation);
    CGSize want = landscape ? CGSizeMake(natural.height, natural.width) : natural;
    if (orientation == UIInterfaceOrientationUnknown) want = CGSizeZero;

    // 1) 场景里形状和目标一致的窗口（前台 app 窗口 / 场景坐标空间最可信）
    if (!CGSizeEqualToSize(want, CGSizeZero)) {
        for (UIWindow *candidate in scene.windows) {
            if (candidate == self || candidate.hidden || !candidate.rootViewController) continue;
            CGSize sz = candidate.bounds.size;
            if (fabs(sz.width - want.width) <= 2 && fabs(sz.height - want.height) <= 2) {
                return candidate.bounds;
            }
        }
        CGRect spaceBounds = scene.coordinateSpace.bounds;
        if (!CGRectIsEmpty(spaceBounds) &&
            fabs(spaceBounds.size.width - want.width) <= 2 &&
            fabs(spaceBounds.size.height - want.height) <= 2) {
            return spaceBounds;
        }
        // 2) 形状都不对：按当前界面方向直接给出目标尺寸，避免用竖屏尺寸算横屏布局
        return CGRectMake(0, 0, want.width, want.height);
    }

    // 3) 方向未知（SpringBoard 启动早期）：取面积最大的可见场景窗口，其次坐标空间
    CGRect best = CGRectZero;
    CGFloat bestArea = 0;
    for (UIWindow *candidate in scene.windows) {
        if (candidate == self || candidate.hidden || !candidate.rootViewController) continue;
        if (CGRectIsEmpty(candidate.bounds)) continue;
        CGFloat area = candidate.bounds.size.width * candidate.bounds.size.height;
        if (area > bestArea) { bestArea = area; best = candidate.bounds; }
    }
    if (!CGRectIsEmpty(best)) return best;
    CGRect spaceBounds = scene.coordinateSpace.bounds;
    if (!CGRectIsEmpty(spaceBounds)) return spaceBounds;
    return CGRectMake(0, 0, natural.width, natural.height);
}

- (void)attachActiveSceneIfNeeded {
    CGRect targetFrame = CGRectMake(0, 0, VLNaturalScreenSize().width, VLNaturalScreenSize().height);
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
            targetFrame = [self frameForScene:scene];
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
    self.windowLevel = kVLOverlayWindowLevel;

    // 透明背景，不阻挡下层
    self.backgroundColor = [UIColor clearColor];

    // 设置 rootViewController (iOS 13+ 必需)
    // 使用自定义 VC，不干扰应用的屏幕方向
    VLLDOverlayViewController *vc = [[VLLDOverlayViewController alloc] init];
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
    // 旋转后立刻把自身 frame 归一化到当前界面方向，避免下一次打开面板时用到竖屏尺寸
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onDeviceOrientationChanged)
                                                 name:UIDeviceOrientationDidChangeNotification
                                               object:nil];
}

- (void)windowDidBecomeVisible:(NSNotification *)notification {
    [self attachActiveSceneIfNeeded];
    self.windowLevel = kVLOverlayWindowLevel;
    self.hidden = NO;
}

- (void)onDeviceOrientationChanged {
    // 通知里的方向可能还没同步到场景，延迟一拍再对齐 frame
    dispatch_async(dispatch_get_main_queue(), ^{
        [self attachActiveSceneIfNeeded];
    });
}

+ (void)bringToFront {
    VLLDOverlayWindow *overlay = [self shared];
    [overlay attachActiveSceneIfNeeded];

    overlay.windowLevel = kVLOverlayWindowLevel;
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
