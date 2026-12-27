#import <Foundation/Foundation.h>

@interface StudyHelperAudioCapture : NSObject
@property(nonatomic, copy) void (^onPCM)(NSString *token, NSString *payload);
@property(nonatomic, copy) void (^onFailure)(NSString *token, NSString *message);
- (BOOL)start:(NSString *)token error:(NSError **)error;
- (void)stop:(NSString *)token;
- (NSArray<NSDictionary *> *)finish:(NSString *)token afterSequence:(uint64_t)sequence error:(NSError **)error;
@end
