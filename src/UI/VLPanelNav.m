/**
 * VansonLoader L2.7 - VLPanelNav
 * 导航栏、Tab切换、SML缩放、拖动焦点、显示隐藏、屏幕旋转
 */

#import "VLPanel+Internal.h"

static CGRect VLPanelSafeFrame(VLLDPanelImpl *panel) {
    [panel layoutIfNeeded];
    return VLSafeBoundsForView(panel);
}

static CGSize VLPanelSizeForSafeFrame(CGRect safeFrame) {
    CGFloat safeW = CGRectGetWidth(safeFrame);
    CGFloat safeH = CGRectGetHeight(safeFrame);
    CGFloat longSide = MAX(safeW, safeH);
    CGFloat shortSide = MIN(safeW, safeH);
    return CGSizeMake(MIN(longSide * 0.94, 560), shortSide * 0.85);
}

// 当前前台 app 的窗口：横竖屏以它为准，比我们自己窗口的 bounds 可靠
static UIWindow *VLForegroundAppWindow(void) {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            if (![scene.session.role isEqualToString:UIWindowSceneSessionRoleApplication]) continue;
            if (scene.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (w.hidden || w.alpha < 0.01 || !w.rootViewController) continue;
                if (CGRectIsEmpty(w.bounds)) continue;
                return w;
            }
        }
    }
    return nil;
}

// 显示区域（屏幕坐标系）：前台 app 窗口 → 场景坐标空间 → 按当前方向旋转过的屏幕尺寸
static CGRect VLDisplayBoundsForCurrentInterface(void) {
    UIWindow *appWin = VLForegroundAppWindow();
    if (appWin) return appWin.bounds;

    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            if (scene.activationState != UISceneActivationStateForegroundActive) continue;
            CGRect space = ((UIWindowScene *)scene).coordinateSpace.bounds;
            if (!CGRectIsEmpty(space)) return space;
        }
    }

    CGSize nat = [UIScreen mainScreen].bounds.size;
    nat = CGSizeMake(MIN(nat.width, nat.height), MAX(nat.width, nat.height));
    UIDeviceOrientation d = [UIDevice currentDevice].orientation;
    CGSize want = UIDeviceOrientationIsLandscape(d) ? CGSizeMake(nat.height, nat.width) : nat;
    return CGRectMake(0, 0, want.width, want.height);
}

@implementation VLLDPanelImpl (Nav)

#pragma mark - NavBar

