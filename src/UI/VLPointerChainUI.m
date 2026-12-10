/**
 * VansonLoader - 地址操作 / 指针链 UI 实现
 * 横竖屏自适应：操作面板横屏两列、竖屏单列；配置弹窗横屏一行、竖屏堆叠
 */

#import "VLPointerChainUI.h"
#include <stdlib.h>
#import "VLPanel+Internal.h"
#import "../Utils/VLLocalization.h"

extern UIWindow *GetSafeWindow(void);
extern void showToast(NSString *msg);

static CGFloat gVLOverlayScale = 1.0;

void VLSetOverlayScale(CGFloat scale) {
    gVLOverlayScale = (scale > 0.1 ? scale : 1.0);
}

CGFloat VLGetOverlayScale(void) {
    CGFloat s = gVLOverlayScale;
    if (s > 1.0) s = 1.0;
    if (s < 0.5) s = 0.5;
    return s;
}

// 弹层整体再收紧一点：此前按 1.0 铺满仍然偏大，这里在 S/M/L 缩放之上再乘一个系数，
// 让弹层在 L 档约占屏幕一半多一点，和主面板的字号/留白观感对齐。
static const CGFloat kVLTightFactor = 0.80;

// 布局尺寸 × 该系数 = 屏幕上的实际尺寸
static CGFloat VLOverlayVisualScale(void) {
    return VLGetOverlayScale() * kVLTightFactor;
}

// 弹层跟随主面板 S/M/L 缩放：布局按原始尺寸算，统一用 transform 缩小
static void VLScaleOverlayCard(UIView *card) {
    CGFloat s = VLOverlayVisualScale();
    if (fabs(s - 1.0) > 0.001) {
        card.transform = CGAffineTransformMakeScale(s, s);
    }
}

static UIColor *VLCUIBackground(void) {
    return [UIColor colorWithRed:0.043 green:0.047 blue:0.063 alpha:1.0];
}

static UIColor *VLCUISurface(void) {
    return [UIColor colorWithRed:0.11 green:0.12 blue:0.135 alpha:1.0];
}

static UIColor *VLCUIAccent(void) {
    return [UIColor colorWithRed:0.18 green:0.96 blue:0.86 alpha:1.0];
}

static UIColor *VLCUIStroke(void) {
    return [[UIColor cyanColor] colorWithAlphaComponent:0.16];
}

static UIColor *VLCUIGreen(void)  { return [UIColor colorWithRed:0.29 green:0.87 blue:0.50 alpha:1.0]; }
static UIColor *VLCUITeal(void)   { return [UIColor colorWithRed:0.18 green:0.83 blue:0.75 alpha:1.0]; }
static UIColor *VLCUIOrange(void) { return [UIColor colorWithRed:0.96 green:0.62 blue:0.04 alpha:1.0]; }
static UIColor *VLCUIOrangeRed(void) { return [UIColor colorWithRed:0.98 green:0.45 blue:0.09 alpha:1.0]; }
static UIColor *VLCUIPurple(void) { return [UIColor colorWithRed:0.66 green:0.33 blue:0.97 alpha:1.0]; }
static UIColor *VLCUIBlue(void)   { return [UIColor colorWithRed:0.15 green:0.55 blue:1.00 alpha:1.0]; }
static UIColor *VLCUIRed(void)    { return [UIColor colorWithRed:0.94 green:0.30 blue:0.30 alpha:1.0]; }

static UIFont *VLCUIMono(CGFloat size, BOOL bold) {
    UIFont *f = [UIFont fontWithName:(bold ? @"Menlo-Bold" : @"Menlo") size:size];
    return f ?: [UIFont boldSystemFontOfSize:size];
}

static UIViewController *VLCUITopController(void) {
    UIViewController *root = GetSafeWindow().rootViewController;
    while (root.presentedViewController) root = root.presentedViewController;
    return root;
}

#pragma mark - Options

@implementation VLLDPtrChainOptions
- (instancetype)init {
    if (self = [super init]) {
        _levels = 7;
        _maxOffset = 0x2000;
        _nodesPerLevel = 50000;
        _deepScan = NO;
        _maxChains = 50000;
        _moduleName = nil;
    }
    return self;
}
@end

#pragma mark - 长按操作面板

@interface VLLDAddressActionSheet ()
@property (nonatomic, strong) UIView *dimView;
@property (nonatomic, strong) UIView *cardView;
@property (nonatomic, copy) void (^handler)(VLAddressAction);
@property (nonatomic, assign) uint64_t address;
@property (nonatomic, copy) NSString *valueText;
@property (nonatomic, copy) NSString *titleText;
@end

@implementation VLLDAddressActionSheet {
    CGSize _vlBuiltSize;
}

+ (void)showForAddress:(uint64_t)address
                 title:(NSString *)title
             valueText:(nullable NSString *)valueText
               handler:(void (^)(VLAddressAction action))handler {
    UIWindow *window = GetSafeWindow();
    if (!window) return;

    VLLDAddressActionSheet *sheet = [[VLLDAddressActionSheet alloc] initWithFrame:window.bounds];
    sheet.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    sheet.address = address;
    sheet.valueText = valueText;
    sheet.titleText = title;
    sheet.handler = handler;
    [sheet buildUI];
    [window addSubview:sheet];
    [sheet animateIn];
}

// 以主悬浮窗 bgView 的几何中心为锚点换算到当前弹层坐标系；
// 拿不到面板时回退到整窗中心，保证永远不会贴边/出窗。
- (CGPoint)vlCenterInPanel {
    CGPoint fallback = CGPointMake(self.bounds.size.width / 2, self.bounds.size.height / 2);
    if (!g_panel || !g_panel.bgView) return fallback;
    CGPoint center = CGPointMake(g_panel.bgView.bounds.size.width / 2,
                                 g_panel.bgView.bounds.size.height / 2);
    CGPoint p = [g_panel.bgView convertPoint:center toView:self];
    if (!isfinite(p.x) || !isfinite(p.y)) return fallback;
    return p;
}

- (void)buildUI {
    self.backgroundColor = [UIColor clearColor];

    self.dimView = [[UIView alloc] initWithFrame:self.bounds];
    self.dimView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.dimView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    self.dimView.alpha = 0;
    [self addSubview:self.dimView];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismiss)];
    [self.dimView addGestureRecognizer:tap];

    NSArray *titles = @[
        VL(@"PtrMenu_CopyAddr"),
        VL(@"PtrMenu_CopyValue"),
        VL(@"PtrMenu_OffsetCalc"),
        VL(@"PtrMenu_ChainSearch"),
        VL(@"PtrMenu_Goto"),
        VL(@"PtrMenu_JumpPtr"),
        VL(@"PtrMenu_Breakpoint"),
        VL(@"PtrMenu_SigCompare"),
        VL(@"PtrMenu_Matrix"),
        VL(@"PtrMenu_Disasm")
    ];
    NSArray<UIColor *> *colors = @[
        VLCUIGreen(), VLCUITeal(), VLCUIBlue(), VLCUIRed(), VLCUIBlue(),
        VLCUIPurple(), VLCUIOrange(), VLCUITeal(),
        [UIColor colorWithRed:1.0 green:0.85 blue:0.28 alpha:1.0],
        [UIColor colorWithRed:0.62 green:0.66 blue:1.0 alpha:1.0]
    ];

    BOOL twoColumn = (self.bounds.size.width > self.bounds.size.height);
    NSInteger cols = twoColumn ? 2 : 1;
    NSInteger rows = (NSInteger)ceil((double)titles.count / (double)cols);

    CGFloat margin = 12;
    CGFloat gap = 8;
    CGFloat itemH = twoColumn ? 46 : 44;
    CGFloat headerH = 46;
    CGFloat cardW = twoColumn ? MIN(self.bounds.size.width - 48, 660)
                              : MIN(self.bounds.size.width - 40, 380);
    CGFloat itemW = twoColumn ? (cardW - margin * 2 - gap) / 2
                              : cardW - margin * 2;
    CGFloat cardH = headerH + rows * itemH + (rows - 1) * gap + margin;

    self.cardView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cardW, cardH)];
    self.cardView.backgroundColor = [UIColor colorWithRed:0.06 green:0.065 blue:0.075 alpha:0.98];
    self.cardView.layer.cornerRadius = 14;
    self.cardView.layer.borderWidth = 0.8;
    self.cardView.layer.borderColor = VLCUIStroke().CGColor;
    self.cardView.clipsToBounds = YES;
    [self addSubview:self.cardView];

    // 跟随主面板缩放；在主悬浮窗（bgView）内水平+垂直居中，而不是贴到整窗底部
    VLScaleOverlayCard(self.cardView);
    CGFloat vs = VLOverlayVisualScale();
    CGFloat visW = cardW * vs, visH = cardH * vs;
    CGPoint c = [self vlCenterInPanel];
    // 面板比卡片还小时（小屏 + S 档），夹到窗口内，避免出屏
    c.x = MAX(visW / 2 + 8, MIN(self.bounds.size.width - visW / 2 - 8, c.x));
    c.y = MAX(visH / 2 + 8, MIN(self.bounds.size.height - visH / 2 - 8, c.y));
    self.cardView.center = c;

    UILabel *addrLabel = [[UILabel alloc] initWithFrame:CGRectMake(56, 0, cardW - 112, headerH)];
    addrLabel.text = self.titleText;
    addrLabel.font = VLCUIMono(16, YES);
    addrLabel.textColor = [UIColor whiteColor];
    addrLabel.textAlignment = NSTextAlignmentCenter;
    addrLabel.adjustsFontSizeToFitWidth = YES;
    addrLabel.minimumScaleFactor = 0.6;
    [self.cardView addSubview:addrLabel];

    CGFloat closeSize = twoColumn ? 30 : 28;
    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    closeBtn.frame = CGRectMake(cardW - closeSize - 12, (headerH - closeSize) / 2, closeSize, closeSize);
    closeBtn.layer.cornerRadius = closeSize / 2;
    closeBtn.layer.borderWidth = 1.5;
    closeBtn.layer.borderColor = VLCUIRed().CGColor;
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [closeBtn setTitleColor:VLCUIRed() forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:closeSize * 0.5];
    [closeBtn addTarget:self action:@selector(dismiss) forControlEvents:UIControlEventTouchUpInside];
    [self.cardView addSubview:closeBtn];

    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        // 两列：先填左列再填右列（与设计稿一致）
        NSInteger col = twoColumn ? (i / rows) : 0;
        NSInteger row = twoColumn ? (i % rows) : i;
        CGFloat x = margin + col * (itemW + gap);
        CGFloat y = headerH + row * (itemH + gap);

        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(x, y, itemW, itemH);
        btn.tag = i;
        btn.backgroundColor = VLCUISurface();
        btn.layer.cornerRadius = 10;
        btn.layer.borderWidth = 0.6;
        btn.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06].CGColor;
        [btn setTitle:titles[i] forState:UIControlStateNormal];
        [btn setTitleColor:colors[i] forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
        [btn addTarget:self action:@selector(onRowTap:) forControlEvents:UIControlEventTouchUpInside];
        [self.cardView addSubview:btn];
    }
    _vlBuiltSize = self.bounds.size;
}

