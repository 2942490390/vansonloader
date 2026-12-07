/**
 * VansonLoader - 地址操作 / 指针链 UI
 * 1. VLAddressActionSheet          长按地址弹出的操作面板（横屏两列 / 竖屏单列）
 * 2. VLOffsetCalculatorController  偏移量计算器（十进制 / 十六进制，支持正负）
 * 3. VLPtrChainConfigController    指针链搜索配置
 * 4. VLTextSheetController         特征码 / 矩阵 / 反汇编文本展示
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

@interface VLPtrChainOptions : NSObject
@property (nonatomic, assign) NSInteger levels;        // 级数
@property (nonatomic, assign) uint64_t maxOffset;      // 偏移 HEX
@property (nonatomic, assign) NSInteger nodesPerLevel; // 每层节点
@property (nonatomic, assign) BOOL deepScan;           // 快速 / 深度
@property (nonatomic, assign) NSInteger maxChains;     // 0 = 不限制
@property (nonatomic, copy, nullable) NSString *moduleName; // nil = 全部内存模块
@end

#pragma mark - 长按菜单

@interface VLAddressActionSheet : UIView

/**
 * @param valueText 该地址当前显示的值（按当前 tab 类型，如 F32 的 1.6373），用于「复制地址值」
 */
+ (void)showForAddress:(uint64_t)address
                 title:(NSString *)title
             valueText:(nullable NSString *)valueText
               handler:(void (^)(VLAddressAction action))handler;

@end

#pragma mark - 偏移量计算器

@interface VLOffsetCalculatorController : UIViewController

/**
 * @param onResult 确定后回调：offset 为带符号偏移，newAddress 为计算结果
 */
+ (void)presentForAddress:(uint64_t)address
                 onResult:(nullable void (^)(int64_t offset, uint64_t newAddress))onResult;

@end

#pragma mark - 计算结果

@interface VLCalcResultController : UIViewController

+ (void)presentBase:(uint64_t)base
             offset:(int64_t)offset
             result:(uint64_t)result
             onGoto:(nullable void (^)(uint64_t address))onGoto;

@end

#pragma mark - 配置弹窗

@interface VLPtrChainConfigController : UIViewController

@property (nonatomic, copy) void (^onConfirm)(VLPtrChainOptions *options);
@property (nonatomic, copy) void (^onCancel)(void);
@property (nonatomic, copy) NSArray<NSString *> *moduleNames;

- (instancetype)initWithAddress:(uint64_t)address;

@end

#pragma mark - 文本展示

@interface VLTextSheetController : UIViewController

+ (void)presentTitle:(NSString *)title
                lines:(NSArray<NSString *> *)lines
              address:(uint64_t)address;

@end

NS_ASSUME_NONNULL_END