- (void)setupNavBar:(CGFloat)w {
    CGFloat navH = 44;
    self.navBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, navH)];
    self.navBar.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.28];
    [self.bgView addSubview:self.navBar];

    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(0, navH - 1, w, 1)];
    sep.backgroundColor = VLStrokeColor();
    [self.navBar addSubview:sep];

    CGFloat x = 12;

    // Logo
    UIView *logo = [[UIView alloc] initWithFrame:CGRectMake(x, 10, 24, 24)];
    logo.tag = 8800;
    logo.backgroundColor = [VLAccentColor() colorWithAlphaComponent:0.10];
    logo.layer.cornerRadius = 8;
    logo.layer.borderWidth = 1.5;
    logo.layer.borderColor = [VLAccentColor() colorWithAlphaComponent:0.38].CGColor;
    [self.navBar addSubview:logo];

    UIImage *iconImg = IC([[NSUserDefaults standardUserDefaults] stringForKey:@"Vanson_SelectedIcon"] ?: @"floating_button");
    if (!iconImg) iconImg = IC(@"floating_button");
    if (iconImg) {
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(2, 2, 20, 20)];
        iv.image = iconImg;
        iv.contentMode = UIViewContentModeScaleAspectFill;
        iv.clipsToBounds = YES;
        iv.layer.cornerRadius = 4;
        [logo addSubview:iv];
    } else {
        UILabel *vl = [[UILabel alloc] initWithFrame:logo.bounds];
        vl.text = @"V";
        vl.textColor = VLAccentColor();
        vl.font = [UIFont fontWithName:@"Menlo-Bold" size:13];
        vl.textAlignment = NSTextAlignmentCenter;
        [logo addSubview:vl];
    }
    x += 28;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(x, 0, 100, navH)];
    title.text = @"VansonLoader";
    title.textColor = VLAccentColor();
    title.font = [UIFont fontWithName:@"Menlo-Bold" size:13];
    [self.navBar addSubview:title];
    x += 102;

    UIView *navSep = [[UIView alloc] initWithFrame:CGRectMake(x, 12, 1, 20)];
    navSep.backgroundColor = VLStrokeColor();
    [self.navBar addSubview:navSep];
    x += 6;

    CGFloat rx = w - 12;

    // 关闭按钮
    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    rx -= 26;
    closeBtn.frame = CGRectMake(rx, 10, 24, 24);
    [closeBtn setTitle:@"X" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[VLAccentColor() colorWithAlphaComponent:0.58] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    closeBtn.layer.cornerRadius = 12;
    closeBtn.backgroundColor = [VLAccentColor() colorWithAlphaComponent:0.08];
    [closeBtn addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.navBar addSubview:closeBtn];
    rx -= 5;

    // SML按钮
    NSArray *szTitles = @[@"S", @"M", @"L"];
    NSMutableArray *szBtns = [NSMutableArray array];
    for (NSInteger i = 2; i >= 0; i--) {
        rx -= 24;
        UIButton *sb = [UIButton buttonWithType:UIButtonTypeCustom];
        sb.frame = CGRectMake(rx, 12, 22, 20);
        [sb setTitle:szTitles[i] forState:UIControlStateNormal];
        sb.titleLabel.font = [UIFont fontWithName:@"Menlo-Bold" size:9];
        sb.layer.cornerRadius = 4;
        sb.layer.borderWidth = 1;
        sb.tag = i;
        [sb addTarget:self action:@selector(onSizeTap:) forControlEvents:UIControlEventTouchUpInside];
        [self.navBar addSubview:sb];
        [szBtns insertObject:sb atIndex:0];
    }
    self.sizeButtons = szBtns;

    // Tab按钮
    CGFloat tabAreaW = rx - x - 4;
    UIScrollView *tabScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(x, 0, tabAreaW, navH)];
    tabScroll.showsHorizontalScrollIndicator = NO;
    tabScroll.bounces = NO;
    tabScroll.clipsToBounds = YES;
    [self.navBar addSubview:tabScroll];

    NSArray *tabTitles = @[VL(@"Tab_Mem"), VL(@"Toolbox_Title"), VL(@"Tab_Assist"), VL(@"Tab_About")];
    NSMutableArray *tabs = [NSMutableArray array];
    UIFont *tabFont = [UIFont boldSystemFontOfSize:11];
    CGFloat tx = 0;
    for (NSInteger i = 0; i < (NSInteger)tabTitles.count; i++) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        CGFloat tw = [tabTitles[i] sizeWithAttributes:@{NSFontAttributeName: tabFont}].width + 20;
        btn.frame = CGRectMake(tx, 9, tw, 26);
        [btn setTitle:tabTitles[i] forState:UIControlStateNormal];
        btn.titleLabel.font = tabFont;
        btn.layer.cornerRadius = 13;
        btn.tag = i;
        [btn addTarget:self action:@selector(onNavTabTap:) forControlEvents:UIControlEventTouchUpInside];
        [tabScroll addSubview:btn];
        [tabs addObject:btn];
        tx += tw + 3;
    }
    tabScroll.contentSize = CGSizeMake(tx, navH);
    if (tx < tabAreaW) {
        CGFloat insetX = (tabAreaW - tx) / 2;
        tabScroll.contentInset = UIEdgeInsetsMake(0, insetX, 0, insetX);
    }
    self.navTabButtons = tabs;

    [self updateNavTabHighlight];
    [self updateSizeHighlight];
}

- (void)onNavTabTap:(UIButton *)btn {
    [self switchToTab:(VLMainTab)btn.tag animated:YES];
}

- (void)updateNavTabHighlight {
    UIColor *cyan = VLAccentColor();
    for (UIButton *btn in self.navTabButtons) {
        BOOL active = (btn.tag == self.currentTab);
        if (active) {
            btn.backgroundColor = [cyan colorWithAlphaComponent:0.12];
            btn.layer.borderWidth = 1;
            btn.layer.borderColor = [cyan colorWithAlphaComponent:0.3].CGColor;
            [btn setTitleColor:cyan forState:UIControlStateNormal];
        } else {
            btn.backgroundColor = [UIColor clearColor];
            btn.layer.borderWidth = 0;
            [btn setTitleColor:[cyan colorWithAlphaComponent:0.4] forState:UIControlStateNormal];
        }
    }
}

- (void)onSizeTap:(UIButton *)btn {
    self.currentSize = btn.tag;
    [self updateSizeHighlight];
    [self applySize];
}