// 旋转后 bounds 变了：整块重建（单列/两列、宽度、贴底位置都依赖方向）
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!self.cardView) return;
    CGSize s = self.bounds.size;
    if (s.width < 1 || s.height < 1) return;
    if (fabs(s.width - _vlBuiltSize.width) < 1 && fabs(s.height - _vlBuiltSize.height) < 1) return;

    for (UIView *v in [self.subviews copy]) [v removeFromSuperview];
    [self buildUI];
    self.dimView.alpha = 1;
}

- (void)onRowTap:(UIButton *)sender {
    VLAddressAction action = (VLAddressAction)sender.tag;
    void (^handler)(VLAddressAction) = self.handler;
    [self dismiss];
    if (handler) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.16 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            handler(action);
        });
    }
}

- (void)animateIn {
    CGFloat s = VLOverlayVisualScale();
    CGPoint finalCenter = self.cardView.center;
    self.cardView.center = CGPointMake(finalCenter.x, self.bounds.size.height + self.cardView.bounds.size.height * s / 2);
    [UIView animateWithDuration:0.22 animations:^{
        self.dimView.alpha = 1;
        self.cardView.center = finalCenter;
    }];
}

- (void)dismiss {
    CGFloat s = VLOverlayVisualScale();
    [UIView animateWithDuration:0.18 animations:^{
        self.dimView.alpha = 0;
        self.cardView.center = CGPointMake(self.cardView.center.x,
                                           self.bounds.size.height + self.cardView.bounds.size.height * s / 2);
    } completion:^(BOOL finished) {
        [self removeFromSuperview];
    }];
}

@end

#pragma mark - 硬件断点类型

size_t VLWatchBytesForAddress(uint64_t address, size_t preferred) {
    if (preferred > 8) preferred = 8;
    if (preferred < 1) preferred = 1;
    // 硬件 watchpoint 要求地址按宽度对齐，没对齐就降一档
    while (preferred > 1 && (address % preferred) != 0) preferred >>= 1;
    return preferred;
}

@interface VLLDBpSheetView : UIView
@property (nonatomic, copy) void (^onSelect)(NSInteger type);
@property (nonatomic, strong) UIView *cardView;
@property (nonatomic, strong) UIView *dimView;
@end

@implementation VLLDBpSheetView {
    uint64_t _address;
}

- (instancetype)initWithFrame:(CGRect)frame address:(uint64_t)address {
    if (self = [super initWithFrame:frame]) {
        _address = address;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self build];
    }
    return self;
}

- (void)build {
    self.backgroundColor = [UIColor clearColor];
    self.dimView = [[UIView alloc] initWithFrame:self.bounds];
    self.dimView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.dimView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    [self addSubview:self.dimView];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismiss)];
    [self.dimView addGestureRecognizer:tap];

    CGFloat margin = 16;
    CGFloat w = MIN(self.bounds.size.width - margin * 2, 430);
    CGFloat itemH = 44, gap = 8;
    NSArray *rows = @[VL(@"PtrBp_Read"), VL(@"PtrBp_Write"), VL(@"PtrBp_ReadWrite")];
    NSArray *types = @[ @1, @0, @2 ];   // 读=1 写=0 读写=2，与 VLWatchType 数值一致
    NSArray *colors = @[VLCUIGreen(), VLCUIOrange(), VLCUIBlue()];

    CGFloat titleH = 30, subH = 22, pad = 12;
    CGFloat cardH = pad + titleH + subH + gap + itemH * 3 + gap * 2 + itemH + pad;
    self.cardView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, cardH)];
    self.cardView.backgroundColor = [UIColor colorWithRed:0.09 green:0.10 blue:0.12 alpha:0.97];
    self.cardView.layer.cornerRadius = 16;
    self.cardView.layer.borderWidth = 0.8;
    self.cardView.layer.borderColor = VLCUIStroke().CGColor;
    self.cardView.clipsToBounds = YES;
    [self addSubview:self.cardView];
    VLScaleOverlayCard(self.cardView);
    CGPoint c = CGPointMake(self.bounds.size.width / 2, self.bounds.size.height / 2);
    if (g_panel && g_panel.bgView) {
        CGPoint pc = CGPointMake(g_panel.bgView.bounds.size.width / 2,
                                 g_panel.bgView.bounds.size.height / 2);
        c = [g_panel.bgView convertPoint:pc toView:self];
    }
    self.cardView.center = c;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, pad, w, titleH)];
    title.text = VL(@"PtrBp_Title");
    title.font = [UIFont boldSystemFontOfSize:16];
    title.textColor = [UIColor whiteColor];
    title.textAlignment = NSTextAlignmentCenter;
    [self.cardView addSubview:title];

    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(10, pad + titleH, w - 20, subH)];
    sub.text = [NSString stringWithFormat:VL(@"PtrBp_Subtitle"),
                [NSString stringWithFormat:@"0x%llX", (unsigned long long)_address]];
    sub.font = [UIFont systemFontOfSize:11.5];
    sub.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.55];
    sub.textAlignment = NSTextAlignmentCenter;
    sub.adjustsFontSizeToFitWidth = YES;
    sub.minimumScaleFactor = 0.8;
    [self.cardView addSubview:sub];

    CGFloat y = pad + titleH + subH + gap;
    for (NSInteger i = 0; i < (NSInteger)rows.count; i++) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(pad, y, w - pad * 2, itemH);
        btn.tag = [types[i] integerValue];
        btn.backgroundColor = [VLCUISurface() colorWithAlphaComponent:0.9];
        btn.layer.cornerRadius = 10;
        btn.layer.borderWidth = 0.6;
        btn.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.08].CGColor;
        [btn setTitle:rows[i] forState:UIControlStateNormal];
        [btn setTitleColor:colors[i] forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont boldSystemFontOfSize:14.5];
        [btn addTarget:self action:@selector(onPick:) forControlEvents:UIControlEventTouchUpInside];
        [self.cardView addSubview:btn];
        y += itemH + gap;
    }

    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeCustom];
    cancel.frame = CGRectMake(pad, y, w - pad * 2, itemH);
    cancel.backgroundColor = [UIColor colorWithWhite:1 alpha:0.05];
    cancel.layer.cornerRadius = 10;
    [cancel setTitle:VL(@"Alert_Cancel") forState:UIControlStateNormal];
    [cancel setTitleColor:[[UIColor whiteColor] colorWithAlphaComponent:0.75] forState:UIControlStateNormal];
    cancel.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [cancel addTarget:self action:@selector(dismiss) forControlEvents:UIControlEventTouchUpInside];
    [self.cardView addSubview:cancel];
}

