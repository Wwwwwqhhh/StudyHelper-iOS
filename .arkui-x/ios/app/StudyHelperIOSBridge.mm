#import "StudyHelperIOSBridge.h"
@import UserNotifications;
#import "StudyHelperAudioCapture.h"
#import "StudyHelperSpeechEngine.h"
#import <AVFoundation/AVFoundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <PhotosUI/PhotosUI.h>
#import <ImageIO/ImageIO.h>
#import <libarkui_ios/MethodData.h>
extern "C" void StudyHelperReloadWidgets(void);

static NSString *SHJSON(id value) {
    NSData *bytes = [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
    return bytes ? [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding] : @"{}";
}
static NSError *SHError(NSString *message) {
    return [NSError errorWithDomain:@"StudyHelperIOS" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}

static NSString *SHPrivateRoot(NSString *root) {
    if (![root isKindOfClass:NSString.class]) return nil;
    NSString *path = root.stringByStandardizingPath.stringByResolvingSymlinksInPath;
    return [path hasPrefix:[NSHomeDirectory().stringByResolvingSymlinksInPath stringByAppendingString:@"/"]] ? path : nil;
}


@interface SHIOSRequest : NSObject
@property(atomic) BOOL cancelled;
@property(nonatomic, copy) NSString *operation;
@end
@implementation SHIOSRequest
@end

static NSError *SHSizeError(SHIOSRequest *request, NSUInteger maximum) {
    if ([request.operation isEqualToString:@"pickAttachment"]) {
        if (maximum == 8192) return SHError(@"附件超过 8 KB，请截取所需片段后重试");
        if (maximum == 8*1024*1024) return SHError(@"附件超过 8 MiB，请压缩后重试");
        return SHError(@"附件原图超过 32 MiB，请压缩后重试");
    }
    if ([request.operation isEqualToString:@"pickKnowledge"]) return SHError(@"单份资料超过 20 MiB，请拆分后重试");
    return SHError(@"单张图片不能超过 32 MiB");
}

@interface StudyHelperIOSBridge () <UIDocumentPickerDelegate, UIImagePickerControllerDelegate,
    UINavigationControllerDelegate, PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate, AVAudioPlayerDelegate>
@property(nonatomic, strong) StudyHelperAudioCapture *capture;
@property(nonatomic, strong) StudyHelperSpeechEngine *speech;
@property(nonatomic, strong) AVAudioPlayer *narrationPlayer;
@property(nonatomic, copy) NSString *narrationRequestID;
@property(nonatomic, strong) dispatch_queue_t speechQueue;
@property(nonatomic, strong) dispatch_queue_t fileQueue;
@property(nonatomic, copy) NSString *pickerID;
@property(nonatomic, copy) NSString *pickerOperation;
@property(nonatomic, copy) NSString *imageRoot;
@property(nonatomic, strong) UIViewController *activePicker;
@property(atomic) BOOL disposed;
@property(nonatomic, strong) id navigationObserver;
@property(nonatomic, strong) NSProgress *imageLoad;
@property(nonatomic) BOOL pickerResolved;
@property(nonatomic, strong) NSMutableDictionary<NSString *, SHIOSRequest *> *requests;
@property(nonatomic, strong) id backgroundObserver;
@property(nonatomic, strong) id memoryObserver;
@property(nonatomic, strong) id foregroundObserver;
@property(nonatomic) BOOL refreshScheduleOnReturn;
@end

@implementation StudyHelperIOSBridge
- (void)ensureServices {
    if (self.capture) return;
    self.requests = [NSMutableDictionary dictionary];
    self.capture = [[StudyHelperAudioCapture alloc] init];
    self.speech = [[StudyHelperSpeechEngine alloc] init];
    self.speechQueue = dispatch_queue_create("com.hdukk.studyhelper.speech", DISPATCH_QUEUE_SERIAL);
    self.fileQueue = dispatch_queue_create("com.hdukk.studyhelper.files", DISPATCH_QUEUE_SERIAL);
    __weak typeof(self) weakSelf = self;
    self.capture.onPCM = ^(NSString *token, NSString *data) { [weakSelf emit:token value:data]; };
    self.capture.onFailure = ^(NSString *token, NSString *message) {
        [weakSelf emit:[token stringByAppendingString:@"-error"] value:message];
    };
    self.navigationObserver = [NSNotificationCenter.defaultCenter addObserverForName:@"StudyHelperOpenSchedule"
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
            [weakSelf emit:@"scheduleWidgetOpen" value:@""];
        }];
    self.foregroundObserver = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {

            if ([NSUserDefaults.standardUserDefaults objectForKey:@"StudyHelperOpenSchedule"])
                [weakSelf emit:@"scheduleWidgetOpen" value:@""];
            if (weakSelf.refreshScheduleOnReturn) {
                weakSelf.refreshScheduleOnReturn = NO;
                [weakSelf emit:@"scheduleWidgetRefresh" value:@""];
            }
        }];
    self.backgroundObserver = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
            weakSelf.refreshScheduleOnReturn = YES;
            [weakSelf stopBackgroundSpeech];
        }];
    self.memoryObserver = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
            [weakSelf releaseSpeechCache];
        }];
}
- (void)releaseSpeechCache {
    StudyHelperSpeechEngine *engine = self.speech;
    if (engine && self.speechQueue) dispatch_async(self.speechQueue, ^{

        [engine perform:@"speechRelease" arguments:@{} error:nil];
        [engine perform:@"speechReleaseNarration" arguments:@{} error:nil];
    });
}
- (void)stopBackgroundSpeech {
    [self finishNarration:@"cancelled" error:nil];
    for (NSString *requestID in self.requests.allKeys) {
        SHIOSRequest *request = self.requests[requestID];
        NSString *operation = request.operation;
        BOOL cleanup = [operation isEqualToString:@"speechClose"] || [operation isEqualToString:@"speechRelease"];
        if (!cleanup && ([operation hasPrefix:@"speech"] || [operation isEqualToString:@"microphonePermission"] ||
            [operation isEqualToString:@"captureStart"])) {
            [self finish:requestID value:nil error:SHError(@"应用已进入后台，请返回后重新录音")];
            request.cancelled = YES;
        }
    }
    [self releaseSpeechCache];
}
- (void)send:(NSString *)method payload:(NSDictionary *)payload {
    if (self.disposed) return;
    [self callMethod:[[MethodData alloc] initMethodWithName:method parameter:@[SHJSON(payload)]]];
}
- (void)finish:(NSString *)requestID value:(id)value error:(NSError *)error {
    [self finish:requestID value:value error:error cancelledCleanup:nil];
}
- (void)finish:(NSString *)requestID value:(id)value error:(NSError *)error cancelledCleanup:(dispatch_block_t)cleanup {
    dispatch_block_t deliver = ^{
        SHIOSRequest *request = self.requests[requestID];
        if (!request || request.cancelled || self.disposed) { if (cleanup) cleanup(); return; }
        [self.requests removeObjectForKey:requestID];
        [self send:@"iosResponse" payload:error ? @{ @"id":requestID, @"ok":@NO, @"error":error.localizedDescription } :
            @{ @"id":requestID, @"ok":@YES, @"value":value ?: NSNull.null }];
    };
    if (NSThread.isMainThread) deliver(); else dispatch_async(dispatch_get_main_queue(), deliver);
}
- (void)discardSpeechResult:(id)result operation:(NSString *)operation engine:(StudyHelperSpeechEngine *)engine {
    if ([operation isEqualToString:@"speechOpen"] && [result isKindOfClass:NSString.class]) {
        [engine perform:@"speechClose" arguments:@{@"handle":result} error:nil];
    } else if ([operation isEqualToString:@"speechPrepare"]) {
        [engine perform:@"speechRelease" arguments:@{} error:nil];
    } else if ([operation isEqualToString:@"speechSynthesize"] && [result isKindOfClass:NSString.class]) {
        [[NSFileManager defaultManager] removeItemAtPath:result error:nil];
    }
}
- (void)emit:(NSString *)topic value:(NSString *)value {
    [self send:@"iosEvent" payload:@{ @"topic":topic, @"value":value }];
}
- (NSString *)request:(NSString *)payload {
    if (self.disposed) return @"closed";
    if (![payload isKindOfClass:NSString.class]) return @"invalid";
    NSData *data = [payload dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *message = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![message isKindOfClass:NSDictionary.class] || ![message[@"id"] isKindOfClass:NSString.class] ||
        ![message[@"operation"] isKindOfClass:NSString.class] || ![message[@"args"] isKindOfClass:NSDictionary.class]) return @"invalid";
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.disposed) return;
        [self ensureServices];
        if (self.requests[message[@"id"]]) return;
        SHIOSRequest *request = [[SHIOSRequest alloc] init];
        request.operation = message[@"operation"];
        self.requests[message[@"id"]] = request;
        [self dispatchOperation:message[@"operation"] arguments:message[@"args"] requestID:message[@"id"]];
    });
    return @"accepted";
}
- (NSString *)cancelRequest:(NSString *)requestID {
    if (![requestID isKindOfClass:NSString.class]) return @"invalid";
    dispatch_async(dispatch_get_main_queue(), ^{
        SHIOSRequest *request = self.requests[requestID];
        request.cancelled = YES;
        [self.requests removeObjectForKey:requestID];
        if (![self.pickerID isEqualToString:requestID]) return;
        [self.imageLoad cancel];
        [self.activePicker dismissViewControllerAnimated:YES completion:nil];
        [self completePicker:nil error:SHError(@"选择已取消") requestID:requestID];
    });
    return @"accepted";
}
- (void)offerPermissionSettings:(NSString *)permission {
    UIViewController *presenter = self.presenter;
    if (self.disposed || !presenter.viewIfLoaded.window || presenter.presentedViewController ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:
        [NSString stringWithFormat:@"未获得%@权限", permission]
        message:[NSString stringWithFormat:@"如需使用%@，请在系统设置中允许课间学伴访问。", permission]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"打开设置" style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) {
            [UIApplication.sharedApplication openURL:[NSURL URLWithString:UIApplicationOpenSettingsURLString]
                                            options:@{} completionHandler:nil];
        }]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

