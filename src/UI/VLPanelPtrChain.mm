/**
 * VansonLoader - 指针页长按菜单 + 指针链搜索流程
 */

#import "VLPanel+Internal.h"
#import "VLPointerChainUI.h"
#import "../Core/VLPointerChain.hpp"

#import <mach-o/dyld.h>

@implementation VPanelImpl (PtrChain)

#pragma mark - 安装

- (void)setupPtrChainSupport {
    if (self.ptrLongPress) return;
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc]
                                        initWithTarget:self action:@selector(handlePtrLongPress:)];
    lp.minimumPressDuration = 0.45;
    [self.tbTable addGestureRecognizer:lp];
    self.ptrLongPress = lp;
}

- (void)handlePtrLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    if (self.currentSubTab != VLToolboxSubPtr) return;

    CGPoint point = [gesture locationInView:self.tbTable];
    NSIndexPath *indexPath = [self.tbTable indexPathForRowAtPoint:point];
    if (!indexPath) return;

    NSUInteger idx = (NSUInteger)(self.tbPage * kPageSize + indexPath.row);
    NSMutableArray *list = g_ptrItems;
    if (idx >= list.count) return;

    VModItem *item = list[idx];
    uint64_t addr = [[VModEngine shared] resolvePointerChain:item];
    if (addr == 0) {
        uint64_t base = [[VModEngine shared] getModuleBase:item.moduleName];
        if (base) addr = base + item.baseOffset;
    }
    if (addr == 0) {
        showToast(VL(@"PtrSearch_NeedModule"));
        return;
    }

    [self presentPtrActionSheetForAddress:addr item:item valueText:nil];
}

#pragma mark - 弹层缩放

// 与主面板右上角 S/M/L 保持一致（S=0.6 / M=0.8 / L=1.0）
// 注意：不要再乘 portraitBaseScale —— 弹层本身已经按竖屏尺寸重新布局，
// 再乘一次会把弹窗缩到屏幕一半。
- (CGFloat)vlOverlayScale {
    CGFloat scale = 1.0;
    if (self.currentSize == 0) scale = 0.6;
    else if (self.currentSize == 1) scale = 0.8;
    return scale;
}

// 浏览页 / 指针页共用：弹出地址操作面板
- (void)presentPtrActionSheetForAddress:(uint64_t)addr item:(VModItem *)item valueText:(NSString *)valueText {
    if (addr == 0) {
        showToast(VL(@"PtrSearch_NeedModule"));
        return;
    }
    VLSetOverlayScale([self vlOverlayScale]);
    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [gen impactOccurred];

    NSString *title = [NSString stringWithFormat:VL(@"PtrMenu_AddrFmt"), (unsigned long long)addr];
    __weak __typeof__(self) weakSelf = self;
    [VLAddressActionSheet showForAddress:addr title:title valueText:valueText handler:^(VLAddressAction action) {
        [weakSelf handlePtrAction:action address:addr item:item valueText:valueText];
    }];
}

// 浏览页地址列表长按
- (void)handleBrowserAddrLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;

    UITableView *table = self.browserTable;
    if (!table) return;

    NSIndexPath *indexPath = [table indexPathForRowAtPoint:[gesture locationInView:table]];
    if (!indexPath) return;
    if (indexPath.row >= (NSInteger)self.browserMemoryData.count) return;

    NSMutableDictionary *row = self.browserMemoryData[(NSUInteger)indexPath.row];
    NSNumber *addrNum = row[@"addr"];
    uint64_t addr = addrNum ? [addrNum unsignedLongLongValue] : 0;
    if (addr == 0) return;

    // 复制地址值按当前 tab 类型（I32/I64/F32/F64/Hex）走，直接用列表里显示的值
    NSString *valueText = row[@"value"];
    [self presentPtrActionSheetForAddress:addr item:nil valueText:valueText];
}

#pragma mark - 菜单动作

