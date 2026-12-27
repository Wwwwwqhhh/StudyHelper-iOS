#import <UIKit/UIKit.h>
#import <libarkui_ios/BridgePlugin.h>

@interface StudyHelperIOSBridge : BridgePlugin
@property(nonatomic, weak) UIViewController *presenter;
- (NSString *)request:(NSString *)payload;
- (NSString *)cancelRequest:(NSString *)requestID;
- (void)emit:(NSString *)topic value:(NSString *)value;
- (void)dispose;
@end