- (void)replaceHomeworkReminders:(NSString *)json requestID:(NSString *)requestID {
    NSData *data = [json isKindOfClass:NSString.class] ? [json dataUsingEncoding:NSUTF8StringEncoding] : nil;
    NSArray *events = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![events isKindOfClass:NSArray.class]) {
        [self finish:requestID value:nil error:SHError(@"无效的作业提醒")];
        return;
    }
    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    NSString *prefix = @"homework-deadline/";
    [center getPendingNotificationRequestsWithCompletionHandler:^(NSArray<UNNotificationRequest *> *current) {
        NSMutableDictionary<NSString *, UNNotificationRequest *> *existing = [NSMutableDictionary dictionary];
        for (UNNotificationRequest *request in current) {
            if ([request.identifier hasPrefix:prefix]) existing[request.identifier] = request;
        }
        NSUInteger capacity = 64 - MIN(64, current.count - existing.count);
        BOOL limited = events.count > capacity;
        NSMutableDictionary<NSString *, NSDictionary *> *desired = [NSMutableDictionary dictionary];
        NSTimeInterval now = NSDate.date.timeIntervalSince1970;
        for (NSDictionary *event in events) {
            if (desired.count >= capacity) break;
            if (![event isKindOfClass:NSDictionary.class] || ![event[@"id"] isKindOfClass:NSString.class] ||
                ![event[@"at"] isKindOfClass:NSNumber.class] || ![event[@"title"] isKindOfClass:NSString.class] ||
                ![event[@"body"] isKindOfClass:NSString.class] || [event[@"at"] doubleValue] / 1000.0 <= now) continue;
            desired[[prefix stringByAppendingString:event[@"id"]]] = event;
        }
        NSMutableArray<NSString *> *removed = [NSMutableArray array];
        for (NSString *identifier in existing) {
            if (!desired[identifier]) [removed addObject:identifier];
        }
        [center removePendingNotificationRequestsWithIdentifiers:removed];
        dispatch_group_t group = dispatch_group_create();
        __block BOOL failed = NO;
        for (NSString *identifier in desired) {
            NSDictionary *event = desired[identifier];
            if ([existing[identifier].content.body isEqualToString:event[@"body"]]) continue;
            UNMutableNotificationContent *content = [UNMutableNotificationContent new];
            content.title = event[@"title"];
            content.body = event[@"body"];
            content.sound = UNNotificationSound.defaultSound;
            UNTimeIntervalNotificationTrigger *trigger = [UNTimeIntervalNotificationTrigger
                triggerWithTimeInterval:MAX(1, [event[@"at"] doubleValue] / 1000.0 - NSDate.date.timeIntervalSince1970)
                repeats:NO];
            dispatch_group_enter(group);
            [center addNotificationRequest:[UNNotificationRequest requestWithIdentifier:identifier content:content trigger:trigger]
                    withCompletionHandler:^(NSError *error) {
                if (error) @synchronized (group) { failed = YES; }
                dispatch_group_leave(group);
            }];
        }
        dispatch_group_notify(group, dispatch_get_main_queue(), ^{
            NSString *notice = failed ? @"部分提醒未能安排，请检查系统通知权限。" :
                limited ? @"已安排最近的提醒。下次打开应用会补排后续提醒。" : @"";
            [self finish:requestID value:notice error:nil];
        });
    }];
}