- (void)onPick:(UIButton *)sender {
    NSInteger type = sender.tag;
    void (^cb)(NSInteger) = self.onSelect;
    [UIView animateWithDuration:0.15 animations:^{
        self.dimView.alpha = 0;
        self.cardView.alpha = 0;
    } completion:^(BOOL f) {
        [self removeFromSuperview];
        if (cb) cb(type);
    }];
}

- (void)dismiss {
    [UIView animateWithDuration:0.15 animations:^{
        self.dimView.alpha = 0;
        self.cardView.alpha = 0;
    } completion:^(BOOL f) { [self removeFromSuperview]; }];
}

@end

@implementation VLLDBpTypeSheet

+ (void)showForAddress:(uint64_t)address onSelect:(void (^)(NSInteger))block {
    UIWindow *window = GetSafeWindow();
    if (!window) return;
    VLLDBpSheetView *sheet = [[VLLDBpSheetView alloc] initWithFrame:window.bounds address:address];
    sheet.onSelect = block;
    sheet.dimView.alpha = 0;
    sheet.cardView.alpha = 0;
    [window addSubview:sheet];
    [UIView animateWithDuration:0.18 animations:^{
        sheet.dimView.alpha = 1;
        sheet.cardView.alpha = 1;
    }];
}

@end

#pragma mark - 偏移量计算器

@interface VLLDOffsetCalculatorController ()
@property (nonatomic, assign) uint64_t address;
@property (nonatomic, copy) void (^onResult)(int64_t offset, uint64_t newAddress);
@property (nonatomic, strong) NSMutableString *input;
@property (nonatomic, strong) UILabel *displayLabel;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UILabel *previewLabel;
@property (nonatomic, strong) UIView *card;
@end

@implementation VLLDOffsetCalculatorController {
    CGSize _vlBuiltSize;
}

+ (void)presentForAddress:(uint64_t)address onResult:(void (^)(int64_t, uint64_t))onResult {
    VLLDOffsetCalculatorController *vc = [[VLLDOffsetCalculatorController alloc] initWithNibName:nil bundle:nil];
    vc.address = address;
    vc.onResult = onResult;
    vc.input = [NSMutableString string];
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    vc.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [VLCUITopController() presentViewController:vc animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    [self buildUI];
    _vlBuiltSize = self.view.bounds.size;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize s = self.view.bounds.size;
    if (s.width < 1 || s.height < 1) return;
    if (fabs(s.width - _vlBuiltSize.width) < 1 && fabs(s.height - _vlBuiltSize.height) < 1) return;
    [self vlRebuildForSizeChange];
}

- (void)buildUI {

    CGSize screen = self.view.bounds.size;
    BOOL landscape = (screen.width > screen.height);
    CGFloat keyH = landscape ? 32 : 36;
    CGFloat keyGap = 6;
    CGFloat keypadH = keyH * 6 + keyGap * 5;
    CGFloat keypadW = MIN(screen.width * 0.34, 286);   // 仅横屏用；竖屏键盘宽度 == 卡片内容宽

    CGFloat cardW, cardH, leftW;
    if (landscape) {
        leftW = 226;
        cardW = leftW + keypadW + 40;
        cardH = MAX(keypadH + 20, 234);
    } else {
        // 竖屏是「上下堆叠」布局：标题/输入/预览/提示 在上，键盘在下，按钮最底
        cardW = MIN(screen.width - 36, 324);
        leftW = cardW - 24;
        keypadW = leftW;
        cardH = 152 + keypadH + 12 + 34 + 12;
        if (cardH > screen.height - 30) cardH = screen.height - 30;
    }

    self.card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cardW, cardH)];
    self.card.backgroundColor = [UIColor colorWithRed:0.075 green:0.078 blue:0.086 alpha:1.0];
    self.card.layer.cornerRadius = 20;
    self.card.clipsToBounds = YES;
    [self.view addSubview:self.card];
    VLScaleOverlayCard(self.card);
    self.card.center = CGPointMake(screen.width / 2, screen.height / 2);

    CGFloat lx = landscape ? 14 : 12;
    CGFloat ly = 10;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(lx, ly, leftW, landscape ? 28 : 26)];
    title.text = VL(@"PtrCalc_Title");
    title.font = [UIFont boldSystemFontOfSize:15];
    title.textColor = [UIColor whiteColor];
    title.textAlignment = landscape ? NSTextAlignmentLeft : NSTextAlignmentCenter;
    title.numberOfLines = 2;
    title.adjustsFontSizeToFitWidth = YES;
    title.minimumScaleFactor = 0.7;
    [self.card addSubview:title];
    ly += (landscape ? 32 : 30);

    UIView *inputBox = [[UIView alloc] initWithFrame:CGRectMake(lx, ly, leftW, 40)];
    inputBox.backgroundColor = [UIColor colorWithWhite:1 alpha:0.04];
    inputBox.layer.cornerRadius = 10;
    inputBox.layer.borderWidth = 1;
    inputBox.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.10].CGColor;
    [self.card addSubview:inputBox];

    self.displayLabel = [[UILabel alloc] initWithFrame:CGRectMake(8, 0, leftW - 16, 40)];
    self.displayLabel.font = [UIFont boldSystemFontOfSize:15];
    self.displayLabel.textAlignment = NSTextAlignmentCenter;
    self.displayLabel.text = VL(@"PtrCalc_Placeholder");
    self.displayLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.40];
    self.displayLabel.adjustsFontSizeToFitWidth = YES;
    self.displayLabel.minimumScaleFactor = 0.5;
    [inputBox addSubview:self.displayLabel];
    ly += 46;

    self.previewLabel = [[UILabel alloc] initWithFrame:CGRectMake(lx, ly, leftW, 30)];
    self.previewLabel.font = VLCUIMono(10, NO);
    self.previewLabel.textColor = VLCUIAccent();
    self.previewLabel.numberOfLines = 2;
    [self.card addSubview:self.previewLabel];
    ly += 32;

    self.hintLabel = [[UILabel alloc] initWithFrame:CGRectMake(lx, ly, leftW, 32)];
    self.hintLabel.font = [UIFont systemFontOfSize:10];
    self.hintLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.45];
    self.hintLabel.numberOfLines = 2;
    self.hintLabel.text = VL(@"PtrCalc_Hint");
    [self.card addSubview:self.hintLabel];
    ly += (landscape ? 0 : 34);

    // 键盘：竖屏必须接在提示文字下面，宽度等于卡片内容宽，否则会被卡片裁掉右列
    CGFloat kx = landscape ? (cardW - keypadW - 12) : lx;
    CGFloat ky = landscape ? (cardH - keypadH) / 2 : ly;
    NSArray<NSArray<NSString *> *> *rows = @[
        @[@"1", @"2", @"3", @"⌫"],
        @[@"4", @"5", @"6", @"."],
        @[@"7", @"8", @"9", @"-"],
        @[@";", @"0", @":", @"x"],
        @[@"A", @"B", @"C", @"D"],
        @[@"E", @"F", @"", @""]
    ];
    CGFloat keyW = (keypadW - keyGap * 3) / 4;
    for (NSInteger r = 0; r < (NSInteger)rows.count; r++) {
        for (NSInteger c = 0; c < 4; c++) {
            NSString *key = rows[r][c];
            if (key.length == 0) continue;
            UIButton *k = [UIButton buttonWithType:UIButtonTypeCustom];
            k.frame = CGRectMake(kx + c * (keyW + keyGap), ky + r * (keyH + keyGap), keyW, keyH);
            k.backgroundColor = [UIColor colorWithRed:0.20 green:0.20 blue:0.21 alpha:1.0];
            k.layer.cornerRadius = 8;
            [k setTitle:key forState:UIControlStateNormal];
            [k setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            k.titleLabel.font = [UIFont boldSystemFontOfSize:14];
            [k addTarget:self action:@selector(onKey:) forControlEvents:UIControlEventTouchUpInside];
            [self.card addSubview:k];
        }
    }

    // 底部按钮
    CGFloat by = landscape ? (cardH - 46) : (ky + keypadH + 12);
    CGFloat bw = (leftW - 10) / 2;
    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeCustom];
    cancel.frame = CGRectMake(lx, by, bw, 34);
    cancel.backgroundColor = [UIColor colorWithRed:0.89 green:0.35 blue:0.30 alpha:1.0];
    cancel.layer.cornerRadius = 10;
    [cancel setTitle:VL(@"PtrCfg_Close") forState:UIControlStateNormal];
    [cancel setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    cancel.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [cancel addTarget:self action:@selector(onCancelTap) forControlEvents:UIControlEventTouchUpInside];
    [self.card addSubview:cancel];

    UIButton *ok = [UIButton buttonWithType:UIButtonTypeCustom];
    ok.frame = CGRectMake(lx + bw + 10, by, bw, 34);
    ok.backgroundColor = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0];
    ok.layer.cornerRadius = 10;
    [ok setTitle:VL(@"PtrCfg_Confirm") forState:UIControlStateNormal];
    [ok setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    ok.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [ok addTarget:self action:@selector(onConfirmTap) forControlEvents:UIControlEventTouchUpInside];
    [self.card addSubview:ok];

    [self refreshPreview];
}

