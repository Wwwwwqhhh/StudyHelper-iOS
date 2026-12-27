/*
 * Copyright (c) 2023 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#import "AppDelegate.h"
#import "EntryEntryAbilityViewController.h"
#import <libarkui_ios/StageApplication.h>

#import <WebKit/WebKit.h>
#import <objc/runtime.h>
@import UserNotifications;

// ArkUI-X 26.0.0.28 calls this public WebKit entry point from a worker.
// Install before starting the engine. Keep the existing implementation
// (including Xcode diagnostics) and never wait on the UI thread.
typedef void (^SHScriptResult)(id, NSError *);
typedef void (*SHEvaluate)(WKWebView *, SEL, NSString *, SHScriptResult);

static void SHInstallWebKitMainQueue(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SEL selector = @selector(evaluateJavaScript:completionHandler:);
        Method method = class_getInstanceMethod(WKWebView.class, selector);
        if (!method) return;
        SHEvaluate original = (SHEvaluate)method_getImplementation(method);
        IMP guarded = imp_implementationWithBlock(^(WKWebView *view, NSString *script, SHScriptResult completion) {
            if (NSThread.isMainThread) {
                original(view, selector, script, completion);
                return;
            }
            NSString *source = [script copy];
            dispatch_async(dispatch_get_main_queue(), ^{
                static dispatch_once_t logged;
                dispatch_once(&logged, ^{ NSLog(@"StudyHelper WebKit evaluation moved to main queue"); });
                original(view, selector, source, completion);
            });
        });
        method_setImplementation(method, guarded);
    });
}

#define BUNDLE_DIRECTORY @"arkui-x"
#define BUNDLE_NAME @"com.hdukk.studyhelper"

@interface AppDelegate () <UNUserNotificationCenterDelegate>

@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {

    UNUserNotificationCenter.currentNotificationCenter.delegate = self;
    NSURL *launchURL = launchOptions[UIApplicationLaunchOptionsURLKey];
    if ([launchURL isKindOfClass:NSURL.class]) [self routeStudyHelperURL:launchURL];
    SHInstallWebKitMainQueue();
    [StageApplication configModuleWithBundleDirectory:BUNDLE_DIRECTORY];
    [StageApplication launchApplication];

    NSString *instanceName = [NSString stringWithFormat:@"%@:%@:%@",BUNDLE_NAME, @"entry", @"EntryAbility"];
    EntryEntryAbilityViewController *mainView = [[EntryEntryAbilityViewController alloc] initWithInstanceName:instanceName];
    [self setNavRootVC:mainView];
    return YES;
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {
    BOOL homework = [notification.request.identifier hasPrefix:@"homework-deadline/"];
    completionHandler(homework ? UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionSound : 0);
}

- (BOOL)routeStudyHelperURL:(NSURL *)url {
    if (![url.scheme.lowercaseString isEqualToString:@"studyhelper"] ||
        ![url.host.lowercaseString isEqualToString:@"schedule"] || url.user || url.password || url.port ||
        url.query.length || url.fragment.length) return NO;
    // Keep the week and the acknowledgement token in one atomic preference.
    if ([url.path isEqualToString:@"/next"]) {
        [NSUserDefaults.standardUserDefaults setObject:[@"next:" stringByAppendingString:NSUUID.UUID.UUIDString]
                                               forKey:@"StudyHelperOpenSchedule"];
    } else {
        if (url.path.length && ![url.path isEqualToString:@"/"]) return NO;
        [NSUserDefaults.standardUserDefaults setObject:NSUUID.UUID.UUIDString forKey:@"StudyHelperOpenSchedule"];
    }
    [NSNotificationCenter.defaultCenter postNotificationName:@"StudyHelperOpenSchedule" object:nil];
    return YES;
}
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<NSString *,id> *)options {
    return [self routeStudyHelperURL:url];
}

- (void)setNavRootVC:(id)viewController {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [UIColor colorWithRed:246.0/255 green:245.0/255 blue:239.0/255 alpha:1];

    UINavigationController *navi = [[UINavigationController alloc]initWithRootViewController:viewController];
    [self setNaviAppearance:navi];
    self.window.rootViewController = navi;
    [self.window makeKeyAndVisible];
}

- (void)setNaviAppearance:(UINavigationController *)navi {

    [navi setNavigationBarHidden:YES animated:NO];
}

@end