- (void)finishNarration:(NSString *)result error:(NSError *)error {
    NSString *requestID = self.narrationRequestID;
    self.narrationRequestID = nil;
    self.narrationPlayer.delegate = nil;
    [self.narrationPlayer stop];
    self.narrationPlayer = nil;
    if (requestID) [self finish:requestID value:result error:error];
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)success {
    if (player == self.narrationPlayer)
        [self finishNarration:@"completed" error:success ? nil : SHError(@"本地朗读播放失败")];
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    if (player == self.narrationPlayer) [self finishNarration:nil error:SHError(@"本地朗读音频无法解码")];
}

- (void)startNarrationPlayback:(NSDictionary *)args requestID:(NSString *)requestID {
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) {
        [self finish:requestID value:@"cancelled" error:nil]; return;
    }
    NSString *path = SHPrivateRoot(args[@"path"]);
    if (!path ||
        [path.lastPathComponent rangeOfString:@"^local-narration-[0-9-]+[.]wav$" options:NSRegularExpressionSearch].location == NSNotFound) {
        [self finish:requestID value:nil error:SHError(@"本地朗读音频路径无效")]; return;
    }
    [self finishNarration:@"cancelled" error:nil];
    self.narrationRequestID = requestID;
    self.narrationPlayer = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:nil];
    self.narrationPlayer.delegate = self;
    if (![self.narrationPlayer play]) [self finishNarration:nil error:SHError(@"本地朗读播放失败")];
}

