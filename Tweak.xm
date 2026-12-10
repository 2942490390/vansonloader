/**
 * VansonLoader L2.7 - Tweak Entry
 * 统一面板架构入口
 */

#import "VansonLoader.h"
#import <objc/runtime.h>

// 全局数据定义
NSMutableArray<VLLDModItem *> *g_ptrItems = nil;
NSMutableArray<VLLDModItem *> *g_rvaItems = nil;
NSMutableArray<VLLDModItem *> *g_sigItems = nil;

// 声明外部变量（由 CoreGuard.m 维护）
extern int64_t _g_puzzle_piece;
static BOOL g_vlFloatingUIInstalled = NO;
static BOOL g_vlAboutChecked = NO;

static NSArray<UIWindow *> *VLAllApplicationWindows(void) {
    NSMutableArray<UIWindow *> *windows = [NSMutableArray array];
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            if (scene.activationState != UISceneActivationStateForegroundActive &&
                scene.activationState != UISceneActivationStateForegroundInactive) continue;
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            [windows addObjectsFromArray:windowScene.windows];
        }
    }
    [windows addObjectsFromArray:UIApplication.sharedApplication.windows];
    return windows;
}

// 全局函数实现 - 使用 extern "C" 确保 C 链接
extern "C" UIWindow *GetSafeWindow(void) {
    // 返回我们的高层级覆盖窗口
    Class overlayClass = NSClassFromString(@"VLLDOverlayWindow");
    if (overlayClass) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        SEL sharedSel = NSSelectorFromString(@"shared");
        if ([overlayClass respondsToSelector:sharedSel]) {
            UIWindow *overlay = [overlayClass performSelector:sharedSel];
            if (overlay) {
                SEL attachSel = NSSelectorFromString(@"attachActiveSceneIfNeeded");
                if ([overlay respondsToSelector:attachSel]) {
                    [overlay performSelector:attachSel];
                }
                overlay.hidden = NO;
                return overlay;
            }
        }
#pragma clang diagnostic pop
    }

    for (UIWindow *w in VLAllApplicationWindows()) {
        if (w.isKeyWindow) return w;
    }
    for (UIWindow *w in VLAllApplicationWindows()) {
        if (!w.hidden && w.alpha > 0.01) return w;
    }
    return VLAllApplicationWindows().firstObject;
}

extern "C" void showToast(NSString *msg) {
    if (msg.length == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *win = GetSafeWindow();
        if (!win) return;

        // 旧实现用固定 200x50 + clipsToBounds，长文案会被截成「0x3…」。
        // 这里改成按文字实测尺寸 + 左右留白，宽度上限取窗口宽度的 92%，超长自动换行。
        CGSize winSize = win.bounds.size;
        if (winSize.width < 1 || winSize.height < 1) winSize = [UIScreen mainScreen].bounds.size;

        static const NSInteger kToastTag = 9911;
        for (UIView *old in win.subviews) {
            if (old.tag == kToastTag) [old removeFromSuperview];
        }

        CGFloat padH = 14.0, padV = 10.0;
        CGFloat maxTextW = MAX(120.0, winSize.width * 0.92 - padH * 2);

        UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
        l.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        l.numberOfLines = 0;
        l.lineBreakMode = NSLineBreakByCharWrapping;
        l.textAlignment = NSTextAlignmentCenter;
        l.textColor = [UIColor whiteColor];
        l.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.85];
        l.layer.cornerRadius = 10;
        l.layer.masksToBounds = YES;
        l.tag = kToastTag;
        l.text = msg;

        CGSize fit = [l sizeThatFits:CGSizeMake(maxTextW, CGFLOAT_MAX)];
        CGFloat w = MIN(winSize.width * 0.92, ceil(fit.width) + padH * 2);
        CGFloat h = ceil(fit.height) + padV * 2;
        l.frame = CGRectMake(0, 0, MAX(w, 96.0), MAX(h, 36.0));
        // 用 bounds 的中心而不是 win.center（center 是相对父视图，窗口本身有变换时会偏）
        l.center = CGPointMake(CGRectGetMidX(win.bounds), CGRectGetMidY(win.bounds));
        l.alpha = 1.0;
        [win addSubview:l];

        [UIView animateWithDuration:0.3 delay:1.0 options:0 animations:^{
            l.alpha = 0;
        } completion:^(BOOL f) {
            [l removeFromSuperview];
        }];
    });
}