- (void)vlRebuildForSizeChange {
    _vlBuiltSize = self.view.bounds.size;
    for (UIView *v in [self.view.subviews copy]) [v removeFromSuperview];
    [self buildUI];
}

#pragma mark 输入规则

// 0x 前缀 = 十六进制；否则 = 十进制；两者都允许前置负号
- (BOOL)inputIsHex {
    NSString *s = self.input;
    if ([s hasPrefix:@"-"]) s = [s substringFromIndex:1];
    return [s.lowercaseString hasPrefix:@"0x"];
}

- (void)onKey:(UIButton *)sender {
    NSString *key = sender.currentTitle;

    if ([key isEqualToString:@"⌫"]) {
        if (self.input.length > 0) {
            [self.input deleteCharactersInRange:NSMakeRange(self.input.length - 1, 1)];
        }
    } else if ([key isEqualToString:@";"] || [key isEqualToString:@":"]) {
        // 装饰键，无输入含义
    } else if ([key isEqualToString:@"."]) {
        // 字节偏移为整数，小数点无意义
    } else if ([key isEqualToString:@"-"]) {
        // 正负号切换
        if ([self.input hasPrefix:@"-"]) {
            [self.input deleteCharactersInRange:NSMakeRange(0, 1)];
        } else {
            [self.input insertString:@"-" atIndex:0];
        }
    } else if ([key isEqualToString:@"x"]) {
        // 第一次点 x：把已输入的数字整体变成十六进制（在前面补 0x）
        if (![self inputIsHex]) {
            if (self.input.length == 0) [self.input appendString:@"0x"];
            else if ([self.input isEqualToString:@"-"]) [self.input appendString:@"0x"];
            else if ([self.input hasPrefix:@"-"]) [self.input insertString:@"0x" atIndex:1];
            else [self.input insertString:@"0x" atIndex:0];
        }
    } else {
        // 0-9 / A-F：十六进制字母会自动补 0x 前缀
        BOOL isHexDigit = ([key rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"ABCDEF"]].location != NSNotFound);
        if (isHexDigit && ![self inputIsHex]) {
            if (self.input.length == 0) [self.input appendString:@"0x"];
            else if ([self.input isEqualToString:@"-"]) [self.input appendString:@"0x"];
            else if ([self.input hasPrefix:@"-"]) [self.input insertString:@"0x" atIndex:1];
            else [self.input insertString:@"0x" atIndex:0];
        }
        [self.input appendString:key];
    }
    [self refreshPreview];
}

- (int64_t)parsedOffset {
    NSString *s = [self.input stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (s.length == 0) return 0;

    BOOL negative = NO;
    if ([s hasPrefix:@"-"]) { negative = YES; s = [s substringFromIndex:1]; }

    BOOL hex = [[s lowercaseString] hasPrefix:@"0x"];
    const char *digits = s.UTF8String;
    if (hex) {
        digits += 2;
        if (*digits == '\0') return 0;
    }
    unsigned long long v = strtoull(digits, NULL, hex ? 16 : 10);
    return negative ? -(int64_t)v : (int64_t)v;
}

#pragma mark 预览

static NSString *VLFormatSignedHex(int64_t v) {
    if (v < 0) return [NSString stringWithFormat:@"-0x%llX", (unsigned long long)(-v)];
    return [NSString stringWithFormat:@"0x%llX", (unsigned long long)v];
}

- (void)refreshPreview {
    if (self.input.length == 0) {
        self.displayLabel.text = VL(@"PtrCalc_Placeholder");
        self.displayLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.40];
    } else {
        self.displayLabel.text = self.input;
        self.displayLabel.textColor = [UIColor whiteColor];
    }

    int64_t off = [self parsedOffset];
    int64_t result = (int64_t)self.address + off;
    self.previewLabel.text = [NSString stringWithFormat:@"0x%llX %@ %@ = 0x%llX",
                              (unsigned long long)self.address,
                              off < 0 ? @"-" : @"+",
                              off < 0 ? [NSString stringWithFormat:@"0x%llX", (unsigned long long)(-off)]
                                      : [NSString stringWithFormat:@"0x%llX", (unsigned long long)off],
                              (unsigned long long)result];
}

#pragma mark 按钮

- (void)onConfirmTap {
    [self.view endEditing:YES];
    int64_t off = [self parsedOffset];
    uint64_t finalAddr = (uint64_t)((int64_t)self.address + off);
    void (^cb)(int64_t, uint64_t) = self.onResult;
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb(off, finalAddr);
    }];
}

- (void)onCancelTap {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - 计算结果

@interface VLLDCalcResultController ()
@property (nonatomic, assign) uint64_t baseAddress;
@property (nonatomic, assign) int64_t offsetValue;
@property (nonatomic, assign) uint64_t resultAddress;
@property (nonatomic, copy) void (^gotoBlock)(uint64_t);
@end

@implementation VLLDCalcResultController {
    CGSize _vlBuiltSize;
}

+ (void)presentBase:(uint64_t)base offset:(int64_t)offset result:(uint64_t)result
             onGoto:(void (^)(uint64_t))onGoto {
    VLLDCalcResultController *vc = [[VLLDCalcResultController alloc] initWithNibName:nil bundle:nil];
    vc.baseAddress = base;
    vc.offsetValue = offset;
    vc.resultAddress = result;
    vc.gotoBlock = onGoto;
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    vc.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [VLCUITopController() presentViewController:vc animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    [self buildUI];
    _vlBuiltSize = self.view.bounds.size;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize s = self.view.bounds.size;
    if (s.width < 1 || s.height < 1) return;
    if (fabs(s.width - _vlBuiltSize.width) < 1 && fabs(s.height - _vlBuiltSize.height) < 1) return;
    [self vlRebuildForSizeChange];
}

- (void)buildUI {

    CGSize screen = self.view.bounds.size;
    BOOL landscape = (screen.width > screen.height);
    CGFloat width = landscape ? 330 : MIN(screen.width - 60, 300);
    CGFloat height = 206;

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
    card.backgroundColor = [UIColor colorWithRed:0.075 green:0.078 blue:0.086 alpha:0.98];
    card.layer.cornerRadius = 14;
    card.clipsToBounds = YES;
    [self.view addSubview:card];
    VLScaleOverlayCard(card);
    card.center = CGPointMake(screen.width / 2, screen.height / 2);

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(12, 8, width - 24, 28)];
    title.text = VL(@"PtrCalc_ResultTitle");
    title.font = [UIFont boldSystemFontOfSize:14];
    title.textColor = [UIColor whiteColor];
    title.textAlignment = NSTextAlignmentCenter;
    [card addSubview:title];

    NSString *offDec = [NSString stringWithFormat:@"%lld", (long long)self.offsetValue];
    NSString *offHex = VLFormatSignedHex(self.offsetValue);
    NSString *body = [NSString stringWithFormat:
                      @"%@0x%llX（%@）/ %llu（%@）\n%@%@（%@）/ %@（%@）\n%@0x%llX（%@）/ %llu（%@）",
                      VL(@"PtrCalc_Base"), (unsigned long long)self.baseAddress, VL(@"PtrCalc_HexUnit"),
                      (unsigned long long)self.baseAddress, VL(@"PtrCalc_DecUnit"),
                      VL(@"PtrCalc_OffsetLabel"), offDec, VL(@"PtrCalc_DecUnit"), offHex, VL(@"PtrCalc_HexUnit"),
                      VL(@"PtrCalc_Result"), (unsigned long long)self.resultAddress, VL(@"PtrCalc_HexUnit"),
                      (unsigned long long)self.resultAddress, VL(@"PtrCalc_DecUnit")];

    UILabel *bodyLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 40, width - 28, height - 40 - 44)];
    bodyLabel.text = body;
    bodyLabel.numberOfLines = 0;
    bodyLabel.font = [UIFont systemFontOfSize:11.5];
    bodyLabel.textColor = [UIColor colorWithWhite:0.78 alpha:1.0];
    [card addSubview:bodyLabel];

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, height - 44, width, 44)];
    bar.backgroundColor = [UIColor colorWithWhite:1 alpha:0.03];
    [card addSubview:bar];

    NSArray *titles = @[VL(@"PtrCfg_Close"), VL(@"PtrCalc_Copy"), VL(@"PtrCalc_Goto")];
    SEL actions[] = {@selector(onClose), @selector(onCopy), @selector(onGoto)};
    CGFloat bw = width / 3.0;
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(i * bw, 0, bw, 44);
        [b setTitle:titles[i] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor colorWithRed:0.16 green:0.55 blue:1.0 alpha:1] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
        b.adjustsImageWhenHighlighted = NO;
        [b addTarget:self action:actions[i] forControlEvents:UIControlEventTouchUpInside];
        [bar addSubview:b];
        if (i > 0) {
            UIView *line = [[UIView alloc] initWithFrame:CGRectMake(i * bw, 6, 0.6, 32)];
            line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
            [bar addSubview:line];
        }
    }
}

