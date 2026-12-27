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

#import "EntryEntryAbilityViewController.h"
#import "StudyHelperIOSBridge.h"

@interface EntryEntryAbilityViewController ()
@property(nonatomic, strong) StudyHelperIOSBridge *studyHelperBridge;
@property(nonatomic) BOOL studyKeyboardDocked;
@end

@implementation EntryEntryAbilityViewController
- (instancetype)initWithInstanceName:(NSString *)instanceName {
    self = [super initWithInstanceName:instanceName];
    if (self) {

    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.studyHelperBridge = [[StudyHelperIOSBridge alloc] initBridgePlugin:@"StudyHelperIOS"
        bridgeManager:[self getBridgeManager]];
    self.studyHelperBridge.presenter = self;

    self.edgesForExtendedLayout = UIRectEdgeNone;
    self.extendedLayoutIncludesOpaqueBars = YES;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(studyKeyboardChanged:) name:UIKeyboardWillChangeFrameNotification object:nil];
    [center addObserver:self selector:@selector(studyKeyboardChanged:) name:UIKeyboardWillHideNotification object:nil];
    UIScreenEdgePanGestureRecognizer *back = [[UIScreenEdgePanGestureRecognizer alloc]
        initWithTarget:self action:@selector(studyBackGesture:)];
    back.edges = UIRectEdgeLeft;
    [self.view addGestureRecognizer:back];
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self.studyHelperBridge emit:@"pageTopInset" value:@(self.view.safeAreaInsets.top).stringValue];
}

- (void)studyKeyboardChanged:(NSNotification *)note {

    UIWindow *window = self.viewIfLoaded.window;
    if (!window) return;
    CGRect frame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect keyboard = [self.view convertRect:frame fromCoordinateSpace:window.screen.coordinateSpace];
    CGRect overlap = CGRectIntersection(self.view.bounds, keyboard);
    BOOL docked = ![note.name isEqualToString:UIKeyboardWillHideNotification] &&
        !CGRectIsEmpty(overlap) && CGRectGetMaxY(overlap) >= CGRectGetMaxY(self.view.bounds) - 1 &&
        CGRectGetWidth(overlap) >= CGRectGetWidth(self.view.bounds) * 0.9 &&
        CGRectGetHeight(overlap) > self.view.safeAreaInsets.bottom;
    self.studyKeyboardDocked = docked;
    [self.studyHelperBridge emit:@"pageKeyboard" value:docked ? @"shown" : @"hidden"];
}

- (void)studyBackGesture:(UIScreenEdgePanGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateEnded || self.presentedViewController ||
        [gesture translationInView:self.view].x < 60) return;
    if (self.studyKeyboardDocked && [self.view endEditing:NO]) return;
    [self.studyHelperBridge emit:@"pageBack" value:@""];
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIKeyboardWillChangeFrameNotification object:nil];
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIKeyboardWillHideNotification object:nil];
    [self.studyHelperBridge dispose];
}
@end