- (void)handlePtrAction:(VLAddressAction)action
                address:(uint64_t)addr
                   item:(VModItem *)item
              valueText:(NSString *)valueText {
    switch (action) {
        case VLAddressActionCopyAddress: {
            [UIPasteboard generalPasteboard].string = [NSString stringWithFormat:@"0x%llX", (unsigned long long)addr];
            showToast(VL(@"PtrMenu_Copied"));
            break;
        }
        case VLAddressActionCopyValue: {
            if (valueText.length) {
                [UIPasteboard generalPasteboard].string = valueText;
                showToast([NSString stringWithFormat:VL(@"PtrMenu_ValueFmt"), valueText]);
                break;
            }
            uint64_t value = 0;
            NSData *data = [[VModEngine shared] readMemory:addr length:8];
            if (data.length >= 8) memcpy(&value, data.bytes, 8);
            [UIPasteboard generalPasteboard].string = [NSString stringWithFormat:@"%llu", (unsigned long long)value];
            showToast([NSString stringWithFormat:VL(@"PtrMenu_ValueFmt"),
                       [NSString stringWithFormat:@"%llu", (unsigned long long)value]]);
            break;
        }
        case VLAddressActionOffsetCalc: {
            __weak __typeof__(self) weakSelf = self;
            [VLOffsetCalculatorController presentForAddress:addr onResult:^(int64_t offset, uint64_t newAddress) {
                [VLCalcResultController presentBase:addr offset:offset result:newAddress onGoto:^(uint64_t a) {
                    [weakSelf navigateBrowserToAddress:a];
                }];
            }];
            break;
        }
        case VLAddressActionPointerChain:
            [self presentPtrChainConfigForAddress:addr];
            break;
        case VLAddressActionGoto:
            [self navigateBrowserToAddress:addr];
            break;
        case VLAddressActionJumpPointer: {
            uint64_t ptr = 0;
            NSData *data = [[VModEngine shared] readMemory:addr length:8];
            if (data.length >= 8) memcpy(&ptr, data.bytes, 8);
            if (ptr < 0x1000) {
                showToast(VL(@"PtrMenu_JumpFailed"));
                break;
            }
            [self navigateBrowserToAddress:ptr];
            break;
        }
        case VLAddressActionBreakpoint: {
            if (![VLDebugEngine isAvailable]) {
                showToast(VL(@"PtrMenu_BpUnavailable"));
                break;
            }
            int slot = [[VLDebugEngine shared] addWatchpoint:addr type:VLWatchTypeWrite size:VLWatchSizeByte8];
            showToast(slot >= 0 ? VL(@"PtrMenu_BpAdded") : VL(@"PtrMenu_BpUnavailable"));
            break;
        }
        case VLAddressActionSignature:
            [self showSignatureForAddress:addr];
            break;
        case VLAddressActionMatrix:
            [self showMatrixForAddress:addr];
            break;
        case VLAddressActionDisassembly:
            [self showDisassemblyForAddress:addr];
            break;
    }
}

- (void)showOffsetCalculatorForAddress:(uint64_t)addr item:(VModItem *)item {
    uint64_t base = item ? [[VModEngine shared] getModuleBase:item.moduleName] : 0;
    if (base == 0) base = [[VModEngine shared] getModuleBase:nil];

    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    [lines addObject:[NSString stringWithFormat:@"%@0x%llX", VL(@"PtrMenu_Address"), (unsigned long long)addr]];
    [lines addObject:[NSString stringWithFormat:@"%@0x%llX", VL(@"PtrMenu_Module"), (unsigned long long)base]];
    if (item.moduleName.length) [lines addObject:[NSString stringWithFormat:@"%@%@", VL(@"PtrMenu_ModuleName"), item.moduleName]];
    if (base && addr >= base) {
        uint64_t off = addr - base;
        [lines addObject:[NSString stringWithFormat:@"%@0x%llX (%llu)", VL(@"PtrMenu_OffHex"), (unsigned long long)off, (unsigned long long)off]];
    } else {
        [lines addObject:VL(@"PtrMenu_OffInvalid")];
    }
    if (item) {
        NSMutableString *chain = [NSMutableString string];
        [chain appendFormat:@"+0x%llX", (unsigned long long)item.baseOffset];
        for (NSNumber *n in item.offsets) {
            [chain appendFormat:@" → %@0x%llX", [n longLongValue] < 0 ? @"-" : @"+",
                                (unsigned long long)llabs([n longLongValue])];
        }
        [lines addObject:[NSString stringWithFormat:@"%@%@", VL(@"PtrMenu_Chain"), chain]];
    }
    [VLTextSheetController presentTitle:VL(@"PtrMenu_OffsetCalc") lines:lines address:addr];
}