- (void)vlRebuildForSizeChange {
    _vlBuiltSize = self.view.bounds.size;
    for (UIView *v in [self.view.subviews copy]) [v removeFromSuperview];
    [self buildUI];
}

- (void)onClose {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)onCopy {
    [UIPasteboard generalPasteboard].string = [NSString stringWithFormat:@"0x%llX", (unsigned long long)self.resultAddress];
    showToast(VL(@"PtrMenu_Copied"));
}

- (void)onGoto {
    void (^cb)(uint64_t) = self.gotoBlock;
    uint64_t addr = self.resultAddress;
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb(addr);
    }];
}

@end

#pragma mark - 配置弹窗

@interface VLLDPtrChainConfigController () <UITextFieldDelegate>
@property (nonatomic, assign) uint64_t address;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UITextField *levelsField;
@property (nonatomic, strong) UITextField *offsetField;
@property (nonatomic, strong) UITextField *nodesField;
@property (nonatomic, strong) UISegmentedControl *modeSeg;
@property (nonatomic, strong) UISegmentedControl *saveSeg;
@property (nonatomic, strong) UIButton *customSaveButton;
@property (nonatomic, strong) UIButton *rangeButton;
@property (nonatomic, strong) UILabel *modeHint;
@property (nonatomic, strong) UILabel *saveHint;
@property (nonatomic, strong) UILabel *rangeHint;
@property (nonatomic, strong) UIButton *advancedButton;
@property (nonatomic, strong) UIView *advancedBox;
@property (nonatomic, assign) BOOL advancedOpen;
@property (nonatomic, assign) NSInteger customMaxChains;
@property (nonatomic, copy, nullable) NSString *selectedModule;
@end

@implementation VLLDPtrChainConfigController {
    CGSize _vlBuiltSize;
}

- (instancetype)initWithAddress:(uint64_t)address {
    if (self = [super initWithNibName:nil bundle:nil]) {
        _address = address;
        _customMaxChains = 0;
        _advancedOpen = YES;
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    [self buildUI];
    _vlBuiltSize = self.view.bounds.size;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize s = self.view.bounds.size;
    if (s.width < 1 || s.height < 1) return;
    if (fabs(s.width - _vlBuiltSize.width) < 1 && fabs(s.height - _vlBuiltSize.height) < 1) return;
    [self vlRebuildForSizeChange];
}

- (void)buildUI {
    CGSize screen = self.view.bounds.size;
    BOOL landscape = (screen.width > screen.height);
    CGFloat width = landscape ? MIN(screen.width - 150, 580) : MIN(screen.width - 44, 366);
    CGFloat height = landscape ? MIN(screen.height - 76, 326) : MIN(screen.height * 0.78, 540);

    self.card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
    self.card.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.92];
    self.card.layer.cornerRadius = 16;
    self.card.clipsToBounds = YES;
    [self.view addSubview:self.card];
    VLScaleOverlayCard(self.card);
    self.card.center = CGPointMake(screen.width / 2, screen.height / 2);

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(50, 0, width - 100, 42)];
    title.text = VL(@"PtrCfg_Title");
    title.font = [UIFont boldSystemFontOfSize:16];
    title.textColor = [UIColor whiteColor];
    title.textAlignment = NSTextAlignmentCenter;
    [self.card addSubview:title];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeCustom];
    close.frame = CGRectMake(width - 38, 8, 24, 24);
    close.layer.cornerRadius = 12;
    close.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    [close setTitle:@"✕" forState:UIControlStateNormal];
    [close setTitleColor:[UIColor colorWithWhite:1 alpha:0.8] forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [close addTarget:self action:@selector(onCancelTap) forControlEvents:UIControlEventTouchUpInside];
    [self.card addSubview:close];

    self.scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 42, width, height - 42 - 50)];
    self.scroll.showsVerticalScrollIndicator = NO;
    self.scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.card addSubview:self.scroll];

    CGFloat contentW = width - 24;
    CGFloat y = 4;
    y = [self buildFieldsAtY:y contentWidth:contentW landscape:landscape];

    // 高级参数
    self.advancedButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.advancedButton.frame = CGRectMake(12, y, contentW, 30);
    self.advancedButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [self.advancedButton setTitle:[NSString stringWithFormat:@"▾  %@", VL(@"PtrCfg_Advanced")]
                         forState:UIControlStateNormal];
    [self.advancedButton setTitleColor:VLCUIBlue() forState:UIControlStateNormal];
    self.advancedButton.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [self.advancedButton addTarget:self action:@selector(toggleAdvanced) forControlEvents:UIControlEventTouchUpInside];
    [self.scroll addSubview:self.advancedButton];
    y += 32;

    self.advancedBox = [[UIView alloc] initWithFrame:CGRectMake(0, y, width, 0)];
    [self.scroll addSubview:self.advancedBox];
    CGFloat ay = landscape ? [self buildAdvancedLandscapeAtY:0 width:contentW]
                           : [self buildAdvancedPortraitAtY:0 width:contentW];
    self.advancedBox.frame = CGRectMake(0, y, width, ay);
    y += ay + 6;
    self.scroll.contentSize = CGSizeMake(width, y);

    [self updateHints];

    // 底部按钮
    UIView *bottom = [[UIView alloc] initWithFrame:CGRectMake(0, height - 50, width, 50)];
    [self.card addSubview:bottom];
    CGFloat bw = (width - 36) / 2;

    UIButton *cancelBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    cancelBtn.frame = CGRectMake(12, 6, bw, 38);
    cancelBtn.layer.cornerRadius = 8;
    cancelBtn.layer.borderWidth = 1;
    cancelBtn.layer.borderColor = [[UIColor colorWithWhite:0.55 alpha:1] colorWithAlphaComponent:0.5].CGColor;
    [cancelBtn setTitle:VL(@"PtrCfg_Close") forState:UIControlStateNormal];
    [cancelBtn setTitleColor:[UIColor colorWithWhite:0.75 alpha:1] forState:UIControlStateNormal];
    cancelBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [cancelBtn addTarget:self action:@selector(onCancelTap) forControlEvents:UIControlEventTouchUpInside];
    [bottom addSubview:cancelBtn];

    UIButton *okBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    okBtn.frame = CGRectMake(24 + bw, 6, bw, 38);
    okBtn.layer.cornerRadius = 8;
    okBtn.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.4];
    okBtn.layer.borderWidth = 1;
    okBtn.layer.borderColor = VLCUIBlue().CGColor;
    [okBtn setTitle:VL(@"PtrCfg_Confirm") forState:UIControlStateNormal];
    [okBtn setTitleColor:VLCUIBlue() forState:UIControlStateNormal];
    okBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    [okBtn addTarget:self action:@selector(onConfirmTap) forControlEvents:UIControlEventTouchUpInside];
    [bottom addSubview:okBtn];
}

