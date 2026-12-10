/**
 * VansonLoader L2.3 - 项目编辑器
 * 支持编辑指针的 UI 模式、数值等
 */

#import "../Models/VLModItem.h"
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@protocol VLLDItemEditorDelegate <NSObject>
- (void)editorDidSaveItem:(VLLDModItem *)item;
- (void)editorDidDeleteItem:(VLLDModItem *)item;
@end

// Backward compatibility
typedef NSObject<VLLDItemEditorDelegate> VItemEditorDelegate;

@interface VLLDItemEditor : NSObject

+ (void)showEditorForItem:(VLLDModItem *)item
               fromWindow:(UIWindow *)window
                 delegate:(id<VLLDItemEditorDelegate>)delegate;
+ (void)showEditorForResult:(VLLDModItem *)item
                    atIndex:(NSInteger)index
                 fromWindow:(UIWindow *)window
                   delegate:(id<VLLDItemEditorDelegate>)delegate;

@end

// Backward compatibility
typedef VLLDItemEditor VItemEditor;

NS_ASSUME_NONNULL_END