- (void)updateSizeHighlight {
    UIColor *cyan = VLAccentColor();
    for (UIButton *btn in self.sizeButtons) {
        BOOL active = (btn.tag == self.currentSize);
        btn.layer.borderColor = active ? cyan.CGColor : [cyan colorWithAlphaComponent:0.2].CGColor;
        [btn setTitleColor:active ? cyan : [cyan colorWithAlphaComponent:0.35] forState:UIControlStateNormal];
        btn.backgroundColor = active ? [cyan colorWithAlphaComponent:0.1] : [UIColor clearColor];
    }
}

- (void)applySize {
    CGFloat scale = 1.0;
    if (self.currentSize == 0) scale = 0.6;
    else if (self.currentSize == 1) scale = 0.8;
    scale *= self.portraitBaseScale;

    [UIView animateWithDuration:0.25 delay:0 usingSpringWithDamping:0.85
          initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        self.bgView.transform = CGAffineTransformMakeScale(scale, scale);
    } completion:nil];
}

#pragma mark - Tab Switching

- (void)switchToTab:(VLMainTab)tab animated:(BOOL)animated {
    self.currentTab = tab;
    [self updateNavTabHighlight];

    void (^doSwitch)(void) = ^{
        self.pageMemory.hidden = (tab != VLMainTabMemory);
        self.pageToolbox.hidden = (tab != VLMainTabToolbox);
        self.pageTools.hidden = (tab != VLMainTabTools);
        self.pageAbout.hidden = (tab != VLMainTabAbout);
    };

    if (animated) {
        [UIView animateWithDuration:0.15 animations:^{
            self.pageMemory.alpha = (tab == VLMainTabMemory) ? 1 : 0;
            self.pageToolbox.alpha = (tab == VLMainTabToolbox) ? 1 : 0;
            self.pageTools.alpha = (tab == VLMainTabTools) ? 1 : 0;
            self.pageAbout.alpha = (tab == VLMainTabAbout) ? 1 : 0;
        } completion:^(BOOL f) { doSwitch(); }];
    } else {
        self.pageMemory.alpha = (tab == VLMainTabMemory) ? 1 : 0;
        self.pageToolbox.alpha = (tab == VLMainTabToolbox) ? 1 : 0;
        self.pageTools.alpha = (tab == VLMainTabTools) ? 1 : 0;
        self.pageAbout.alpha = (tab == VLMainTabAbout) ? 1 : 0;
        doSwitch();
    }

    [self updateContentSize];

    if (tab == VLMainTabToolbox) {
        UIView *tbPager = [self.pageToolbox viewWithTag:3002];
        BOOL needsPager = (self.currentSubTab != VLToolboxSubWatch && self.currentSubTab != VLToolboxSubBrowser);
        tbPager.hidden = !needsPager;

        if (self.currentSubTab == VLToolboxSubWatch) {
            self.tbTable.hidden = YES;
            self.browserFusionView.hidden = YES;
            [self stopBrowserRefreshTimer];
            [self showWatchFusionView];
        } else if (self.currentSubTab == VLToolboxSubBrowser) {
            self.tbTable.hidden = YES;
            self.watchFusionView.hidden = YES;
            [self showBrowserFusionView];
        } else {
            self.tbTable.hidden = NO;
            self.watchFusionView.hidden = YES;
            self.browserFusionView.hidden = YES;
            [self stopBrowserRefreshTimer];
        }
        [self rebuildTbBottomButtons];
    } else {
        [self stopBrowserRefreshTimer];
    }
}

- (void)updateContentSize {
    UIView *activePage = nil;
    switch (self.currentTab) {
        case VLMainTabMemory: activePage = self.pageMemory; break;
        case VLMainTabToolbox: activePage = self.pageToolbox; break;
        case VLMainTabTools: activePage = self.pageTools; break;
        case VLMainTabAbout: activePage = self.pageAbout; break;
    }
    if (activePage) {
        self.panelBody.contentSize = activePage.frame.size;
    }
    self.panelBody.contentOffset = CGPointZero;
}