// 旋转后按新方向重建，同时保留用户已经输入/选择的状态
- (void)vlRebuildForSizeChange {
    _vlBuiltSize = self.view.bounds.size;

    NSString *lv = self.levelsField.text;
    NSString *of = self.offsetField.text;
    NSString *nd = self.nodesField.text;
    NSInteger modeIdx = self.modeSeg.selectedSegmentIndex;
    NSInteger saveIdx = self.saveSeg.selectedSegmentIndex;
    BOOL advancedOpen = self.advancedOpen;
    NSString *module = self.selectedModule;
    BOOL wasMain = self.selectedMain;

    [self.view endEditing:YES];
    for (UIView *v in [self.view.subviews copy]) [v removeFromSuperview];
    [self buildUI];

    if (lv.length) self.levelsField.text = lv;
    if (of.length) self.offsetField.text = of;
    if (nd.length) self.nodesField.text = nd;
    self.modeSeg.selectedSegmentIndex = modeIdx;
    self.saveSeg.selectedSegmentIndex = saveIdx;
    if (self.customMaxChains > 0) {
        NSString *t = [NSString stringWithFormat:@"%@ · %ld", VL(@"PtrCfg_Custom"), (long)self.customMaxChains];
        [self.customSaveButton setTitle:t forState:UIControlStateNormal];
    }
    if (wasMain && self.mainModuleName.length) {
        [self.rangeButton setTitle:self.mainModuleName forState:UIControlStateNormal];
    } else if (module.length) {
        [self.rangeButton setTitle:module forState:UIControlStateNormal];
    }
    [self updateHints];
    if (!advancedOpen) {
        self.advancedOpen = YES;
        [self toggleAdvanced];
    }
}

#pragma mark 基础三行输入

- (UITextField *)makeFieldWithPlaceholder:(NSString *)ph keyboard:(UIKeyboardType)kb {
    UITextField *tf = [[UITextField alloc] init];
    tf.backgroundColor = [UIColor colorWithWhite:1 alpha:0.05];
    tf.layer.cornerRadius = 8;
    tf.textColor = VLCUIBlue();
    tf.font = VLCUIMono(13, YES);
    tf.textAlignment = NSTextAlignmentCenter;
    tf.placeholder = ph;
    tf.keyboardType = kb;
    tf.returnKeyType = UIReturnKeyDone;
    tf.delegate = self;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    return tf;
}

- (UILabel *)makeLabel:(NSString *)text frame:(CGRect)frame {
    UILabel *l = [[UILabel alloc] initWithFrame:frame];
    l.text = text;
    l.font = [UIFont boldSystemFontOfSize:11.5];
    l.textColor = [UIColor colorWithWhite:1 alpha:0.85];
    return l;
}

- (CGFloat)buildFieldsAtY:(CGFloat)y contentWidth:(CGFloat)w landscape:(BOOL)landscape {
    if (landscape) {
        // 横屏：级数 / 偏移 HEX / 每层节点 同一行
        // 宽度按真实文字量 + 可用空间分配，绝不写死，避免第三列被卡片裁掉
        UIFont *labelFont = [UIFont boldSystemFontOfSize:11.5];
        NSArray<NSString *> *names = @[VL(@"PtrCfg_Levels"), VL(@"PtrCfg_Offset"), VL(@"PtrCfg_Nodes")];
        CGFloat labelW[3];
        for (NSInteger i = 0; i < 3; i++) {
            CGFloat tw = ceil([names[i] sizeWithAttributes:@{NSFontAttributeName: labelFont}].width);
            labelW[i] = tw + 6;                     // 文字宽 + 一点间距
        }
        CGFloat gapx = 12;
        CGFloat avail = w - (labelW[0] + labelW[1] + labelW[2]) - gapx * 2;
        if (avail < 150) avail = 150;

        // 三个输入框按 86 : 118 : 118 分配剩余宽度
        const CGFloat ratio[3] = {86, 118, 118};
        const CGFloat ratioSum = 320;
        CGFloat fieldW[3];
        fieldW[0] = floor(avail * ratio[0] / ratioSum);
        fieldW[1] = floor(avail * ratio[1] / ratioSum);
        fieldW[2] = avail - fieldW[0] - fieldW[1];

        CGFloat total = labelW[0] + labelW[1] + labelW[2] + gapx * 2 + avail;
        CGFloat x = 12 + MAX(0, (w - total) / 2);

        NSArray<NSString *> *ph = @[@"7", @"2000", @"50000"];
        UIKeyboardType kb[3] = {UIKeyboardTypeNumberPad, UIKeyboardTypeASCIICapable, UIKeyboardTypeNumberPad};
        UITextField *fields[3];
        for (NSInteger i = 0; i < 3; i++) {
            // 标签与输入框同高同顶，文字自然垂直居中
            [self.scroll addSubview:[self makeLabel:names[i] frame:CGRectMake(x, y, labelW[i], 38)]];
            UITextField *tf = [self makeFieldWithPlaceholder:ph[i] keyboard:kb[i]];
            tf.frame = CGRectMake(x + labelW[i], y, fieldW[i], 38);
            tf.text = ph[i];
            [self.scroll addSubview:tf];
            fields[i] = tf;
            x += labelW[i] + fieldW[i] + gapx;
        }
        self.levelsField = fields[0];
        self.offsetField = fields[1];
        self.nodesField = fields[2];

        return y + 46;
    }

    // 竖屏：三行堆叠
    CGFloat cx = 12, cw = w;
    [self.scroll addSubview:[self makeLabel:VL(@"PtrCfg_Levels") frame:CGRectMake(cx, y, 120, 22)]];
    y += 24;
    self.levelsField = [self makeFieldWithPlaceholder:@"7" keyboard:UIKeyboardTypeNumberPad];
    self.levelsField.frame = CGRectMake(cx, y, cw, 44);
    self.levelsField.text = @"7";
    [self.scroll addSubview:self.levelsField];
    y += 44;

    [self.scroll addSubview:[self makeLabel:VL(@"PtrCfg_Offset") frame:CGRectMake(cx, y, 160, 22)]];
    y += 24;
    self.offsetField = [self makeFieldWithPlaceholder:@"2000" keyboard:UIKeyboardTypeASCIICapable];
    self.offsetField.frame = CGRectMake(cx, y, cw, 44);
    self.offsetField.text = @"2000";
    [self.scroll addSubview:self.offsetField];
    y += 44;

    [self.scroll addSubview:[self makeLabel:VL(@"PtrCfg_Nodes") frame:CGRectMake(cx, y, 160, 22)]];
    y += 24;
    self.nodesField = [self makeFieldWithPlaceholder:@"50000" keyboard:UIKeyboardTypeNumberPad];
    self.nodesField.frame = CGRectMake(cx, y, cw, 44);
    self.nodesField.text = @"50000";
    [self.scroll addSubview:self.nodesField];
    return y + 46;
}

#pragma mark 高级参数（横屏两列）

- (CGFloat)buildAdvancedLandscapeAtY:(CGFloat)y width:(CGFloat)w {
    CGFloat half = (w - 12) / 2;
    CGFloat leftX = 12, rightX = 12 + half + 12;

    [self.advancedBox addSubview:[self makeLabel:VL(@"PtrCfg_ScanMode") frame:CGRectMake(leftX, y, 100, 20)]];
    self.modeHint = [[UILabel alloc] initWithFrame:CGRectMake(leftX + 100, y, half - 100, 24)];
    self.modeHint.font = [UIFont systemFontOfSize:9];
    self.modeHint.adjustsFontSizeToFitWidth = YES;
    self.modeHint.minimumScaleFactor = 0.7;
    [self.advancedBox addSubview:self.modeHint];

    self.modeSeg = [[UISegmentedControl alloc] initWithItems:@[VL(@"PtrCfg_ModeFast"), VL(@"PtrCfg_ModeDeep")]];
    self.modeSeg.frame = CGRectMake(leftX, y + 23, half, 32);
    self.modeSeg.selectedSegmentIndex = 0;
    [self styleSeg:self.modeSeg];
    [self.modeSeg addTarget:self action:@selector(onModeChanged) forControlEvents:UIControlEventValueChanged];
    [self.advancedBox addSubview:self.modeSeg];

    [self.advancedBox addSubview:[self makeLabel:VL(@"PtrCfg_Range") frame:CGRectMake(rightX, y, 100, 20)]];
    self.rangeHint = [[UILabel alloc] initWithFrame:CGRectMake(rightX + 92, y, half - 92, 24)];
    self.rangeHint.font = [UIFont systemFontOfSize:9];
    self.rangeHint.textColor = VLCUIOrange();
    self.rangeHint.adjustsFontSizeToFitWidth = YES;
    self.rangeHint.minimumScaleFactor = 0.7;
    [self.advancedBox addSubview:self.rangeHint];

    self.rangeButton = [self makeRangeButton:CGRectMake(rightX, y + 23, half, 32)];
    [self.advancedBox addSubview:self.rangeButton];
    y += 62;

    [self.advancedBox addSubview:[self makeLabel:VL(@"PtrCfg_MaxSave") frame:CGRectMake(leftX, y, 180, 20)]];
    self.saveHint = [[UILabel alloc] initWithFrame:CGRectMake(leftX + 170, y, w - 182, 24)];
    self.saveHint.font = [UIFont systemFontOfSize:9];
    self.saveHint.textAlignment = NSTextAlignmentRight;
    self.saveHint.adjustsFontSizeToFitWidth = YES;
    self.saveHint.minimumScaleFactor = 0.7;
    [self.advancedBox addSubview:self.saveHint];
    y += 23;

    CGFloat customW = 92;
    self.saveSeg = [[UISegmentedControl alloc] initWithItems:@[@"5万", @"8万", @"11万", @"14万", VL(@"PtrCfg_Unlimited")]];
    self.saveSeg.frame = CGRectMake(leftX, y, w - customW - 17, 32);
    self.saveSeg.selectedSegmentIndex = 0;
    [self styleSeg:self.saveSeg];
    [self.saveSeg addTarget:self action:@selector(onSaveChanged) forControlEvents:UIControlEventValueChanged];
    [self.advancedBox addSubview:self.saveSeg];

    self.customSaveButton = [self makeCustomButton:CGRectMake(leftX + w - customW - 7, y, customW, 32)];
    [self.advancedBox addSubview:self.customSaveButton];
    y += 38;

    [self.advancedBox addSubview:[self makeFootLabel:CGRectMake(leftX, y, w, 16)]];
    y += 20;
    return y;
}