static BOOL VLInstallFloatingUIIfPossible(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            VLInstallFloatingUIIfPossible();
        });
        return NO;
    }

    Class btnClass = NSClassFromString(@"VLLDFloatingButton");
    if (!btnClass) return NO;

    Class overlayClass = NSClassFromString(@"VLLDOverlayWindow");
    UIWindow *w = nil;
    if (overlayClass) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        SEL sharedSel = NSSelectorFromString(@"shared");
        if ([overlayClass respondsToSelector:sharedSel]) {
            w = [overlayClass performSelector:sharedSel];
        }
        SEL frontSel = NSSelectorFromString(@"bringToFront");
        if ([overlayClass respondsToSelector:frontSel]) {
            [overlayClass performSelector:frontSel];
        }
#pragma clang diagnostic pop
    }
    if (!w) w = GetSafeWindow();
    if (!w) return NO;
    if (CGRectIsEmpty(w.bounds)) return NO;
    w.hidden = NO;
    w.alpha = 1.0;
    w.userInteractionEnabled = YES;

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    SEL sel = NSSelectorFromString(@"sharedButton");
    if ([btnClass respondsToSelector:sel]) {
        UIView *btn = [btnClass performSelector:sel];
        if (btn) {
            if (btn.superview != w) {
                [btn removeFromSuperview];
                [w addSubview:btn];
            }
            btn.hidden = NO;
            btn.alpha = MAX(btn.alpha, 1.0);
            [w bringSubviewToFront:btn];
            SEL layoutSel = NSSelectorFromString(@"updatePositionForCurrentWindowIfNeeded");
            if ([btn respondsToSelector:layoutSel]) {
                [btn performSelector:layoutSel];
            }
        }
    }
#pragma clang diagnostic pop

    Class panelClass = NSClassFromString(@"VLLDPanel");
    if (panelClass) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        SEL initSel = NSSelectorFromString(@"initializeIfNeeded");
        if ([panelClass respondsToSelector:initSel]) {
            [panelClass performSelector:initSel];
        }
#pragma clang diagnostic pop
    }

    Class aboutClass = NSClassFromString(@"VLLDAbout");
    if (aboutClass && !g_vlAboutChecked) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        SEL checkSel = NSSelectorFromString(@"checkDisclaimerOnLaunch");
        if ([aboutClass respondsToSelector:checkSel]) {
            [aboutClass performSelector:checkSel];
            g_vlAboutChecked = YES;
        }
#pragma clang diagnostic pop
    }

    g_vlFloatingUIInstalled = YES;
    return YES;
}

static void VLScheduleFloatingUIInstall(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        VLInstallFloatingUIIfPossible();
    });
}

%ctor {
    // 加载配置
    [VLLDModParser loadConfig];

    dispatch_async(dispatch_get_main_queue(), ^{
        VLInstallFloatingUIIfPossible();
        __block NSInteger retry = 0;
        NSTimer *timer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
            retry++;
            BOOL installed = VLInstallFloatingUIIfPossible();
            if ((installed && retry >= 8) || retry >= 120) {
                [timer invalidate];
            }
        }];
        [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];

        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
            VLScheduleFloatingUIInstall();
        }];
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
            VLScheduleFloatingUIInstall();
        }];
        [center addObserverForName:UIWindowDidBecomeVisibleNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
            VLScheduleFloatingUIInstall();
        }];
        if (@available(iOS 13.0, *)) {
            [center addObserverForName:UISceneDidActivateNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
                VLScheduleFloatingUIInstall();
            }];
        }
    });
}
