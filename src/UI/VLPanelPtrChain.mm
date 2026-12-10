/**
 * VansonLoader - 指针页长按菜单 + 指针链搜索流程
 */

#import "VLPanel+Internal.h"
#import "VLPointerChainUI.h"
#import "../Core/VLPointerChain.hpp"

#import <mach-o/dyld.h>

#pragma mark - 指针有效性

// 读一个 64 位值并判断它是不是「可用的用户态指针」。
// iOS 用户态地址在 arm64 上必须落在 0x0000_0000_0000_1000 ~ 0x0000_FFFF_FFFF_FFFF；
// 0xBDE4BDA5E5A0BDE4 这类高位非零的值不可能是指针（实际是内存里的 UTF-8 文本字节）。
// arm64e 的指针可能带 PAC 签名或 TBI 标志，尝试剥离后再判定。
static BOOL VLProbeUserAddress(uint64_t addr) {
    if (addr < 0x1000 || addr > 0x0000FFFFFFFFFFFFULL) return NO;
    NSData *probe = [[VModEngine shared] readMemory:addr length:8];
    return probe.length >= 8;
}

static BOOL VLResolveUserPointer(uint64_t raw, uint64_t *outPtr, BOOL *outStripped) {
    if (outStripped) *outStripped = NO;
    if (raw == 0) return NO;

    if (VLProbeUserAddress(raw)) {
        if (outPtr) *outPtr = raw;
        return YES;
    }
    // 剥离 TBI（高 8 位标志）后再试
    uint64_t tbi = raw & 0x00FFFFFFFFFFFFFFULL;
    if (tbi != raw && VLProbeUserAddress(tbi)) {
        if (outPtr) *outPtr = tbi;
        if (outStripped) *outStripped = YES;
        return YES;
    }
    // 剥离 PAC（高 16 位签名）后再试
    uint64_t pac = raw & 0x0000FFFFFFFFFFFFULL;
    if (pac != raw && VLProbeUserAddress(pac)) {
        if (outPtr) *outPtr = pac;
        if (outStripped) *outStripped = YES;
        return YES;
    }
    return NO;
}

