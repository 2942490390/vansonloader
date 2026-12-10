/**
 * VansonLoader - 地址操作 / 指针链 UI
 * 1. VLLDAddressActionSheet          长按地址弹出的操作面板（横屏两列 / 竖屏单列）
 * 2. VLLDOffsetCalculatorController  偏移量计算器（十进制 / 十六进制，支持正负）
 * 3. VLLDPtrChainConfigController    指针链搜索配置
 * 4. VLLDTextSheetController         特征码 / 矩阵 / 反汇编文本展示
 */

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/** 设置弹层的整体缩放（跟随主面板右上角 S/M/L，1.0 = L） */
#ifdef __cplusplus
extern "C" {
#endif
void VLSetOverlayScale(CGFloat scale);
CGFloat VLGetOverlayScale(void);
#ifdef __cplusplus
}
#endif

typedef NS_ENUM(NSInteger, VLAddressAction) {
    VLAddressActionCopyAddress = 0,
    VLAddressActionCopyValue,
    VLAddressActionOffsetCalc,
    VLAddressActionPointerChain,
    VLAddressActionGoto,
    VLAddressActionJumpPointer,
    VLAddressActionBreakpoint,
    VLAddressActionSignature,
    VLAddressActionMatrix,
    VLAddressActionDisassembly
};

#pragma mark - 搜索参数

@interface VLLDPtrChainOptions : NSObject
@property (nonatomic, assign) NSInteger levels;        // 级数
@property (nonatomic, assign) uint64_t maxOffset;      // 偏移 HEX
@property (nonatomic, assign) NSInteger nodesPerLevel; // 每层节点
@property (nonatomic, assign) BOOL deepScan;           // 快速 / 深度
@property (nonatomic, assign) NSInteger maxChains;     // 0 = 不限制
@property (nonatomic, copy, nullable) NSString *moduleName; // nil = 全部内存模块
@end

#pragma mark - 长按菜单

@interface VLLDAddressActionSheet : UIView

/**
 * @param valueText 该地址当前显示的值（按当前 tab 类型，如 F32 的 1.6373），用于「复制地址值」
 */
+ (void)showForAddress:(uint64_t)address
                 title:(NSString *)title
             valueText:(nullable NSString *)valueText
               handler:(void (^)(VLAddressAction action))handler;

@end

#pragma mark - 偏移量计算器

// 硬件断点类型选择（读取/写入/读写）
@interface VLLDBpTypeSheet : NSObject
// type: 0=写入 1=读取 2=读写（与 VLWatchType 数值一致）
+ (void)showForAddress:(uint64_t)address onSelect:(void (^)(NSInteger type))block;
@end

// 按地址对齐挑选合法的最小 watch 宽度（硬件要求地址按宽度对齐）
// .mm 里需要 C 链接，否则 ObjC++ 侧会按 C++ 名字修饰去找符号
#ifdef __cplusplus
extern "C" size_t VLWatchBytesForAddress(uint64_t address, size_t preferred);
#else
size_t VLWatchBytesForAddress(uint64_t address, size_t preferred);
#endif

@interface VLLDOffsetCalculatorController : UIViewController

/**
 * @param onResult 确定后回调：offset 为带符号偏移，newAddress 为计算结果
 */
+ (void)presentForAddress:(uint64_t)address
                 onResult:(nullable void (^)(int64_t offset, uint64_t newAddress))onResult;

@end

#pragma mark - 计算结果

@interface VLLDCalcResultController : UIViewController

+ (void)presentBase:(uint64_t)base
             offset:(int64_t)offset
             result:(uint64_t)result
             onGoto:(nullable void (^)(uint64_t address))onGoto;

@end

#pragma mark - 配置弹窗

@interface VLLDPtrChainConfigController : UIViewController

@property (nonatomic, copy) void (^onConfirm)(VLLDPtrChainOptions *options);
@property (nonatomic, copy) void (^onCancel)(void);
@property (nonatomic, copy) NSArray<NSString *> *moduleNames;
// 当前进程主可执行文件的 basename（“主模块”档位）；为空时不展示主模块项
@property (nonatomic, copy, nullable) NSString *mainModuleName;
// 扫描范围是否锁定为“主模块”；YES=主模块，NO 时按 selectedModule 区分全部/指定模块
@property (nonatomic, assign) BOOL selectedMain;

- (instancetype)initWithAddress:(uint64_t)address;

@end

#pragma mark - 文本展示

@interface VLLDTextSheetController : UIViewController

+ (void)presentTitle:(NSString *)title
                lines:(NSArray<NSString *> *)lines
              address:(uint64_t)address;

@end

NS_ASSUME_NONNULL_END