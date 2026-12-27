#import <Foundation/Foundation.h>


@interface StudyHelperSpeechEngine : NSObject
- (id)perform:(NSString *)operation arguments:(NSDictionary *)arguments error:(NSError **)error;
@end