#pragma mark - Hit Test / Drag / Focus

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden || self.alpha < 0.01) return nil;

    if (CGRectContainsPoint(self.bgView.frame, point)) {
        if (self.isFocused) {
            CGPoint bgPoint = [self convertPoint:point toView:self.bgView];
            return [self.bgView hitTest:bgPoint withEvent:event];
        } else {
            return self;
        }
    }

    if (g_touchPassthroughMode) return nil;
    if (self.isFocused) return self;
    return nil;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = [touches anyObject];
    CGPoint point = [touch locationInView:self];

    if (CGRectContainsPoint(self.bgView.frame, point)) {
        self.dragStartPoint = point;
        self.bgStartCenter = self.bgView.center;
        if (!self.isFocused) [self setFocused:YES animated:YES];
        return;
    }

    if (self.isFocused) [self setFocused:NO animated:YES];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.isFocused) return;
    UITouch *touch = [touches anyObject];
    CGPoint point = [touch locationInView:self];

    CGFloat dx = point.x - self.dragStartPoint.x;
    CGFloat dy = point.y - self.dragStartPoint.y;
    CGPoint newCenter = CGPointMake(self.bgStartCenter.x + dx, self.bgStartCenter.y + dy);

    CGRect safeFrame = VLPanelSafeFrame(self);
    CGFloat halfW = self.bgView.frame.size.width / 2;
    CGFloat halfH = self.bgView.frame.size.height / 2;
    CGFloat minX = CGRectGetMinX(safeFrame) + halfW;
    CGFloat maxX = CGRectGetMaxX(safeFrame) - halfW;
    CGFloat minY = CGRectGetMinY(safeFrame) + halfH;
    CGFloat maxY = CGRectGetMaxY(safeFrame) - halfH;
    newCenter.x = (minX <= maxX) ? MAX(minX, MIN(maxX, newCenter.x)) : CGRectGetMidX(safeFrame);
    newCenter.y = (minY <= maxY) ? MAX(minY, MIN(maxY, newCenter.y)) : CGRectGetMidY(safeFrame);

    self.bgView.center = newCenter;
}

- (void)setFocused:(BOOL)focused animated:(BOOL)animated {
    if (self.isFocused == focused) return;
    self.isFocused = focused;

    void (^animations)(void) = ^{
        self.dimView.alpha = focused ? 1 : 0;
        self.bgView.alpha = focused ? 1.0 : 0.3;
    };

    if (animated) [UIView animateWithDuration:0.25 animations:animations];
    else animations();
}

- (void)onDimTap {
    if (self.isFocused) [self setFocused:NO animated:YES];
}

#pragma mark - Show/Hide

- (void)vl_normalizeWindowGeometry {
    UIWindow *win = self.window;
    if (!win) return;

    CGRect target = VLDisplayBoundsForCurrentInterface();
    if (!CGRectIsEmpty(target) && !CGSizeEqualToSize(win.bounds.size, target.size)) {
        // 覆盖窗口的形状必须跟当前界面方向一致：横屏时若还是竖屏尺寸，
        // 面板会按竖屏算出 560×334 再乘 0.66 的竖屏基准缩放，看起来就「小一圈」。
        win.frame = target;
        [win layoutIfNeeded];
    }
    if (!CGRectEqualToRect(self.frame, win.bounds)) self.frame = win.bounds;
    if (!CGRectEqualToRect(self.dimView.frame, self.bounds)) self.dimView.frame = self.bounds;
    // safeAreaInsets 要过一次布局才会从窗口传到面板自身
    [self layoutIfNeeded];
}

- (void)vl_updatePortraitBaseScale:(CGRect)safeFrame width:(CGFloat)newW {
    CGFloat safeW = CGRectGetWidth(safeFrame);
    CGFloat safeH = CGRectGetHeight(safeFrame);
    if (safeW < safeH && newW > 1) {
        CGFloat s = (safeW * 0.94) / newW;
        self.portraitBaseScale = (s > 1.0) ? 1.0 : s;
    } else {
        self.portraitBaseScale = 1.0;
    }
}