- (void)showSignatureForAddress:(uint64_t)addr {
    NSData *data = [[VModEngine shared] readMemory:addr length:32];
    if (data.length == 0) {
        showToast(VL(@"PtrMenu_ReadFailed"));
        return;
    }
    const uint8_t *bytes = (const uint8_t *)data.bytes;
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSUInteger i = 0; i < data.length; i++) {
        if (bytes[i] == 0) [parts addObject:@"??"];
        else [parts addObject:[NSString stringWithFormat:@"%02X", bytes[i]]];
    }
    NSString *sig = [parts componentsJoinedByString:@" "];
    NSArray *lines = @[
        [NSString stringWithFormat:@"%@0x%llX", VL(@"PtrMenu_Address"), (unsigned long long)addr],
        @"",
        sig,
        @"",
        VL(@"PtrMenu_SigHint")
    ];
    [VLTextSheetController presentTitle:VL(@"PtrMenu_SigCompare") lines:lines address:addr];
}

- (void)showMatrixForAddress:(uint64_t)addr {
    NSData *data = [[VModEngine shared] readMemory:addr length:64];
    if (data.length < 64) {
        showToast(VL(@"PtrMenu_ReadFailed"));
        return;
    }
    const float *f = (const float *)data.bytes;
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    [lines addObject:[NSString stringWithFormat:@"%@0x%llX", VL(@"PtrMenu_Address"), (unsigned long long)addr]];
    [lines addObject:@""];
    for (int r = 0; r < 4; r++) {
        [lines addObject:[NSString stringWithFormat:@"%9.4f  %9.4f  %9.4f  %9.4f",
                          f[r * 4 + 0], f[r * 4 + 1], f[r * 4 + 2], f[r * 4 + 3]]];
    }
    [VLTextSheetController presentTitle:VL(@"PtrMenu_Matrix") lines:lines address:addr];
}

- (void)showDisassemblyForAddress:(uint64_t)addr {
    NSArray<NSDictionary *> *lines = [[VLDebugEngine shared] disassembleAt:addr countBefore:6 countAfter:16 moduleName:nil];
    if (lines.count == 0) {
        showToast(VL(@"PtrMenu_ReadFailed"));
        return;
    }
    NSMutableArray<NSString *> *text = [NSMutableArray array];
    for (NSDictionary *d in lines) {
        uint64_t a = [d[@"address"] unsignedLongLongValue];
        NSString *mnemonic = d[@"mnemonic"] ?: d[@"text"] ?: @"";
        NSString *hex = d[@"hex"] ?: @"";
        [text addObject:[NSString stringWithFormat:@"%@  %-18@  %@",
                         a == addr ? @"▶" : @" ",
                         hex, mnemonic]];
    }
    [VLTextSheetController presentTitle:VL(@"PtrMenu_Disasm") lines:text address:addr];
}

#pragma mark - 配置弹窗

- (void)presentPtrChainConfigForAddress:(uint64_t)addr {
    VLSetOverlayScale([self vlOverlayScale]);
    VLPtrChainConfigController *vc = [[VLPtrChainConfigController alloc] initWithAddress:addr];

    NSMutableArray<NSString *> *modules = [NSMutableArray array];
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name) continue;
        const char *last = strrchr(name, '/');
        NSString *base = [NSString stringWithUTF8String:(last ? last + 1 : name)];
        if (base.length && ![modules containsObject:base]) [modules addObject:base];
    }
    vc.moduleNames = modules;

    __weak __typeof__(self) weakSelf = self;
    vc.onConfirm = ^(VLPtrChainOptions *options) {
        [weakSelf startPtrChainSearchFrom:addr options:options];
    };
    vc.onCancel = ^{
        showToast(VL(@"PtrSearch_Cancelled"));
    };

    UIViewController *root = GetSafeWindow().rootViewController;
    while (root.presentedViewController) root = root.presentedViewController;
    [root presentViewController:vc animated:YES completion:nil];
}

#pragma mark - 搜索执行