@implementation VLLDPanelImpl (PtrChain)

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
    [VLLDAddressActionSheet showForAddress:addr title:title valueText:valueText handler:^(VLAddressAction action) {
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
            [VLLDOffsetCalculatorController presentForAddress:addr onResult:^(int64_t offset, uint64_t newAddress) {
                [VLLDCalcResultController presentBase:addr offset:offset result:newAddress onGoto:^(uint64_t a) {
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
            uint64_t raw = 0;
            NSData *data = [[VModEngine shared] readMemory:addr length:8];
            if (data.length < 8) {
                showToast(VL(@"PtrMenu_JumpFailed"));
                break;
            }
            memcpy(&raw, data.bytes, 8);

            uint64_t ptr = 0;
            BOOL stripped = NO;
            if (!VLResolveUserPointer(raw, &ptr, &stripped)) {
                // 存的是文本/浮点/已释放内存，不是指针，不跳
                showToast([NSString stringWithFormat:VL(@"PtrMenu_JumpInvalid"),
                           [NSString stringWithFormat:@"0x%llX", (unsigned long long)raw]]);
                break;
            }
            if (stripped) {
                showToast([NSString stringWithFormat:VL(@"PtrMenu_JumpPac"),
                           [NSString stringWithFormat:@"0x%llX", (unsigned long long)raw],
                           [NSString stringWithFormat:@"0x%llX", (unsigned long long)ptr]]);
            }
            [self navigateBrowserToAddress:ptr];
            break;
        }
        case VLAddressActionBreakpoint: {
            if (![VLLDDebugEngine isAvailable]) {
                showToast(VL(@"PtrMenu_BpUnavailable"));
                break;
            }
            // 硬件 watchpoint 的宽度受地址对齐限制，先按浏览页当前类型取宽度，再按对齐收敛
            size_t bytes = VLWatchBytesForAddress(addr, self.browserTypeSize ?: 4);
            VLWatchSize size = VLWatchSizeByte4;
            if (bytes == 1) size = VLWatchSizeByte1;
            else if (bytes == 2) size = VLWatchSizeByte2;
            else if (bytes == 8) size = VLWatchSizeByte8;

            __weak __typeof__(self) weakSelf = self;
            uint64_t bpAddr = addr;
            [VLLDBpTypeSheet showForAddress:addr onSelect:^(NSInteger type) {
                VLLDDebugEngine *engine = [VLLDDebugEngine shared];
                if (engine.activeCount >= engine.maxSlots) {
                    showToast(VL(@"Watch_Err_MaxSlots"));
                    return;
                }
                int slot = [engine addWatchpoint:bpAddr type:(VLWatchType)type size:size];
                if (slot >= 0) {
                    showToast([NSString stringWithFormat:@"%@ 0x%llX [%d]", VL(@"Watch_Added"), bpAddr, slot]);
                    [weakSelf jumpToWatchTab];
                } else {
                    showToast(VL(@"Watch_Err_AddFailed"));
                }
            }];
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

// 添加断点后直接切到「监控」页，用户能立刻看到槽位和命中记录
- (void)jumpToWatchTab {
    self.currentSubTab = VLToolboxSubWatch;
    [self switchToTab:VLMainTabToolbox animated:YES];
    [self updateSubTabHighlight];
    self.tbTable.hidden = YES;
    self.browserFusionView.hidden = YES;
    [self showWatchFusionView];
    [self rebuildTbBottomButtons];
    [self.watchSlotTable reloadData];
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
    [VLLDTextSheetController presentTitle:VL(@"PtrMenu_OffsetCalc") lines:lines address:addr];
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
    [VLLDTextSheetController presentTitle:VL(@"PtrMenu_SigCompare") lines:lines address:addr];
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
    [VLLDTextSheetController presentTitle:VL(@"PtrMenu_Matrix") lines:lines address:addr];
}

- (void)showDisassemblyForAddress:(uint64_t)addr {
    NSArray<NSDictionary *> *lines = [[VLLDDebugEngine shared] disassembleAt:addr countBefore:6 countAfter:16 moduleName:nil];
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
    [VLLDTextSheetController presentTitle:VL(@"PtrMenu_Disasm") lines:text address:addr];
}

#pragma mark - 配置弹窗

- (void)presentPtrChainConfigForAddress:(uint64_t)addr {
    VLSetOverlayScale([self vlOverlayScale]);
    VLLDPtrChainConfigController *vc = [[VLLDPtrChainConfigController alloc] initWithAddress:addr];

    // 模块列表与引擎用同一套枚举（dyld 镜像表 + vm_region/proc_regionfilename），
    // 避免「引擎能当基址、界面却选不到」的错位。
    std::vector<vcore::PtrChainModule> mods = vcore::enumerateModules();
    NSMutableArray<NSString *> *modules = [NSMutableArray array];
    NSString *mainName = nil;
    NSMutableArray<NSString *> *appMods = [NSMutableArray array];
    NSMutableArray<NSString *> *sysMods = [NSMutableArray array];
    for (auto &m : mods) {
        NSString *nm = [NSString stringWithUTF8String:m.name.c_str()];
        if (nm.length == 0) continue;
        if (m.isMain) {
            mainName = nm;
            continue;
        }
        if (m.isApp) { if (![appMods containsObject:nm]) [appMods addObject:nm]; }
        else { if (![sysMods containsObject:nm]) [sysMods addObject:nm]; }
    }
    // 列表顺序：主模块 → app 内模块 → 其余，方便按「自己游戏的文件」先找
    if (mainName) [modules addObject:mainName];
    [modules addObjectsFromArray:appMods];
    [modules addObjectsFromArray:sysMods];

    vc.moduleNames = modules;
    vc.mainModuleName = mainName;

    __weak __typeof__(self) weakSelf = self;
    vc.onConfirm = ^(VLLDPtrChainOptions *options) {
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

- (void)startPtrChainSearchFrom:(uint64_t)addr options:(VLLDPtrChainOptions *)options {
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
            VLLDPanelImpl *panelRef = weakSelf;
            results = sc->scan(target, cfg, [sc, lastUIRef, panelRef](int level, int levels, double pct, size_t found, const char *stage) {
                CFTimeInterval now = CFAbsoluteTimeGetCurrent();
                if (now - *lastUIRef > 0.10 || pct >= 1.0) {
                    *lastUIRef = now;
                    int percent = (int)(pct * 100.0);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        VLLDPanelImpl *panel = panelRef;
                        if (!panel || !panel.ptrSearching) return;
                        panel.ptrHudLabel.text = [NSString stringWithFormat:VL(@"PtrSearch_Running"),
                                                  level, levels, percent];
                    });
                }
                return !sc->cancelled();
            });

            BOOL wasCancelled = sc->cancelled();
            dispatch_async(dispatch_get_main_queue(), ^{
                VLLDPanelImpl *panel = weakSelf;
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
                                options:(VLLDPtrChainOptions *)options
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