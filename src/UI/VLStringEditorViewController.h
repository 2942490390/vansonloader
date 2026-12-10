#import <UIKit/UIKit.h>
#import "VLStringMemorySession.h"

@interface VLLDStringEditorViewController : UIViewController
@property(nonatomic, strong) VLLDStringMemorySession *session;
@property(nonatomic) uint64_t initialAddress;
@property(nonatomic, copy) void (^didChangeMemory)(void);
@end
