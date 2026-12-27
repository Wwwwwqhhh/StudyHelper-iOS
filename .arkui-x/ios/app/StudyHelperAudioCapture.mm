#import "StudyHelperAudioCapture.h"
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#include <cmath>
#include <atomic>
#include <memory>
#include <map>
#include <mutex>
#include <string>

namespace {
NSArray<NSString *> *InputRouteIdentifiers(AVAudioSessionRouteDescription *route) {
    NSMutableArray<NSString *> *identifiers = [NSMutableArray array];
    for (AVAudioSessionPortDescription *port in route.inputs) {
        [identifiers addObject:[NSString stringWithFormat:@"%@:%@", port.portType ?: @"", port.UID ?: @""]];
    }
    return [identifiers sortedArrayUsingSelector:@selector(compare:)];
}
struct CaptureDelivery {
    std::atomic<size_t> pending{0};
    std::atomic<bool> failed{false};
    std::mutex mutex;
    bool closed = false;
    uint64_t sequence = 0;
    size_t retainedBytes = 0;

    struct Frame { std::string pcm; size_t bytes; };
    std::map<uint64_t, Frame> frames;
};
}

@implementation StudyHelperAudioCapture {
    AVAudioEngine *_engine;
    AVAudioConverter *_converter;
    NSString *_token;
    id _interruptionObserver;
    id _configurationObserver;
    id _routeObserver;
    id _backgroundObserver;
    BOOL _tapInstalled;
    std::shared_ptr<CaptureDelivery> _delivery;
}
- (BOOL)start:(NSString *)token error:(NSError **)error {
    @try { return [self startEngine:token error:error]; }
    @catch (NSException *exception) {

        [self stop:nil];
        if (error) *error = [NSError errorWithDomain:@"StudyHelperAudio" code:2
            userInfo:@{NSLocalizedDescriptionKey:@"无法启动麦克风，请检查音频设备、权限或占用情况"}];
        return NO;
    }
}
- (BOOL)startEngine:(NSString *)token error:(NSError **)error {
    [self stop:nil];
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (![session setCategory:AVAudioSessionCategoryPlayAndRecord mode:AVAudioSessionModeMeasurement
        options:AVAudioSessionCategoryOptionDefaultToSpeaker | AVAudioSessionCategoryOptionAllowBluetooth error:error]) return NO;
    if (![session setActive:YES error:error]) return NO;
    _engine = [[AVAudioEngine alloc] init];
    AVAudioInputNode *input = _engine.inputNode;
    AVAudioFormat *source = [input outputFormatForBus:0];
    AVAudioFormat *hardware = [input inputFormatForBus:0];
    AVAudioFormat *target = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16
        sampleRate:16000 channels:1 interleaved:YES];
    if (hardware.sampleRate > 0 && hardware.channelCount > 0 && source.sampleRate > 0 && source.channelCount > 0)
        _converter = [[AVAudioConverter alloc] initFromFormat:source toFormat:target];
    if (!_converter) {
        [self stop:nil];
        if (error) *error = [NSError errorWithDomain:@"StudyHelperAudio" code:1
            userInfo:@{NSLocalizedDescriptionKey:@"麦克风没有可用的音频输入"}];
        return NO;
    }
    _token = token;
    __weak typeof(self) weakSelf = self;
    AVAudioConverter *converter = _converter;
    const auto delivery = std::make_shared<CaptureDelivery>();
    _delivery = delivery;
    [input installTapOnBus:0 bufferSize:1024 format:source block:^(AVAudioPCMBuffer *buffer, AVAudioTime *time) {
        @autoreleasepool {

        AVAudioFrameCount capacity = (AVAudioFrameCount)ceil(buffer.frameLength * 16000.0 / source.sampleRate) + 64;
        AVAudioPCMBuffer *output = [[AVAudioPCMBuffer alloc] initWithPCMFormat:target frameCapacity:capacity];
        __block BOOL supplied = NO;
        NSError *conversionError;
        AVAudioConverterOutputStatus status = [converter convertToBuffer:output error:&conversionError
            withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount count, AVAudioConverterInputStatus *inputStatus) {
                if (supplied) { *inputStatus = AVAudioConverterInputStatus_NoDataNow; return nil; }
                supplied = YES; *inputStatus = AVAudioConverterInputStatus_HaveData; return buffer;
            }];
        typeof(self) owner = weakSelf;
        if (!owner) return;
        if (status == AVAudioConverterOutputStatus_Error) {
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf fail:token message:@"音频转换中断，后续内容可能缺失"]; });
            return;
        }
        if (output.frameLength) {
            const size_t count = output.frameLength * sizeof(int16_t);
            if (delivery->pending.fetch_add(count) + count > 64000) {
                delivery->pending.fetch_sub(count);
                if (!delivery->failed.exchange(true)) dispatch_async(dispatch_get_main_queue(), ^{
                    [weakSelf fail:token message:@"音频传递积压，后续内容可能缺失，请缩短录音后重试"];
                });
                return;
            }
            NSData *data = [NSData dataWithBytes:output.int16ChannelData[0] length:count];
            NSString *encoded = [data base64EncodedStringWithOptions:0];
            uint64_t sequence;
            {
                std::lock_guard<std::mutex> lock(delivery->mutex);
                if (delivery->closed) { delivery->pending.fetch_sub(count); return; }
                sequence = ++delivery->sequence;
                delivery->frames[sequence] = {std::string(encoded.UTF8String), count};
                delivery->retainedBytes += count;
                while (delivery->retainedBytes > 64000) {
                    delivery->retainedBytes -= delivery->frames.begin()->second.bytes;
                    delivery->frames.erase(delivery->frames.begin());
                }
            }
            NSData *message = [NSJSONSerialization dataWithJSONObject:@{@"sequence":@(sequence), @"pcm":encoded} options:0 error:nil];
            NSString *payload = [[NSString alloc] initWithData:message encoding:NSUTF8StringEncoding];
            dispatch_async(dispatch_get_main_queue(), ^{
                delivery->pending.fetch_sub(count);
                typeof(self) current = weakSelf;
                if (current && [current->_token isEqualToString:token] && current.onPCM) current.onPCM(token, payload);
            });
        }
        }
    }];
    _tapInstalled = YES;
    _interruptionObserver = [NSNotificationCenter.defaultCenter addObserverForName:AVAudioSessionInterruptionNotification
        object:session queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
            if ([notification.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] == AVAudioSessionInterruptionTypeBegan)
                [weakSelf fail:token message:@"录音被系统中断，后续内容可能缺失"];
        }];
    _configurationObserver = [NSNotificationCenter.defaultCenter addObserverForName:AVAudioEngineConfigurationChangeNotification
        object:_engine queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
            typeof(self) current = weakSelf;
            if (!current || ![current->_token isEqualToString:token]) return;
            AVAudioFormat *format = [current->_engine.inputNode outputFormatForBus:0];
            if (current->_engine.isRunning && format.sampleRate == source.sampleRate && format.channelCount == source.channelCount) return;
            [current fail:token message:@"录音引擎或音频格式已变化，请重新录音"];
        }];
    NSArray<NSString *> *inputIdentifiers = InputRouteIdentifiers(session.currentRoute);
    _routeObserver = [NSNotificationCenter.defaultCenter addObserverForName:AVAudioSessionRouteChangeNotification
        object:session queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {


            if (![inputIdentifiers isEqualToArray:InputRouteIdentifiers(session.currentRoute)])
                [weakSelf fail:token message:@"麦克风输入已切换，请确认输入设备后重新录音"];
        }];

    _backgroundObserver = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
            [weakSelf fail:token message:@"应用已进入后台，录音已中断"];
        }];
    [_engine prepare];
    if (![_engine startAndReturnError:error]) { [self stop:nil]; return NO; }
    return YES;
}
- (void)fail:(NSString *)token message:(NSString *)message {
    if (![_token isEqualToString:token]) return;
    if (self.onFailure) self.onFailure(token, message);
    [self stop:token];
}
- (void)stop:(NSString *)token {
    if (token && ![_token isEqualToString:token]) return;
    _token = nil;
    if (_delivery) {
        std::lock_guard<std::mutex> lock(_delivery->mutex);
        _delivery->closed = true;
    }
    if (_interruptionObserver) [NSNotificationCenter.defaultCenter removeObserver:_interruptionObserver];
    if (_configurationObserver) [NSNotificationCenter.defaultCenter removeObserver:_configurationObserver];
    if (_routeObserver) [NSNotificationCenter.defaultCenter removeObserver:_routeObserver];
    if (_backgroundObserver) [NSNotificationCenter.defaultCenter removeObserver:_backgroundObserver];
    _interruptionObserver = nil; _configurationObserver = nil; _backgroundObserver = nil; _routeObserver = nil;
    if (_engine) { if (_tapInstalled) [_engine.inputNode removeTapOnBus:0]; [_engine stop]; }
    _tapInstalled = NO;
    _engine = nil; _converter = nil;
    _delivery.reset();
    [AVAudioSession.sharedInstance setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
}
- (NSArray<NSDictionary *> *)finish:(NSString *)token afterSequence:(uint64_t)sequence error:(NSError **)error {
    if (![_token isEqualToString:token]) return @[];
    const auto delivery = _delivery;
    [self stop:token];
    if (!delivery) return @[];
    std::lock_guard<std::mutex> lock(delivery->mutex);
    if (sequence > delivery->sequence || (!delivery->frames.empty() && sequence < delivery->frames.begin()->first - 1)) {
        if (error) *error = [NSError errorWithDomain:@"StudyHelperAudio" code:3
            userInfo:@{NSLocalizedDescriptionKey:@"录音尾部音频未完整送达，请使用已识别文字或重新录音"}];
        return nil;
    }
    NSMutableArray<NSDictionary *> *frames = [NSMutableArray array];
    for (const auto &frame : delivery->frames) if (frame.first > sequence) {
        [frames addObject:@{@"sequence":@(frame.first), @"pcm":@(frame.second.pcm.c_str())}];
    }
    return frames;
}
- (void)dealloc { [self stop:nil]; }
@end