- (void)startPtrChainSearchFrom:(uint64_t)addr options:(VLPtrChainOptions *)options {
    if (self.ptrSearching) {
        showToast(VL(@"PtrSearch_Busy"));
        return;
    }
    self.ptrSearching = YES;
    self.ptrCancelRequested = NO;
    NSUInteger gen = ++self.ptrSearchGen;

    // 切到指针页
    self.currentSubTab = VLToolboxSubPtr;
    self.tbPage = 0;
    [self switchToTab:VLMainTabToolbox animated:YES];
    [self updateSubTabHighlight];
    self.tbTable.hidden = NO;
    self.watchFusionView.hidden = YES;
    self.browserFusionView.hidden = YES;
    [self.tbTable reloadData];
    [self updateTbPager];
    [self rebuildTbBottomButtons];

    [self showPtrHUDWithText:VL(@"PtrSearch_Preparing")];

    vcore::PtrChainScanner *scanner = new vcore::PtrChainScanner();
    self.ptrScanner = (void *)scanner;

    vcore::PtrChainConfig cfg;
    cfg.levels = (int)options.levels;
    cfg.maxOffset = options.maxOffset;
    cfg.nodesPerLevel = (size_t)options.nodesPerLevel;
    cfg.deep = options.deepScan;
    cfg.maxChains = (size_t)options.maxChains;
    if (options.moduleName.length) cfg.moduleName = options.moduleName.UTF8String;

    uint64_t target = addr;
    __weak __typeof__(self) weakSelf = self;
    __block CFTimeInterval lastUI = 0;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            vcore::PtrChainScanner *sc = (vcore::PtrChainScanner *)scanner;
            std::vector<vcore::PtrChainResult> results;
            CFTimeInterval *lastUIRef = &lastUI;
            VPanelImpl *panelRef = weakSelf;
            results = sc->scan(target, cfg, [sc, lastUIRef, panelRef](int level, int levels, double pct, size_t found, const char *stage) {
                CFTimeInterval now = CFAbsoluteTimeGetCurrent();
                if (now - *lastUIRef > 0.10 || pct >= 1.0) {
                    *lastUIRef = now;
                    int percent = (int)(pct * 100.0);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        VPanelImpl *panel = panelRef;
                        if (!panel || !panel.ptrSearching) return;
                        panel.ptrHudLabel.text = [NSString stringWithFormat:VL(@"PtrSearch_Running"),
                                                  level, levels, percent];
                    });
                }
                return !sc->cancelled();
            });

            BOOL wasCancelled = sc->cancelled();
            dispatch_async(dispatch_get_main_queue(), ^{
                VPanelImpl *panel = weakSelf;
                if (!panel) { delete sc; return; }
                // 过期轮次（用户已取消或重新发起）直接丢弃
                if (gen != panel.ptrSearchGen) { delete sc; return; }
                if (panel.ptrScanner == (void *)sc) panel.ptrScanner = nullptr;
                delete sc;
                [panel finishPtrChainSearchWithResults:results target:target options:options cancelled:wasCancelled];
            });
        }
    });
}

- (void)finishPtrChainSearchWithResults:(std::vector<vcore::PtrChainResult>)results
                                 target:(uint64_t)target
                                options:(VLPtrChainOptions *)options
                              cancelled:(BOOL)cancelled {
    self.ptrSearching = NO;
    [self hidePtrHUD];

    if (cancelled) {
        // 取消时已即时提示并隐藏 HUD，这里只做清理
        return;
    }
    if (results.empty()) {
        showToast(VL(@"PtrSearch_NoResult"));
        return;
    }

    // 清掉上一次的搜索结果
    NSMutableArray *kept = [NSMutableArray array];
    for (VModItem *item in g_ptrItems) {
        if (![item.uniqueId hasPrefix:@"vlchain_"]) [kept addObject:item];
    }
    [g_ptrItems setArray:kept];

    // 单次最多写入 2 万条，避免配置存档过大
    const NSUInteger kMaxInsert = 20000;
    NSUInteger limit = MIN((NSUInteger)results.size(), kMaxInsert);
    NSMutableArray<VModItem *> *newItems = [NSMutableArray arrayWithCapacity:limit];
    for (NSUInteger i = 0; i < limit; i++) {
        const auto &r = results[i];
        VModItem *item = [[VModItem alloc] init];
        item.type = VModTypePointer;
        item.uniqueId = [NSString stringWithFormat:@"vlchain_%@", [NSUUID UUID].UUIDString];
        item.moduleName = [NSString stringWithUTF8String:r.module.c_str()];
        item.baseOffset = r.baseOffset;
        NSMutableArray<NSNumber *> *offsets = [NSMutableArray array];
        for (int64_t off : r.offsets) [offsets addObject:@(off)];
        // 值的类型跟随浏览页当前选中的类型，回填后读出来就是同一份数据
        item.valueType = [self vlVMDataTypeFromMemType:[self browserCurrentType]];
        item.isEnabled = YES;
        item.offsets = offsets;
        item.note = [self vlChainTitleForModule:item.moduleName
                                     baseOffset:r.baseOffset
                                        offsets:offsets];
        item.createdAt = [[NSDate date] timeIntervalSince1970];
        [newItems addObject:item];
    }
    if (newItems.count) {
        [g_ptrItems insertObjects:newItems
                        atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, newItems.count)]];
    }

    [VModParser saveConfig];

    self.tbPage = 0;
    [self.tbTable reloadData];
    [self updateTbPager];

    showToast([NSString stringWithFormat:VL(@"PtrSearch_Done"), (unsigned long)limit]);
}


