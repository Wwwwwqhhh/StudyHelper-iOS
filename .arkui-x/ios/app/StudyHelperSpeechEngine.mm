#import "StudyHelperSpeechEngine.h"
#include <sherpa-onnx/c-api/c-api.h>
#include <memory>
#include <map>
#include <string>
#include <vector>
#include <stdexcept>
#include <cmath>

namespace {
struct SpeechModel {
    const SherpaOnnxOnlineRecognizer *recognizer = nullptr;
    ~SpeechModel() { if (recognizer) SherpaOnnxDestroyOnlineRecognizer(recognizer); }
};
struct SpeechStream {
    std::shared_ptr<SpeechModel> model;
    const SherpaOnnxOnlineStream *stream = nullptr;
    ~SpeechStream() { if (stream) SherpaOnnxDestroyOnlineStream(stream); }
};
}

@implementation StudyHelperSpeechEngine {
    std::shared_ptr<SpeechModel> _model;
    std::string _directory;
    std::map<std::string, std::unique_ptr<SpeechStream>> _streams;
    uint64_t _sequence;
    std::shared_ptr<const SherpaOnnxOfflineTts> _narration;
    std::string _narrationDirectory;
}
- (std::shared_ptr<SpeechModel>)load:(NSString *)directory {
    NSString *root = [directory stringByResolvingSymlinksInPath];
    if (![root hasPrefix:[NSHomeDirectory().stringByResolvingSymlinksInPath stringByAppendingString:@"/"]])
        throw std::runtime_error("模型不在应用私有目录");
    const std::string path(root.UTF8String);
    if (_model && _directory == path) return _model;
    std::string encoder = path + "/encoder.int8.onnx";
    std::string decoder = path + "/decoder.int8.onnx";
    std::string tokens = path + "/tokens.txt";
    for (const auto &file : {encoder, decoder, tokens}) {
        if (![[NSFileManager defaultManager] fileExistsAtPath:@(file.c_str())])
            throw std::runtime_error("请先下载完整的 Paraformer 模型");
    }
    SherpaOnnxOnlineRecognizerConfig config{};
    config.feat_config.sample_rate = 16000;
    config.feat_config.feature_dim = 80;
    config.model_config.paraformer.encoder = encoder.c_str();
    config.model_config.paraformer.decoder = decoder.c_str();
    config.model_config.tokens = tokens.c_str();
    config.model_config.num_threads = 2;
    config.model_config.provider = "cpu";
    config.model_config.model_type = "paraformer";
    config.decoding_method = "greedy_search";
    config.enable_endpoint = 0;
    auto model = std::make_shared<SpeechModel>();
    model->recognizer = SherpaOnnxCreateOnlineRecognizer(&config);
    if (!model->recognizer) throw std::runtime_error("无法加载 Paraformer 模型，请重新下载后重试");
    _model = model; _directory = path;
    return model;
}
- (NSString *)synthesizeNarration:(NSDictionary *)args {
    NSString *directory = args[@"directory"];
    NSString *text = args[@"text"];
    NSString *output = args[@"path"];
    NSNumber *speed = args[@"speed"];
    if (![directory isKindOfClass:NSString.class] || ![text isKindOfClass:NSString.class] ||
        ![output isKindOfClass:NSString.class] || ![speed isKindOfClass:NSNumber.class] ||
        text.length == 0 || text.length > 500 || !std::isfinite(speed.doubleValue) ||
        speed.doubleValue < 0.5 || speed.doubleValue > 2) throw std::runtime_error("本地朗读参数无效");
    NSString *root = [NSHomeDirectory().stringByResolvingSymlinksInPath stringByAppendingString:@"/"];
    NSString *modelPath = directory.stringByStandardizingPath.stringByResolvingSymlinksInPath;
    NSString *wavPath = output.stringByStandardizingPath.stringByResolvingSymlinksInPath;
    if (![modelPath hasPrefix:root] || ![modelPath.lastPathComponent isEqualToString:@"melotts-zh-en-int8-429313d"] ||
        ![wavPath hasPrefix:root] ||
        [wavPath.lastPathComponent rangeOfString:@"^local-narration-[0-9-]+[.]wav$" options:NSRegularExpressionSearch].location == NSNotFound)
        throw std::runtime_error("本地朗读路径无效");

    const std::string dir(modelPath.UTF8String);
    if (!_narration || _narrationDirectory != dir) {
        const std::string model = dir + "/model.int8.onnx";
        const std::string lexicon = dir + "/lexicon.txt";
        const std::string tokens = dir + "/tokens.txt";
        for (const auto &file : {model, lexicon, tokens}) {
            if (![[NSFileManager defaultManager] fileExistsAtPath:@(file.c_str())])
                throw std::runtime_error("请先下载完整的本地朗读模型");
        }
        SherpaOnnxOfflineTtsConfig config{};
        config.model.vits.model = model.c_str();
        config.model.vits.lexicon = lexicon.c_str();
        config.model.vits.tokens = tokens.c_str();
        config.model.vits.noise_scale = 0.667f;
        config.model.vits.noise_scale_w = 0.8f;
        config.model.vits.length_scale = 1.0f;
        config.model.provider = "cpu";
        config.model.num_threads = 2;
        config.max_num_sentences = 1;
        config.silence_scale = 0.2f;
        const auto *engine = SherpaOnnxCreateOfflineTts(&config);
        if (!engine) throw std::runtime_error("无法加载本地朗读模型");
        _narration = std::shared_ptr<const SherpaOnnxOfflineTts>(engine, SherpaOnnxDestroyOfflineTts);
        _narrationDirectory = dir;
    }
    const std::unique_ptr<const SherpaOnnxGeneratedAudio, decltype(&SherpaOnnxDestroyOfflineTtsGeneratedAudio)>
        audio(SherpaOnnxOfflineTtsGenerate(_narration.get(), text.UTF8String, 0, speed.floatValue),
              SherpaOnnxDestroyOfflineTtsGeneratedAudio);
    if (!audio || !audio->samples || audio->n <= 0 ||
        !SherpaOnnxWriteWave(audio->samples, audio->n, audio->sample_rate, wavPath.fileSystemRepresentation))
        throw std::runtime_error("无法生成本地朗读音频");
    return wavPath;
}
- (id)perform:(NSString *)operation arguments:(NSDictionary *)args error:(NSError **)error {
    try {
        if ([operation isEqualToString:@"speechSynthesize"]) return [self synthesizeNarration:args];
        if ([operation isEqualToString:@"speechReleaseNarration"]) {
            _narration.reset(); _narrationDirectory.clear(); return @"";
        }
        if ([operation isEqualToString:@"speechPrepare"]) { [self load:args[@"directory"]]; return @""; }
        if ([operation isEqualToString:@"speechRelease"]) {

            _model.reset(); _directory.clear(); return @"";
        }
        if ([operation isEqualToString:@"speechOpen"]) {
            auto stream = std::make_unique<SpeechStream>();
            stream->model = [self load:args[@"directory"]];
            stream->stream = SherpaOnnxCreateOnlineStream(stream->model->recognizer);
            if (!stream->stream) throw std::runtime_error("无法创建识别会话");
            const auto handle = std::to_string(++_sequence);
            _streams[handle] = std::move(stream);
            return @(handle.c_str());
        }
        NSString *handle = args[@"handle"];
        if (![handle isKindOfClass:NSString.class]) throw std::runtime_error("识别会话编号无效");
        const std::string key(handle.UTF8String);
        if ([operation isEqualToString:@"speechClose"]) { _streams.erase(key); return @""; }
        if (![operation isEqualToString:@"speechAccept"]) throw std::runtime_error("未知语音操作");
        auto found = _streams.find(key);
        if (found == _streams.end()) throw std::runtime_error("识别会话已关闭");
        auto &session = *found->second;
        NSData *pcm = [[NSData alloc] initWithBase64EncodedString:args[@"pcm"] options:0];
        if (!pcm || pcm.length % 2 || pcm.length > 128000) throw std::runtime_error("音频数据无效");
        std::vector<float> samples(pcm.length / 2);
        const uint8_t *bytes = (const uint8_t *)pcm.bytes;
        for (size_t i = 0; i < samples.size(); ++i) {
            int16_t value = static_cast<int16_t>(bytes[2*i] | (bytes[2*i+1] << 8));
            samples[i] = value / 32768.0f;
        }
        if (!samples.empty()) SherpaOnnxOnlineStreamAcceptWaveform(session.stream, 16000, samples.data(), samples.size());
        if ([args[@"final"] boolValue]) {
            std::vector<float> silence(8000, 0);
            SherpaOnnxOnlineStreamAcceptWaveform(session.stream, 16000, silence.data(), silence.size());
            SherpaOnnxOnlineStreamInputFinished(session.stream);
        }
        while (SherpaOnnxIsOnlineStreamReady(session.model->recognizer, session.stream))
            SherpaOnnxDecodeOnlineStream(session.model->recognizer, session.stream);
        const auto *result = SherpaOnnxGetOnlineStreamResult(session.model->recognizer, session.stream);
        if (!result) throw std::runtime_error("识别结果不可用");
        NSString *text = result->text ? [NSString stringWithUTF8String:result->text] : @"";
        SherpaOnnxDestroyOnlineRecognizerResult(result);
        return text ?: @"";
    } catch (const std::exception &exception) {
        if (error) *error = [NSError errorWithDomain:@"StudyHelperSpeech" code:1
            userInfo:@{NSLocalizedDescriptionKey:@(exception.what())}];
        return nil;
    }
}
@end
