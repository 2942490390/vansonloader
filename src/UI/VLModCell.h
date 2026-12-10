/**
 * VansonLoader L2.3 - 模块化 Cell
 * 支持三种 UI 模式: Card / Slider / Switch
 * 支持特征码多地址展示
 */

#import <UIKit/UIKit.h>
#import "../Models/VLModItem.h"

NS_ASSUME_NONNULL_BEGIN

@protocol VLLDModCellDelegate <NSObject>
// 指针/RVA 操作
- (void)cellDidRequestEdit:(VLLDModItem *)item;
- (void)cellDidToggleLock:(VLLDModItem *)item isLocked:(BOOL)locked;
- (void)cellDidToggleEnabled:(VLLDModItem *)item isEnabled:(BOOL)enabled;
- (void)cellDidToggleRVA:(VLLDModItem *)item;
- (void)cellDidChangeSlider:(VLLDModItem *)item value:(float)value;
- (void)cellDidToggleSwitch:(VLLDModItem *)item isOn:(BOOL)isOn;

// 特征码操作
- (void)cellDidRequestMatch:(VLLDModItem *)item;
- (void)cellDidClickResultValue:(VLLDModItem *)item atIndex:(NSInteger)index address:(uint64_t)addr currentValue:(NSString *)val;
- (void)cellDidChangeModeSegment:(VLLDModItem *)item atIndex:(NSInteger)index mode:(VMUIMode)mode;
- (void)cellDidChangeResultSlider:(VLLDModItem *)item atIndex:(NSInteger)index value:(NSString *)value;
- (void)cellDidChangeResultSwitch:(VLLDModItem *)item atIndex:(NSInteger)index isOn:(BOOL)isOn;
@end

@interface VLLDModCell : UITableViewCell

@property (nonatomic, weak) id<VLLDModCellDelegate> delegate;
@property (nonatomic, strong, readonly) VLLDModItem *item;

- (void)configureWithItem:(VLLDModItem *)item currentValue:(nullable NSString *)value;
- (void)updateValue:(NSString *)value;

@end

// 兼容别名
typedef VLLDModCell VModCell;
#define VModCellDelegate VLLDModCellDelegate

NS_ASSUME_NONNULL_END