// 按给定基准尺寸重建面板内容；返回 YES 表示确实重建过
- (BOOL)vl_rebuildForSize:(CGSize)newSize safeFrame:(CGRect)safeFrame {
    [self vl_updatePortraitBaseScale:safeFrame width:newSize.width];

    self.bgView.transform = CGAffineTransformIdentity;
    CGSize oldBase = self.panelBaseSize;
    BOOL same = (fabs(newSize.width - oldBase.width) <= 1 && fabs(newSize.height - oldBase.height) <= 1);

    self.bgView.frame = CGRectMake(0, 0, newSize.width, newSize.height);
    self.bgView.center = VLCenterOfRect(safeFrame);
    if (same) return NO;

    self.panelBaseSize = newSize;
    [self resetFusionViews];
    for (UIView *v in self.bgView.subviews) [v removeFromSuperview];

    [self setupNavBar:newSize.width];

    CGFloat bodyTop = 44;
    self.panelBody = [[UIScrollView alloc] initWithFrame:CGRectMake(0, bodyTop, newSize.width, newSize.height - bodyTop)];
    self.panelBody.showsVerticalScrollIndicator = NO;
    self.panelBody.bounces = YES;
    VLLockVerticalScrollView(self.panelBody);
    [self.bgView addSubview:self.panelBody];

    [self setupMemoryPage:newSize.width];
    [self setupToolboxPage:newSize.width];
    [self setupToolsPage:newSize.width];
    [self setupAboutPage:newSize.width];
    [self switchToTab:self.currentTab animated:NO];
    return YES;
}

- (CGFloat)vl_currentScaleFactor {
    CGFloat scale = 1.0;
    if (self.currentSize == 0) scale = 0.6;
    else if (self.currentSize == 1) scale = 0.8;
    return scale * self.portraitBaseScale;
}

// 首次打开时窗口/安全区的几何量可能还是上一方向的（旋转事务尚未提交），
// 下一个 runloop 再校一次；尺寸确实变了就静默重建，用户看到的就是正确大小。
- (void)vl_settleGeometry {
    if (self.hidden) return;
    [self vl_normalizeWindowGeometry];
    CGRect safeFrame = VLPanelSafeFrame(self);
    CGSize size = VLPanelSizeForSafeFrame(safeFrame);

    if (fabs(size.width - self.panelBaseSize.width) <= 1 &&
        fabs(size.height - self.panelBaseSize.height) <= 1) {
        return;
    }
    [self vl_rebuildForSize:size safeFrame:safeFrame];
    CGFloat scale = [self vl_currentScaleFactor];
    [UIView animateWithDuration:0.12 animations:^{
        self.bgView.transform = CGAffineTransformMakeScale(scale, scale);
    }];
}

- (void)showWithAnimation {
    [self vl_normalizeWindowGeometry];

    CGRect safeFrame = VLPanelSafeFrame(self);
    CGSize panelSize = VLPanelSizeForSafeFrame(safeFrame);
    [self vl_rebuildForSize:panelSize safeFrame:safeFrame];

    self.hidden = NO;
    self.isFocused = YES;
    self.bgView.transform = CGAffineTransformMakeScale(0.9, 0.9);
    self.bgView.alpha = 0;
    self.dimView.alpha = 0;

    CGFloat scale = [self vl_currentScaleFactor];
    [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.8 initialSpringVelocity:0.5 options:0 animations:^{
        self.bgView.transform = CGAffineTransformMakeScale(scale, scale);
        self.bgView.alpha = 1;
        self.dimView.alpha = 1;
    } completion:nil];

    __weak VLLDPanelImpl *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf vl_settleGeometry];
    });
}

- (void)hideWithAnimation {
    [UIView animateWithDuration:0.2 animations:^{
        self.bgView.alpha = 0;
        self.dimView.alpha = 0;
    } completion:^(BOOL finished) {
        self.hidden = YES;
        self.bgView.center = VLCenterOfRect(VLPanelSafeFrame(self));
    }];
}

- (void)close {
    [self hideWithAnimation];
}

#pragma mark - Orientation

- (void)onOrientationChanged {
    if (self.hidden) return;

    [self vl_normalizeWindowGeometry];

    CGRect safeFrame = VLPanelSafeFrame(self);
    CGSize panelSize = VLPanelSizeForSafeFrame(safeFrame);
    BOOL rebuilt = [self vl_rebuildForSize:panelSize safeFrame:safeFrame];

    if (rebuilt) {
        CGFloat scale = [self vl_currentScaleFactor];
        self.bgView.transform = CGAffineTransformMakeScale(scale, scale);
    } else {
        [self applySize];
    }

    __weak VLLDPanelImpl *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf vl_settleGeometry];
    });
}

- (void)resetFusionViews {
    self.watchFusionView = nil; self.watchSlotTable = nil; self.watchHitTable = nil;
    self.watchInspectTable = nil; self.watchInspectToolbar = nil; self.watchBackBtn = nil;
    self.watchNavState = 0; self.watchInspectHit = nil; self.watchInspectLines = nil;
    self.browserFusionView = nil; self.browserTable = nil; self.browserAddrField = nil; self.browserTypeSeg = nil;
}

@end