#pragma mark 高级参数（竖屏堆叠）

- (CGFloat)buildAdvancedPortraitAtY:(CGFloat)y width:(CGFloat)w {
    CGFloat x = 12;

    [self.advancedBox addSubview:[self makeLabel:VL(@"PtrCfg_ScanMode") frame:CGRectMake(x, y, 120, 20)]];
    self.modeHint = [[UILabel alloc] initWithFrame:CGRectMake(x + 118, y, w - 118, 24)];
    self.modeHint.font = [UIFont systemFontOfSize:9];
    self.modeHint.textAlignment = NSTextAlignmentRight;
    self.modeHint.adjustsFontSizeToFitWidth = YES;
    self.modeHint.minimumScaleFactor = 0.65;
    [self.advancedBox addSubview:self.modeHint];

    self.modeSeg = [[UISegmentedControl alloc] initWithItems:@[VL(@"PtrCfg_ModeFast"), VL(@"PtrCfg_ModeDeep")]];
    self.modeSeg.frame = CGRectMake(x, y + 23, w, 36);
    self.modeSeg.selectedSegmentIndex = 0;
    [self styleSeg:self.modeSeg];
    [self.modeSeg addTarget:self action:@selector(onModeChanged) forControlEvents:UIControlEventValueChanged];
    [self.advancedBox addSubview:self.modeSeg];
    y += 64;

    [self.advancedBox addSubview:[self makeLabel:VL(@"PtrCfg_MaxSave") frame:CGRectMake(x, y, 200, 20)]];
    self.saveHint = [[UILabel alloc] initWithFrame:CGRectMake(x + 150, y, w - 150, 24)];
    self.saveHint.font = [UIFont systemFontOfSize:9];
    self.saveHint.textAlignment = NSTextAlignmentRight;
    self.saveHint.adjustsFontSizeToFitWidth = YES;
    self.saveHint.minimumScaleFactor = 0.65;
    [self.advancedBox addSubview:self.saveHint];
    y += 23;

    CGFloat customW = 88;
    self.saveSeg = [[UISegmentedControl alloc] initWithItems:@[@"5万", @"8万", @"11万", @"14万", VL(@"PtrCfg_Unlimited")]];
    self.saveSeg.frame = CGRectMake(x, y, w - customW - 16, 36);
    self.saveSeg.selectedSegmentIndex = 0;
    [self styleSeg:self.saveSeg];
    [self.saveSeg addTarget:self action:@selector(onSaveChanged) forControlEvents:UIControlEventValueChanged];
    [self.advancedBox addSubview:self.saveSeg];

    self.customSaveButton = [self makeCustomButton:CGRectMake(x + w - customW - 6, y, customW, 36)];
    [self.advancedBox addSubview:self.customSaveButton];
    y += 44;

    [self.advancedBox addSubview:[self makeFootLabel:CGRectMake(x, y, w, 16)]];
    y += 20;

    [self.advancedBox addSubview:[self makeLabel:VL(@"PtrCfg_Range") frame:CGRectMake(x, y, 120, 20)]];
    self.rangeHint = [[UILabel alloc] initWithFrame:CGRectMake(x + 100, y, w - 100, 24)];
    self.rangeHint.font = [UIFont systemFontOfSize:9];
    self.rangeHint.textColor = VLCUIOrange();
    self.rangeHint.textAlignment = NSTextAlignmentRight;
    self.rangeHint.adjustsFontSizeToFitWidth = YES;
    self.rangeHint.minimumScaleFactor = 0.65;
    [self.advancedBox addSubview:self.rangeHint];

    self.rangeButton = [self makeRangeButton:CGRectMake(x, y + 23, w, 36)];
    [self.advancedBox addSubview:self.rangeButton];
    y += 66;
    return y;
}

- (UIButton *)makeRangeButton:(CGRect)frame {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = frame;
    b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.05];
    b.layer.cornerRadius = 8;
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    b.titleEdgeInsets = UIEdgeInsetsMake(0, 10, 0, 0);
    [b setTitle:VL(@"PtrCfg_RangeAll") forState:UIControlStateNormal];
    [b setTitleColor:[UIColor colorWithRed:1.0 green:0.62 blue:0.24 alpha:1] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [b addTarget:self action:@selector(onRangeTap) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIButton *)makeCustomButton:(CGRect)frame {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = frame;
    b.layer.cornerRadius = 8;
    b.layer.borderWidth = 1;
    b.layer.borderColor = VLCUIAccent().CGColor;
    [b setTitle:VL(@"PtrCfg_Custom") forState:UIControlStateNormal];
    [b setTitleColor:VLCUIAccent() forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [b addTarget:self action:@selector(onCustomSaveTap) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UILabel *)makeFootLabel:(CGRect)frame {
    UILabel *l = [[UILabel alloc] initWithFrame:frame];
    l.text = VL(@"PtrCfg_MaxSaveHint2");
    l.font = [UIFont systemFontOfSize:9];
    l.textColor = [UIColor colorWithWhite:1 alpha:0.45];
    return l;
}

#pragma mark 样式 / 提示

- (void)styleSeg:(UISegmentedControl *)seg {
    seg.selectedSegmentTintColor = VLCUIGreen();
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor],
                                  NSFontAttributeName: [UIFont boldSystemFontOfSize:10.5]}
                       forState:UIControlStateNormal];
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor blackColor],
                                  NSFontAttributeName: [UIFont boldSystemFontOfSize:10.5]}
                       forState:UIControlStateSelected];
    seg.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
}

- (void)toggleAdvanced {
    self.advancedOpen = !self.advancedOpen;
    self.advancedBox.hidden = !self.advancedOpen;
    [self.advancedButton setTitle:[NSString stringWithFormat:@"%@  %@",
                                   self.advancedOpen ? @"▾" : @"▸", VL(@"PtrCfg_Advanced")]
                         forState:UIControlStateNormal];
}

- (void)onModeChanged { [self updateHints]; }
- (void)onSaveChanged { [self updateHints]; }

- (void)updateHints {
    BOOL deep = (self.modeSeg.selectedSegmentIndex == 1);
    self.modeHint.text = deep ? VL(@"PtrCfg_ModeHighRisk") : VL(@"PtrCfg_ModeHint");
    self.modeHint.textColor = deep ? VLCUIRed() : VLCUIGreen();
    self.modeSeg.selectedSegmentTintColor = deep ? VLCUIRed() : VLCUIGreen();

    NSInteger idx = self.saveSeg.selectedSegmentIndex;
    UIColor *c = VLCUIGreen();
    NSString *hint = VL(@"PtrCfg_MaxSaveHint");
    if (idx < 0) {
        c = VLCUIAccent();
        hint = VL(@"PtrCfg_SaveHintCustom");
    } else {
        switch (idx) {
            case 0: c = VLCUIGreen();     hint = VL(@"PtrCfg_MaxSaveHint"); break;
            case 1: c = VLCUITeal();      hint = VL(@"PtrCfg_SaveHint3G"); break;
            case 2: c = VLCUIOrange();    hint = VL(@"PtrCfg_SaveHint4G"); break;
            case 3: c = VLCUIOrangeRed(); hint = VL(@"PtrCfg_SaveHint6G"); break;
            case 4: c = VLCUIPurple();    hint = VL(@"PtrCfg_SaveHintUnlimited"); break;
            default: break;
        }
    }
    self.saveHint.text = hint;
    self.saveHint.textColor = c;
    self.saveSeg.selectedSegmentTintColor = c;

    if (self.selectedMain) {
        self.rangeHint.text = VL(@"PtrCfg_RangeMainHint");
        self.rangeHint.textColor = VLCUIGreen();
    } else if (self.selectedModule.length) {
        self.rangeHint.text = VL(@"PtrCfg_RangeModuleHint");
        self.rangeHint.textColor = VLCUITeal();
    } else {
        self.rangeHint.text = VL(@"PtrCfg_RangeHint");
        self.rangeHint.textColor = VLCUIOrange();
    }
}