- (void)dispatchOperation:(NSString *)operation arguments:(NSDictionary *)args requestID:(NSString *)requestID {
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground &&
        ([operation isEqualToString:@"speechOpen"] || [operation isEqualToString:@"speechPrepare"] ||
         [operation isEqualToString:@"speechSynthesize"] || [operation isEqualToString:@"captureStart"] || [operation isEqualToString:@"microphonePermission"])) {
        [self finish:requestID value:nil error:SHError(@"请返回应用后再开始语音识别")]; return;
    }
    if ([operation isEqualToString:@"pageTopInset"]) {
        [self finish:requestID value:@(self.presenter.viewIfLoaded.safeAreaInsets.top).stringValue error:nil];
        return;
    }
    if ([operation isEqualToString:@"narrationPlay"]) {
        [self startNarrationPlayback:args requestID:requestID]; return;
    }
    if ([operation isEqualToString:@"narrationStop"]) {
        [self finishNarration:@"cancelled" error:nil];
        [self finish:requestID value:@"" error:nil]; return;
    }
    if ([operation hasPrefix:@"speech"]) {
        if (([operation isEqualToString:@"speechOpen"] || [operation isEqualToString:@"speechPrepare"]) &&
            ![args[@"directory"] isKindOfClass:NSString.class]) {
            [self finish:requestID value:nil error:SHError(@"模型目录无效")]; return;
        }
        if ([operation isEqualToString:@"speechAccept"] &&
            (![args[@"pcm"] isKindOfClass:NSString.class] || ![args[@"final"] isKindOfClass:NSNumber.class])) {
            [self finish:requestID value:nil error:SHError(@"音频参数无效")]; return;
        }
        SHIOSRequest *request = self.requests[requestID];
        StudyHelperSpeechEngine *engine = self.speech;
        const BOOL cleanupOperation = [operation isEqualToString:@"speechClose"] || [operation isEqualToString:@"speechRelease"];
        dispatch_async(self.speechQueue, ^{
            @autoreleasepool {

                if ((request.cancelled || self.disposed) && !cleanupOperation) return;
                NSError *error = nil;
                id result = [engine perform:operation arguments:args error:&error];
                if (request.cancelled || self.disposed) {
                    [self discardSpeechResult:result operation:operation engine:engine];
                    return;
                }
                [self finish:requestID value:result error:error cancelledCleanup:^{

                    dispatch_async(self.speechQueue, ^{ [self discardSpeechResult:result operation:operation engine:engine]; });
                }];
            }
        });
    } else if ([operation isEqualToString:@"microphonePermission"]) {
        if (AVAudioSession.sharedInstance.recordPermission == AVAudioSessionRecordPermissionDenied) {
            [self finish:requestID value:@NO error:nil];
            [self offerPermissionSettings:@"麦克风"];
            return;
        }
        [AVAudioSession.sharedInstance requestRecordPermission:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!self.requests[requestID] || self.disposed) return;
                [self finish:requestID value:@(granted) error:nil];
                if (!granted) [self offerPermissionSettings:@"麦克风"];
            });
        }];
    } else if ([operation isEqualToString:@"captureStart"]) {
        if (![args[@"token"] isKindOfClass:NSString.class] ||
            AVAudioSession.sharedInstance.recordPermission != AVAudioSessionRecordPermissionGranted) {
            [self finish:requestID value:nil error:SHError(@"请在系统设置中允许麦克风权限")]; return;
        }
        NSError *error;
        if (![self.capture start:args[@"token"] error:&error] && !error) error = SHError(@"无法启动麦克风");
        [self finish:requestID value:@"" error:error];
    } else if ([operation isEqualToString:@"captureStop"]) {
        if (![args[@"token"] isKindOfClass:NSString.class]) {
            [self finish:requestID value:nil error:SHError(@"录音编号无效")]; return;
        }
        if (args[@"afterSequence"] && (![args[@"afterSequence"] isKindOfClass:NSNumber.class] ||
            [args[@"afterSequence"] doubleValue] < 0)) {
            [self.capture stop:args[@"token"]];
            [self finish:requestID value:nil error:SHError(@"录音帧编号无效")]; return;
        }
        NSError *error;
        NSArray *frames = @[];
        if (args[@"afterSequence"]) frames = [self.capture finish:args[@"token"]
            afterSequence:[args[@"afterSequence"] unsignedLongLongValue] error:&error];
        else [self.capture stop:args[@"token"]];
        [self finish:requestID value:frames error:error];
    } else if ([operation isEqualToString:@"pickAttachment"] || [operation isEqualToString:@"pickKnowledge"]) {
        [self pickDocuments:operation requestID:requestID];
    } else if ([operation isEqualToString:@"pickImage"]) {
        [self pickImage:args requestID:requestID];
    } else if ([operation isEqualToString:@"removeImage"]) {
        [self removeImage:args requestID:requestID];
    } else if ([operation isEqualToString:@"prepareQuestionImage"]) {
        [self prepareQuestionImage:args requestID:requestID];
    } else if ([operation isEqualToString:@"homeworkReminderPermission"]) {
        [UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:
            (UNAuthorizationOptionAlert | UNAuthorizationOptionSound) completionHandler:^(BOOL granted, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self finish:requestID value:@(granted) error:error]; });
        }];
    } else if ([operation isEqualToString:@"replaceHomeworkReminders"]) {
        [self replaceHomeworkReminders:args[@"json"] requestID:requestID];
    } else if ([operation isEqualToString:@"publishWidget"]) {
        [self publishWidget:args requestID:requestID];
    } else if ([operation isEqualToString:@"peekWidgetNavigation"]) {
        id pending = [NSUserDefaults.standardUserDefaults objectForKey:@"StudyHelperOpenSchedule"];

        if ([pending isKindOfClass:NSNumber.class] && [pending boolValue]) {
            pending = NSUUID.UUID.UUIDString;
            [NSUserDefaults.standardUserDefaults setObject:pending forKey:@"StudyHelperOpenSchedule"];
        }
        [self finish:requestID value:[pending isKindOfClass:NSString.class] ? pending : @"" error:nil];
    } else if ([operation isEqualToString:@"ackWidgetNavigation"]) {
        NSString *identifier = args[@"id"];
        if (![identifier isKindOfClass:NSString.class] || !identifier.length) {
            [self finish:requestID value:nil error:SHError(@"组件跳转编号无效")]; return;
        }
        id pending = [NSUserDefaults.standardUserDefaults objectForKey:@"StudyHelperOpenSchedule"];

        if ([pending isKindOfClass:NSString.class] && [pending isEqualToString:identifier])
            [NSUserDefaults.standardUserDefaults removeObjectForKey:@"StudyHelperOpenSchedule"];
        [self finish:requestID value:@"" error:nil];
    } else if ([operation isEqualToString:@"back"]) {
        [self finish:requestID value:nil error:SHError(@"请使用系统手势返回主屏幕")];
    } else [self finish:requestID value:nil error:SHError(@"未知的 iOS 操作")];
}
- (BOOL)beginPicker:(NSString *)operation requestID:(NSString *)requestID {
    if (self.disposed) return NO;
    if (self.pickerID || !self.presenter || self.presenter.presentedViewController) {
        [self finish:requestID value:nil error:SHError(@"已有系统选择界面正在使用，请关闭后重试")]; return NO;
    }
    self.pickerID = requestID; self.pickerOperation = operation; self.pickerResolved = NO;
    return YES;
}
- (void)completePicker:(id)value error:(NSError *)error {
    [self completePicker:value error:error requestID:self.pickerID];
}
- (void)completePicker:(id)value error:(NSError *)error requestID:(NSString *)requestID {

    if (!requestID || ![self.pickerID isEqualToString:requestID]) return;
    self.pickerID = nil; self.pickerOperation = nil; self.imageRoot = nil; self.activePicker = nil;
    self.imageLoad = nil; self.pickerResolved = NO;
    [self finish:requestID value:value error:error];
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if (presentationController.presentedViewController != self.activePicker || self.pickerResolved) return;
    [self completePicker:[self.pickerOperation isEqualToString:@"pickKnowledge"] ? (id)@[] : NSNull.null error:nil];
}
- (void)presentPicker:(UIViewController *)picker {
    NSString *requestID = self.pickerID;
    if (!self.presenter.view.window || self.presenter.presentedViewController) {
        [self completePicker:nil error:SHError(@"当前页面暂时无法打开系统选择器，请返回后重试") requestID:requestID];
        return;
    }
    @try {
        picker.presentationController.delegate = self;
        [self.presenter presentViewController:picker animated:YES completion:^{

            if (self.activePicker == picker && !self.disposed) picker.presentationController.delegate = self;
        }];
    } @catch (NSException *exception) {
        [self completePicker:nil error:SHError(@"系统选择界面无法打开，请重试") requestID:requestID];
    }
}
- (void)pickDocuments:(NSString *)operation requestID:(NSString *)requestID {
    if (![self beginPicker:operation requestID:requestID]) return;
    BOOL knowledge = [operation isEqualToString:@"pickKnowledge"];
    NSArray<NSString *> *extensions = knowledge ? @[@"txt", @"md", @"pdf"] :
        @[@"png", @"jpg", @"jpeg", @"webp", @"gif", @"bmp", @"heic", @"heif", @"pdf",
          @"doc", @"docx", @"ppt", @"pptx", @"txt", @"md", @"csv", @"json", @"log"];
    NSMutableArray<UTType *> *types = [NSMutableArray arrayWithObject:UTTypePlainText];
    for (NSString *suffix in extensions) {
        UTType *type = [UTType typeWithFilenameExtension:suffix];
        if (type && ![types containsObject:type]) [types addObject:type];
    }
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
    picker.allowsMultipleSelection = knowledge;
    picker.delegate = self; self.activePicker = picker;
    picker.presentationController.delegate = self;
    [self presentPicker:picker];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    if (controller != self.activePicker || self.pickerResolved) return;
    [self completePicker:[self.pickerOperation isEqualToString:@"pickKnowledge"] ? (id)@[] : NSNull.null error:nil];
}
- (BOOL)continueFileRequest:(SHIOSRequest *)request error:(NSError **)error {
    if (!request || request.cancelled || self.disposed) {
        if (error) *error = SHError(@"文件操作已取消"); return NO;
    }
    return YES;
}
- (NSData *)readURL:(NSURL *)url maximum:(NSUInteger)maximum request:(SHIOSRequest *)request error:(NSError **)error {
    if (![self continueFileRequest:request error:error]) return nil;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    @try {
        NSNumber *regular, *size;
        if (![url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:error] || !regular.boolValue ||
            ![url getResourceValue:&size forKey:NSURLFileSizeKey error:error]) {
            if (error && !*error) *error = SHError(@"请选择普通文件"); return nil;
        }
        if (size.unsignedLongLongValue > maximum) { if (error) *error = SHSizeError(request, maximum); return nil; }

        NSInputStream *stream = [NSInputStream inputStreamWithURL:url];
        if (!stream) { if (error) *error = SHError(@"无法打开所选文件"); return nil; }
        [stream open];
        NSMutableData *data = [NSMutableData data];
        uint8_t buffer[65536];
        @try {
            NSInteger count;
            while ((count = [stream read:buffer maxLength:sizeof(buffer)]) > 0) {

                if (![self continueFileRequest:request error:error]) return nil;
                if (data.length + (NSUInteger)count > maximum) {
                    if (error) *error = SHSizeError(request, maximum); return nil;
                }
                [data appendBytes:buffer length:(NSUInteger)count];
            }
            if (count < 0) { if (error) *error = stream.streamError ?: SHError(@"文件读取失败"); return nil; }
            if (![self continueFileRequest:request error:error]) return nil;
            if (size && data.length != size.unsignedLongLongValue) {
                if (error) *error = SHError(@"所选文件在读取时发生变化，请重新选择"); return nil;
            }
            return data;
        } @finally { [stream close]; }
    } @finally { if (scoped) [url stopAccessingSecurityScopedResource]; }
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (controller != self.activePicker || self.pickerResolved) return;
    self.pickerResolved = YES;
    NSString *requestID = self.pickerID;
    SHIOSRequest *request = self.requests[requestID];
    BOOL knowledge = [self.pickerOperation isEqualToString:@"pickKnowledge"];
    if (!urls.count || urls.count > (knowledge ? 10 : 1)) {
        [self completePicker:nil error:SHError(@"附件请选择一份，课程资料每次请选择 1—10 份")]; return;
    }
    dispatch_async(self.fileQueue, ^{
        @autoreleasepool {
            NSError *error;
            NSMutableArray *files = [NSMutableArray array]; NSUInteger total = 0;
            for (NSURL *url in urls) {
                if (![self continueFileRequest:request error:&error]) break;
                NSString *name = url.lastPathComponent;
                NSString *extension = name.pathExtension.lowercaseString;

                if (!knowledge && ([extension isEqualToString:@"heic"] || [extension isEqualToString:@"heif"])) {
                    NSData *original = [self readURL:url maximum:32*1024*1024 request:request error:&error];
                    NSDictionary *image = original && !error ? [self questionImageData:original request:request error:&error] : nil;
                    NSDictionary *suffixes = @{@"image/jpeg":@"jpg", @"image/png":@"png",
                        @"image/gif":@"gif", @"image/webp":@"webp"};
                    NSString *suffix = image ? suffixes[image[@"mime"]] : nil;
                    if (!suffix || error) {
                        if (!error) error = SHError(@"无法转换照片，请选择 JPEG 或 PNG 图片");
                        break;
                    }
                    [files addObject:@{@"name":[name.stringByDeletingPathExtension stringByAppendingPathExtension:suffix],
                        @"text":@"", @"base64":image[@"base64"]}];
                    continue;
                }
                BOOL binary = [@[@"png",@"jpg",@"jpeg",@"webp",@"gif",@"bmp",@"pdf",@"doc",@"docx",@"ppt",@"pptx"] containsObject:extension];
                if (knowledge && ![@[@"md",@"txt",@"pdf"] containsObject:extension]) { error = SHError(@"仅支持 UTF-8 Markdown、TXT 和文字 PDF"); break; }
                if (!knowledge && !binary && ![@[@"txt",@"md",@"csv",@"json",@"log"] containsObject:extension]) { error = SHError(@"不支持此附件格式"); break; }
                NSData *bytes = [self readURL:url maximum:knowledge ? 20*1024*1024 : binary ? 8*1024*1024 : 8192 request:request error:&error];
                if (!bytes || error) { if (!error) error = SHError(@"无法读取所选文件"); break; }
                if (![self continueFileRequest:request error:&error]) break;
                total += bytes.length;
                if (knowledge && total > 40*1024*1024) { error = SHError(@"本批资料超过 40 MiB，请分批导入"); break; }
                if (knowledge || binary) [files addObject:@{ @"name":name, @"text":@"", @"base64":[bytes base64EncodedStringWithOptions:0] }];
                else {
                    NSString *text = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
                    if (!text) { error = SHError(@"文字编码异常，请转换为 UTF-8 后重试"); break; }
                    [files addObject:@{ @"name":name, @"text":text }];
                }
            }
            if (![self continueFileRequest:request error:&error]) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self completePicker:knowledge ? files : files.firstObject error:error requestID:requestID];
            });
        }
    });
}
- (void)pickImage:(NSDictionary *)args requestID:(NSString *)requestID {
    if (self.disposed) return;
    NSString *root = SHPrivateRoot(args[@"root"]);
    if (!root || ![args[@"camera"] isKindOfClass:NSNumber.class]) {
        [self finish:requestID value:nil error:SHError(@"图片选择参数无效")]; return;
    }
    if (![self beginPicker:@"pickImage" requestID:requestID]) return;
    self.imageRoot = [root stringByAppendingPathComponent:@"wrong-question-images"];
    if (![args[@"camera"] boolValue]) {

        PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
        configuration.filter = PHPickerFilter.imagesFilter;
        configuration.selectionLimit = 1;
        configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
        picker.delegate = self; self.activePicker = picker;
        picker.presentationController.delegate = self;
        [self presentPicker:picker];
        return;
    }
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) {
        [self completePicker:nil error:SHError(@"当前设备没有可用相机，请从相册选择")]; return;
    }
    AVAuthorizationStatus permission = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (permission == AVAuthorizationStatusNotDetermined) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (![self.pickerID isEqualToString:requestID] || self.disposed) return;
                if (granted) [self presentCamera:requestID];
                else {
                    [self completePicker:nil error:SHError(@"未获得相机权限，请在系统设置中允许或改用相册") requestID:requestID];
                    if ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo] == AVAuthorizationStatusDenied)
                        [self offerPermissionSettings:@"相机"];
                }
            });
        }];
    } else if (permission == AVAuthorizationStatusAuthorized) [self presentCamera:requestID];
    else {
        [self completePicker:nil error:SHError(@"未获得相机权限，请在系统设置中允许或改用相册")];
        if (permission == AVAuthorizationStatusDenied) [self offerPermissionSettings:@"相机"];
    }
}
- (void)presentCamera:(NSString *)requestID {
    if (![self.pickerID isEqualToString:requestID] || self.disposed) return;
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = UIImagePickerControllerSourceTypeCamera;
    picker.delegate = self; self.activePicker = picker;
    picker.presentationController.delegate = self;
    [self presentPicker:picker];
}
- (NSString *)storeImageData:(NSData *)bytes root:(NSString *)root request:(SHIOSRequest *)request error:(NSError **)error {
    if (![self continueFileRequest:request error:error]) return nil;

    if (!bytes.length || bytes.length > 32*1024*1024 || !SHPrivateRoot(root)) {
        if (error) *error = SHError(@"图片为空、目录无效或超过 32 MiB"); return nil;
    }
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)bytes,
        (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceShouldCache:@NO});
    NSDictionary *properties = source ? CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, nullptr)) : nil;
    NSString *identifier = source ? (__bridge NSString *)CGImageSourceGetType(source) : nil;
    UTType *type = identifier ? [UTType typeWithIdentifier:identifier] : nil;
    NSString *extension = type.preferredFilenameExtension;
    BOOL valid = [properties[(__bridge NSString *)kCGImagePropertyPixelWidth] unsignedLongLongValue] > 0 &&
        [properties[(__bridge NSString *)kCGImagePropertyPixelHeight] unsignedLongLongValue] > 0 && extension.length;
    if (source) CFRelease(source);
    if (!valid) { if (error) *error = SHError(@"无法读取该图片格式"); return nil; }
    if (![self continueFileRequest:request error:error]) return nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:error]) return nil;
    NSString *path = [root stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:extension]];
    if (![bytes writeToFile:path options:NSDataWritingAtomic error:error]) return nil;
    if (![self continueFileRequest:request error:error]) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil]; return nil;
    }
    return path;
}
- (void)finishImage:(NSString *)path error:(NSError *)error requestID:(NSString *)requestID {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.disposed || ![self.pickerID isEqualToString:requestID]) {

            if (path) dispatch_async(self.fileQueue, ^{ [[NSFileManager defaultManager] removeItemAtPath:path error:nil]; });
            return;
        }
        [self completePicker:path ? [NSURL fileURLWithPath:path].absoluteString : nil error:error requestID:requestID];
    });
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    if (picker != self.activePicker || self.pickerResolved) return;
    self.pickerResolved = YES;
    NSString *requestID = self.pickerID, *root = self.imageRoot;
    SHIOSRequest *request = self.requests[requestID];
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) { [self completePicker:NSNull.null error:nil requestID:requestID]; return; }
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (![provider hasItemConformingToTypeIdentifier:UTTypeImage.identifier]) {
        [self completePicker:nil error:SHError(@"请选择可以读取的图片") requestID:requestID]; return;
    }
    self.imageLoad = [provider loadFileRepresentationForTypeIdentifier:UTTypeImage.identifier completionHandler:^(NSURL *url, NSError *loadError) {
        @autoreleasepool {
            NSError *error = loadError;
            NSData *bytes = url && !error ? [self readURL:url maximum:32*1024*1024 request:request error:&error] : nil;
            if (!bytes && !error) error = SHError(@"相册图片读取失败，请检查图片是否已从 iCloud 下载");

            NSString *path = bytes && !error ? [self storeImageData:bytes root:root request:request error:&error] : nil;
            [self finishImage:path error:error requestID:requestID];
        }
    }];
}
- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    if (picker != self.activePicker || self.pickerResolved) return;
    self.pickerResolved = YES;
    NSString *requestID = self.pickerID;
    [picker dismissViewControllerAnimated:YES completion:^{ [self completePicker:NSNull.null error:nil requestID:requestID]; }];
}
- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey,id> *)info {
    if (picker != self.activePicker || self.pickerResolved) return;
    self.pickerResolved = YES;
    UIImage *image = info[UIImagePickerControllerOriginalImage];
    NSString *root = self.imageRoot, *requestID = self.pickerID;
    SHIOSRequest *request = self.requests[requestID];
    [picker dismissViewControllerAnimated:YES completion:nil];
    dispatch_async(self.fileQueue, ^{
        @autoreleasepool {
            NSError *error;
            if (![self continueFileRequest:request error:&error]) return;
            NSData *bytes = image ? UIImageJPEGRepresentation(image, 0.95) : nil;
            NSString *path = [self storeImageData:bytes root:root request:request error:&error];
            [self finishImage:path error:error requestID:requestID];
        }
    });
}
- (void)removeImage:(NSDictionary *)args requestID:(NSString *)requestID {
    NSString *root = SHPrivateRoot(args[@"root"]);
    NSURL *url = [args[@"path"] isKindOfClass:NSString.class] ? [NSURL URLWithString:args[@"path"]] : nil;
    NSString *expected = [root stringByAppendingPathComponent:@"wrong-question-images"];
    NSString *path = url.path.stringByResolvingSymlinksInPath;
    if (!root || !url.isFileURL || ![path.stringByDeletingLastPathComponent isEqualToString:expected]) {
        [self finish:requestID value:nil error:SHError(@"图片不在错题本私有目录")]; return;
    }
    dispatch_async(self.fileQueue, ^{
        NSError *error;
        if ([[NSFileManager defaultManager] fileExistsAtPath:path]) [[NSFileManager defaultManager] removeItemAtPath:path error:&error];
        [self finish:requestID value:@"" error:error];
    });
}
- (NSDictionary *)questionImageData:(NSData *)bytes request:(SHIOSRequest *)request error:(NSError **)error {
    if (![self continueFileRequest:request error:error]) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)bytes,
        (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceShouldCache:@NO});
    if (!source) { if (error) *error = SHError(@"无法读取图片"); return nil; }
    CGImageRef thumbnail = nullptr, flattened = nullptr;
    CGContextRef context = nullptr;
    CGColorSpaceRef colorSpace = nullptr;
    @try {
        NSString *identifier = (__bridge NSString *)CGImageSourceGetType(source);
        NSDictionary *mimeTypes = @{UTTypeJPEG.identifier:@"image/jpeg", UTTypePNG.identifier:@"image/png",
            UTTypeGIF.identifier:@"image/gif", UTTypeWebP.identifier:@"image/webp"};
        NSString *mime = identifier ? mimeTypes[identifier] : nil;
        if (mime && bytes.length > 0 && bytes.length <= 8*1024*1024) {

            return @{@"mime":mime, @"base64":[bytes base64EncodedStringWithOptions:0]};
        }
        NSDictionary *options = @{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
            (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
            (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@3072,
            (__bridge NSString *)kCGImageSourceShouldCacheImmediately:@YES};
        thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
        if (!thumbnail) { if (error) *error = SHError(@"图片格式无法转换，请使用 JPEG 或 PNG 图片"); return nil; }
        if (![self continueFileRequest:request error:error]) return nil;
        const size_t width = CGImageGetWidth(thumbnail), height = CGImageGetHeight(thumbnail);
        if (!width || !height || width > 3072 || height > 3072) {
            if (error) *error = SHError(@"图片尺寸无效"); return nil;
        }
        colorSpace = CGColorSpaceCreateDeviceRGB();
        context = CGBitmapContextCreate(nullptr, width, height, 8, width*4, colorSpace, kCGImageAlphaNoneSkipLast);
        if (!context) { if (error) *error = SHError(@"内存不足，请缩小图片后重试"); return nil; }

        CGContextSetRGBFillColor(context, 1, 1, 1, 1);
        CGContextFillRect(context, CGRectMake(0, 0, width, height));
        CGContextDrawImage(context, CGRectMake(0, 0, width, height), thumbnail);
        flattened = CGBitmapContextCreateImage(context);
        if (!flattened) { if (error) *error = SHError(@"无法准备图片内容"); return nil; }
        for (NSNumber *quality in @[@0.92,@0.82,@0.72]) {
            if (![self continueFileRequest:request error:error]) return nil;
            NSMutableData *encoded = [NSMutableData data];
            CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)encoded,
                (__bridge CFStringRef)UTTypeJPEG.identifier, 1, nullptr);
            if (!destination) { if (error) *error = SHError(@"JPEG 编码器不可用"); return nil; }
            CGImageDestinationAddImage(destination, flattened,
                (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageDestinationLossyCompressionQuality:quality});
            const BOOL success = CGImageDestinationFinalize(destination);
            CFRelease(destination);
            if (success && encoded.length && encoded.length <= 8*1024*1024) {
                return @{@"mime":@"image/jpeg", @"base64":[encoded base64EncodedStringWithOptions:0]};
            }
        }
        if (error) *error = SHError(@"识别副本仍超过 8 MiB，请裁剪题目区域后重试");
        return nil;
    } @finally {
        if (flattened) CGImageRelease(flattened);
        if (context) CGContextRelease(context);
        if (colorSpace) CGColorSpaceRelease(colorSpace);
        if (thumbnail) CGImageRelease(thumbnail);
        CFRelease(source);
    }
}
- (void)prepareQuestionImage:(NSDictionary *)args requestID:(NSString *)requestID {
    NSURL *url = [args[@"path"] isKindOfClass:NSString.class] ? [NSURL URLWithString:args[@"path"]] : nil;
    NSString *path = url.path.stringByResolvingSymlinksInPath;
    if (!url.isFileURL || url.host.length || url.query.length || url.fragment.length || !SHPrivateRoot(path) ||
        ![path.stringByDeletingLastPathComponent.lastPathComponent isEqualToString:@"wrong-question-images"]) {
        [self finish:requestID value:nil error:SHError(@"图片不在错题本私有目录")]; return;
    }
    SHIOSRequest *request = self.requests[requestID];
    dispatch_async(self.fileQueue, ^{
        @autoreleasepool {
            NSError *error;
            NSData *bytes = [self readURL:[NSURL fileURLWithPath:path] maximum:32*1024*1024 request:request error:&error];
            NSDictionary *image = bytes ? [self questionImageData:bytes request:request error:&error] : nil;
            if (![self continueFileRequest:request error:&error]) return;
            [self finish:requestID value:image error:error];
        }
    });
}
- (void)publishWidget:(NSDictionary *)args requestID:(NSString *)requestID {

    NSString *group = [NSBundle.mainBundle objectForInfoDictionaryKey:@"StudyHelperAppGroup"];
    NSURL *container = group.length ? [[NSFileManager defaultManager] containerURLForSecurityApplicationGroupIdentifier:group] : nil;
    NSString *json = args[@"json"];
    if (!container || ![json isKindOfClass:NSString.class]) {
        [self finish:requestID value:nil error:SHError(@"课表组件共享容器尚未配置")]; return;
    }
    NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
    if (data.length > 4*1024*1024) {
        [self finish:requestID value:nil error:SHError(@"scheduleWidgetTooLarge")]; return;
    }
    if (!data.length || ![NSJSONSerialization JSONObjectWithData:data options:0 error:nil]) {
        [self finish:requestID value:nil error:SHError(@"课表组件快照无效")]; return;
    }
    dispatch_async(self.fileQueue, ^{
        NSError *error;
        [data writeToURL:[container URLByAppendingPathComponent:@"schedule-widget.json"] options:NSDataWritingAtomic error:&error];
        if (!error) {

            StudyHelperReloadWidgets();
        }
        [self finish:requestID value:@"" error:error];
    });
}
- (void)dispose {
    if (self.disposed) return;
    [self.capture stop:nil];
    [self finishNarration:@"cancelled" error:nil];
    [self.imageLoad cancel];
    if (self.navigationObserver) [NSNotificationCenter.defaultCenter removeObserver:self.navigationObserver];
    if (self.backgroundObserver) [NSNotificationCenter.defaultCenter removeObserver:self.backgroundObserver];
    if (self.memoryObserver) [NSNotificationCenter.defaultCenter removeObserver:self.memoryObserver];
    if (self.foregroundObserver) [NSNotificationCenter.defaultCenter removeObserver:self.foregroundObserver];
    self.navigationObserver = nil; self.backgroundObserver = nil; self.memoryObserver = nil; self.foregroundObserver = nil;
    [self.activePicker dismissViewControllerAnimated:NO completion:nil];
    [self emit:@"__bridgeClosed" value:@""];
    for (SHIOSRequest *request in self.requests.allValues) request.cancelled = YES;
    [self.requests removeAllObjects];
    self.pickerID = nil; self.activePicker = nil; self.imageRoot = nil;
    self.disposed = YES;
    if (self.speechQueue) dispatch_async(self.speechQueue, ^{ self.speech = nil; });
    [self unRegister:self.bridgeName];
}
@end