#pragma mark - 指针链标题

- (VMDataType)vlVMDataTypeFromMemType:(VMemDataType)type {
    switch (type) {
        case VMemDataTypeI32: return VMDataTypeI32;
        case VMemDataTypeI64: return VMDataTypeI64;
        case VMemDataTypeF32: return VMDataTypeF32;
        case VMemDataTypeF64: return VMDataTypeF64;
        default: return VMDataTypeU8;
    }
}

// 与 VansonMod 一致的展示形式：[模块+0x基址]+0x偏移+0x偏移
- (NSString *)vlChainTitleForModule:(NSString *)module
                         baseOffset:(uint64_t)baseOffset
                            offsets:(NSArray<NSNumber *> *)offsets {
    NSMutableString *title = [NSMutableString string];
    NSString *name = module.length ? module : @"?";
    [title appendFormat:@"[%@+0x%llX]", name, (unsigned long long)baseOffset];
    for (NSNumber *num in offsets) {
        int64_t off = num.longLongValue;
        if (off < 0) {
            [title appendFormat:@"-0x%llX", (unsigned long long)(-off)];
        } else {
            [title appendFormat:@"+0x%llX", (unsigned long long)off];
        }
    }
    return title;
}

#pragma mark - 进度 HUD

- (void)showPtrHUDWithText:(NSString *)text {
    UIView *host = self.bgView ?: self;
    if (!self.ptrHudView) {
        CGFloat hostW = host.bounds.size.width;
        CGFloat hostH = host.bounds.size.height;
        CGFloat w = MIN(hostW - 60, 300);
        UIView *hud = [[UIView alloc] initWithFrame:CGRectMake((hostW - w) / 2,
                                                              (hostH - 100) / 2, w, 100)];
        hud.backgroundColor = [UIColor colorWithRed:0.05 green:0.055 blue:0.075 alpha:0.97];
        hud.layer.cornerRadius = 14;
        hud.layer.borderWidth = 0.8;
        hud.layer.borderColor = [VLAccentColor() colorWithAlphaComponent:0.25].CGColor;

        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        spinner.color = VLAccentColor();
        spinner.frame = CGRectMake(14, 14, 22, 22);
        [spinner startAnimating];
        [hud addSubview:spinner];

        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(46, 8, w - 60, 34)];
        label.font = [UIFont systemFontOfSize:12];
        label.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.85];
        label.numberOfLines = 2;
        [hud addSubview:label];

        UIButton *cancel = [UIButton buttonWithType:UIButtonTypeCustom];
        cancel.frame = CGRectMake(14, 56, w - 28, 32);
        cancel.layer.cornerRadius = 8;
        cancel.layer.borderWidth = 1;
        cancel.layer.borderColor = [[UIColor redColor] colorWithAlphaComponent:0.45].CGColor;
        [cancel setTitle:VL(@"PtrSearch_Cancel") forState:UIControlStateNormal];
        [cancel setTitleColor:[UIColor colorWithRed:1 green:0.45 blue:0.45 alpha:1] forState:UIControlStateNormal];
        cancel.titleLabel.font = [UIFont boldSystemFontOfSize:13];
        cancel.userInteractionEnabled = YES;
        [cancel addTarget:self action:@selector(cancelPtrChainSearch) forControlEvents:UIControlEventTouchUpInside];
        [hud addSubview:cancel];

        [host addSubview:hud];
        self.ptrHudView = hud;
        self.ptrHudLabel = label;
        self.ptrHudSpinner = spinner;
    }
    self.ptrHudView.hidden = NO;
    self.ptrHudView.userInteractionEnabled = YES;
    self.ptrHudLabel.text = text;
    [self.ptrHudSpinner startAnimating];
    [host bringSubviewToFront:self.ptrHudView];
}

- (void)hidePtrHUD {
    [self.ptrHudSpinner stopAnimating];
    self.ptrHudView.hidden = YES;
}

- (void)cancelPtrChainSearch {
    if (!self.ptrSearching && self.ptrHudView.hidden) return;

    vcore::PtrChainScanner *sc = (vcore::PtrChainScanner *)self.ptrScanner;
    if (sc) sc->cancel();

    // 立即响应：藏掉进度框、放开重入限制，并让本轮结果作废
    self.ptrCancelRequested = YES;
    self.ptrSearchGen++;
    self.ptrSearching = NO;
    self.ptrScanner = nullptr;
    [self hidePtrHUD];
    showToast(VL(@"PtrSearch_Cancelled"));
}

@end