#pragma mark 自定义保存数 / 扫描范围

- (void)onCustomSaveTap {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:VL(@"PtrCfg_Custom")
                                                               message:nil
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.placeholder = @"200000";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:VL(@"PtrCfg_Close") style:UIAlertActionStyleCancel handler:nil]];
    __weak __typeof__(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:VL(@"PtrCfg_Confirm") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSInteger v = MAX(0, [ac.textFields.firstObject.text integerValue]);
        weakSelf.customMaxChains = v;
        weakSelf.saveSeg.selectedSegmentIndex = UISegmentedControlNoSegment;
        NSString *t = v > 0 ? [NSString stringWithFormat:@"%@ · %ld", VL(@"PtrCfg_Custom"), (long)v]
                            : VL(@"PtrCfg_Custom");
        [weakSelf.customSaveButton setTitle:t forState:UIControlStateNormal];
        [weakSelf updateHints];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)onRangeTap {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:VL(@"PtrCfg_Range")
                                                               message:nil
                                                        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak __typeof__(self) weakSelf = self;
    // 档位一：全部内存模块
    [ac addAction:[UIAlertAction actionWithTitle:VL(@"PtrCfg_RangeAll") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        weakSelf.selectedMain = NO;
        weakSelf.selectedModule = nil;
        [weakSelf.rangeButton setTitle:VL(@"PtrCfg_RangeAll") forState:UIControlStateNormal];
        [weakSelf updateHints];
    }]];
    // 档位二：主模块（当前进程主可执行文件）
    if (self.mainModuleName.length) {
        [ac addAction:[UIAlertAction actionWithTitle:self.mainModuleName style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            weakSelf.selectedMain = YES;
            weakSelf.selectedModule = nil;
            [weakSelf.rangeButton setTitle:weakSelf.mainModuleName forState:UIControlStateNormal];
            [weakSelf updateHints];
        }]];
    }
    // 档位三：指定模块（除主模块、全部内存模块之外的其他镜像）
    NSInteger limit = MIN((NSInteger)self.moduleNames.count, 500);
    for (NSInteger i = 0; i < limit; i++) {
        NSString *name = self.moduleNames[i];
        if (self.mainModuleName.length && [name isEqualToString:self.mainModuleName]) continue;
        [ac addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            weakSelf.selectedMain = NO;
            weakSelf.selectedModule = name;
            [weakSelf.rangeButton setTitle:name forState:UIControlStateNormal];
            [weakSelf updateHints];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:VL(@"PtrCfg_Close") style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = self.rangeButton;
        ac.popoverPresentationController.sourceRect = self.rangeButton.bounds;
    }
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark 确定 / 关闭

- (void)onCancelTap {
    [self.view endEditing:YES];
    [self dismissViewControllerAnimated:YES completion:^{
        if (self.onCancel) self.onCancel();
    }];
}

- (void)onConfirmTap {
    [self.view endEditing:YES];

    NSInteger levels = [self.levelsField.text integerValue];
    if (levels <= 0) levels = 7;
    if (levels > 32) levels = 32;

    NSString *offText = [self.offsetField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (offText.length == 0) offText = @"2000";
    if ([offText.lowercaseString hasPrefix:@"0x"]) offText = [offText substringFromIndex:2];
    unsigned long long off = strtoull([offText UTF8String], NULL, 16);
    if (off == 0) off = 0x2000;
    if (off > 0x100000) off = 0x100000;

    NSInteger nodes = [self.nodesField.text integerValue];
    if (nodes <= 0) nodes = 50000;
    if (nodes > 2000000) nodes = 2000000;

    NSInteger maxChains = 50000;
    NSInteger segIdx = self.saveSeg.selectedSegmentIndex;
    if (segIdx < 0) {
        maxChains = MAX(0, self.customMaxChains);
    } else {
        switch (segIdx) {
            case 0: maxChains = 50000; break;
            case 1: maxChains = 80000; break;
            case 2: maxChains = 110000; break;
            case 3: maxChains = 140000; break;
            case 4: maxChains = 0; break;
            default: maxChains = 50000; break;
        }
    }

    VLLDPtrChainOptions *options = [VLLDPtrChainOptions new];
    options.levels = levels;
    options.maxOffset = (uint64_t)off;
    options.nodesPerLevel = nodes;
    options.deepScan = (self.modeSeg.selectedSegmentIndex == 1);
    options.maxChains = maxChains;
    options.moduleName = self.selectedMain ? self.mainModuleName : self.selectedModule;

    void (^cb)(VLLDPtrChainOptions *) = self.onConfirm;
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb(options);
    }];
}

#pragma mark UITextFieldDelegate

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

@end

#pragma mark - 文本展示

@interface VLLDTextSheetController ()
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *sheetTitle;
@property (nonatomic, assign) uint64_t address;
@end

@implementation VLLDTextSheetController {
    CGSize _vlBuiltSize;
}

+ (void)presentTitle:(NSString *)title
                lines:(NSArray<NSString *> *)lines
              address:(uint64_t)address {
    VLLDTextSheetController *vc = [[VLLDTextSheetController alloc] initWithNibName:nil bundle:nil];
    vc.sheetTitle = title;
    vc.text = [lines componentsJoinedByString:@"\n"];
    vc.address = address;
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    vc.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [VLCUITopController() presentViewController:vc animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    [self buildUI];
    _vlBuiltSize = self.view.bounds.size;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize s = self.view.bounds.size;
    if (s.width < 1 || s.height < 1) return;
    if (fabs(s.width - _vlBuiltSize.width) < 1 && fabs(s.height - _vlBuiltSize.height) < 1) return;
    [self vlRebuildForSizeChange];
}

- (void)buildUI {

    CGSize screen = self.view.bounds.size;
    BOOL landscape = (screen.width > screen.height);
    CGFloat width = landscape ? MIN(screen.width - 80, 760) : MIN(screen.width - 28, 460);
    CGFloat height = landscape ? MIN(screen.height - 40, 340) : MIN(screen.height * 0.8, 580);

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
    card.backgroundColor = VLCUIBackground();
    card.layer.cornerRadius = 16;
    card.layer.borderWidth = 0.8;
    card.layer.borderColor = VLCUIStroke().CGColor;
    card.clipsToBounds = YES;
    [self.view addSubview:card];
    VLScaleOverlayCard(card);
    card.center = CGPointMake(screen.width / 2, screen.height / 2);

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, width - 60, 50)];
    title.text = self.sheetTitle;
    title.font = [UIFont boldSystemFontOfSize:15];
    title.textColor = [UIColor whiteColor];
    [card addSubview:title];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeCustom];
    close.frame = CGRectMake(width - 44, 11, 30, 30);
    [close setTitle:@"✕" forState:UIControlStateNormal];
    [close setTitleColor:[[UIColor whiteColor] colorWithAlphaComponent:0.55] forState:UIControlStateNormal];
    [close addTarget:self action:@selector(dismissSelf) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:close];

    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(12, 52, width - 24, height - 52 - 54)];
    tv.backgroundColor = [UIColor colorWithRed:0.03 green:0.035 blue:0.05 alpha:1];
    tv.layer.cornerRadius = 10;
    tv.layer.borderWidth = 0.6;
    tv.layer.borderColor = VLCUIStroke().CGColor;
    tv.textColor = [UIColor colorWithRed:0.55 green:0.92 blue:0.88 alpha:1];
    tv.font = VLCUIMono(11.5, NO);
    tv.editable = NO;
    tv.text = self.text;
    [card addSubview:tv];

    UIButton *copy = [UIButton buttonWithType:UIButtonTypeCustom];
    copy.frame = CGRectMake(12, height - 46, width - 24, 36);
    copy.layer.cornerRadius = 10;
    copy.layer.borderWidth = 1;
    copy.layer.borderColor = [VLCUIAccent() colorWithAlphaComponent:0.4].CGColor;
    [copy setTitle:VL(@"PtrMenu_Copy") forState:UIControlStateNormal];
    [copy setTitleColor:VLCUIAccent() forState:UIControlStateNormal];
    copy.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [copy addTarget:self action:@selector(copyAll) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:copy];
}

- (void)vlRebuildForSizeChange {
    _vlBuiltSize = self.view.bounds.size;
    for (UIView *v in [self.view.subviews copy]) [v removeFromSuperview];
    [self buildUI];
}

- (void)dismissSelf {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)copyAll {
    [UIPasteboard generalPasteboard].string = self.text;
    showToast(VL(@"PtrMenu_Copied"));
}

@end