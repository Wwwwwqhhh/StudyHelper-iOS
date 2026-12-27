#include <napi/native_api.h>
#include <hilog/log.h>
#include <sherpa-onnx/c-api/c-api.h>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>
#include <stdexcept>
#include <cmath>

namespace {

struct Model {
  const SherpaOnnxOnlineRecognizer *recognizer = nullptr;
  std::mutex mutex;
  ~Model() { if (recognizer) SherpaOnnxDestroyOnlineRecognizer(recognizer); }
};
struct Session {
  std::shared_ptr<Model> model;
  const SherpaOnnxOnlineStream *stream = nullptr;
  std::mutex mutex;
  ~Session() {
    if (stream) {
      std::lock_guard<std::mutex> lock(model->mutex);
      SherpaOnnxDestroyOnlineStream(stream);
    }
  }
};
std::mutex modelMutex;
std::shared_ptr<Model> cachedModel;
std::string cachedDirectory;

std::shared_ptr<Model> LoadModel(const std::string &directory) {

  std::lock_guard<std::mutex> lock(modelMutex);
  if (cachedModel && cachedDirectory == directory) {
    OH_LOG_Print(LOG_APP, LOG_INFO, 0, "StudyHelperSpeech", "Reused local speech model");
    return cachedModel;
  }
  OH_LOG_Print(LOG_APP, LOG_INFO, 0, "StudyHelperSpeech", "Loading local speech model");
  auto model = std::make_shared<Model>();
  std::string encoder = directory + "/encoder.int8.onnx";
  std::string decoder = directory + "/decoder.int8.onnx";
  std::string tokens = directory + "/tokens.txt";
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
  model->recognizer = SherpaOnnxCreateOnlineRecognizer(&config);
  if (!model->recognizer) throw std::runtime_error("Cannot load Paraformer");
  cachedModel = model;
  cachedDirectory = directory;
  return model;
}
std::mutex sessionsMutex;
std::map<std::string, std::shared_ptr<Session>> sessions;
uint64_t sequence = 0;
struct Work {

  napi_async_work work = nullptr;
  napi_deferred deferred = nullptr;
  int operation;
  std::string argument, result, error;
  std::vector<float> samples;
  bool final = false;
};
std::string String(napi_env env, napi_value value) {
  size_t size = 0;
  if (napi_get_value_string_utf8(env, value, nullptr, 0, &size) != napi_ok || size > 4096) throw std::runtime_error("Invalid string");
  std::vector<char> bytes(size + 1);
  napi_get_value_string_utf8(env, value, bytes.data(), bytes.size(), &size);
  return std::string(bytes.data(), size);
}
void Execute(napi_env, void *data) {
  auto &w = *static_cast<Work *>(data);
  try {
    if (w.operation == 0) {
      auto session = std::make_shared<Session>();
      session->model = LoadModel(w.argument);
      {
        std::lock_guard<std::mutex> lock(session->model->mutex);
        session->stream = SherpaOnnxCreateOnlineStream(session->model->recognizer);
      }
      if (!session->stream) throw std::runtime_error("Cannot create stream");
      std::lock_guard<std::mutex> lock(sessionsMutex);
      w.result = std::to_string(++sequence);
      sessions[w.result] = session;
    } else if (w.operation == 3) {
      LoadModel(w.argument);
    } else if (w.operation == 4) {

      std::lock_guard<std::mutex> lock(modelMutex);
      cachedModel.reset();
      cachedDirectory.clear();
      OH_LOG_Print(LOG_APP, LOG_INFO, 0, "StudyHelperSpeech", "Released local speech model cache");
    } else if (w.operation == 2) {
      std::lock_guard<std::mutex> lock(sessionsMutex);
      sessions.erase(w.argument);
    } else {
      std::shared_ptr<Session> session;
      {
        std::lock_guard<std::mutex> lock(sessionsMutex);
        auto found = sessions.find(w.argument);
        if (found == sessions.end()) throw std::runtime_error("Session closed");
        session = found->second;
      }
      std::lock_guard<std::mutex> lock(session->mutex);
      std::lock_guard<std::mutex> modelLock(session->model->mutex);
      if (!w.samples.empty()) SherpaOnnxOnlineStreamAcceptWaveform(session->stream, 16000, w.samples.data(), w.samples.size());
      if (w.final) {
        std::vector<float> silence(8000, 0);
        SherpaOnnxOnlineStreamAcceptWaveform(session->stream, 16000, silence.data(), silence.size());
        SherpaOnnxOnlineStreamInputFinished(session->stream);
      }
      while (SherpaOnnxIsOnlineStreamReady(session->model->recognizer, session->stream)) SherpaOnnxDecodeOnlineStream(session->model->recognizer, session->stream);
      const auto *result = SherpaOnnxGetOnlineStreamResult(session->model->recognizer, session->stream);
      if (!result) throw std::runtime_error("No result");
      w.result = result->text ? result->text : "";
      SherpaOnnxDestroyOnlineRecognizerResult(result);
    }
  } catch (...) { w.error = "Paraformer 本地引擎不可用，请检查模型文件后重试"; }
}
void Complete(napi_env env, napi_status status, void *data) {
  std::unique_ptr<Work> w(static_cast<Work *>(data));
  napi_value value;
  if (status != napi_ok && w->error.empty()) w->error = "本地识别已取消";
  if (w->error.empty()) {
    napi_create_string_utf8(env, w->result.c_str(), NAPI_AUTO_LENGTH, &value);
    napi_resolve_deferred(env, w->deferred, value);
  } else {
    napi_value message;
    napi_create_string_utf8(env, w->error.c_str(), NAPI_AUTO_LENGTH, &message);
    napi_create_error(env, nullptr, message, &value);
    napi_reject_deferred(env, w->deferred, value);
  }
  napi_delete_async_work(env, w->work);
}
napi_value Dispatch(napi_env env, napi_callback_info info, int operation) {
  size_t count = 3;
  napi_value args[3], promise, label;
  napi_get_cb_info(env, info, &count, args, nullptr, nullptr);
  auto w = std::make_unique<Work>();
  w->operation = operation;
  try {
    if (count < 1 || (operation == 1 && count != 3)) throw std::runtime_error("Invalid arguments");
    w->argument = String(env, args[0]);
    if (operation == 1) {
      void *bytes = nullptr; size_t length = 0;
      if (napi_get_arraybuffer_info(env, args[1], &bytes, &length) != napi_ok || length % 2 || length > 128000) throw std::runtime_error("Invalid PCM");
      auto pcm = static_cast<const uint8_t *>(bytes);
      w->samples.resize(length / 2);
      for (size_t i = 0; i < length / 2; ++i) w->samples[i] = static_cast<int16_t>(pcm[2 * i] | (pcm[2 * i + 1] << 8)) / 32768.0f;
      if (napi_get_value_bool(env, args[2], &w->final) != napi_ok) throw std::runtime_error("Invalid final flag");
    }
  } catch (...) { napi_throw_error(env, nullptr, "Invalid local speech arguments"); return nullptr; }
  napi_create_promise(env, &w->deferred, &promise);
  napi_create_string_utf8(env, "Paraformer", NAPI_AUTO_LENGTH, &label);
  if (napi_create_async_work(env, nullptr, label, Execute, Complete, w.get(), &w->work) != napi_ok || napi_queue_async_work(env, w->work) != napi_ok) {
    if (w->work) napi_delete_async_work(env, w->work);
    napi_throw_error(env, nullptr, "Cannot start local speech worker"); return nullptr;
  }
  w.release();
  return promise;
}
napi_value Open(napi_env env, napi_callback_info info) { return Dispatch(env, info, 0); }
napi_value Accept(napi_env env, napi_callback_info info) { return Dispatch(env, info, 1); }
napi_value Close(napi_env env, napi_callback_info info) { return Dispatch(env, info, 2); }
napi_value Prepare(napi_env env, napi_callback_info info) { return Dispatch(env, info, 3); }
napi_value Release(napi_env env, napi_callback_info info) { return Dispatch(env, info, 4); }
struct NarrationWork {
  napi_async_work work = nullptr;
  napi_deferred deferred = nullptr;
  std::string directory, text, path;
  double speed = 1;
  bool success = false;
};

std::mutex narrationMutex;
std::unique_ptr<const SherpaOnnxOfflineTts, decltype(&SherpaOnnxDestroyOfflineTts)>
    narrationModel(nullptr, SherpaOnnxDestroyOfflineTts);
std::string narrationDirectory;

void GenerateNarration(napi_env, void *data) {
  auto &job = *static_cast<NarrationWork *>(data);
  try {
    std::lock_guard<std::mutex> lock(narrationMutex);
    if (!narrationModel || narrationDirectory != job.directory) {
      const auto weights = job.directory + "/model.int8.onnx";
      const auto lexicon = job.directory + "/lexicon.txt";
      const auto tokens = job.directory + "/tokens.txt";
      SherpaOnnxOfflineTtsConfig config{};
      config.model.vits.model = weights.c_str();
      config.model.vits.lexicon = lexicon.c_str();
      config.model.vits.tokens = tokens.c_str();
      config.model.vits.noise_scale = 0.667f;
      config.model.vits.noise_scale_w = 0.8f;
      config.model.vits.length_scale = 1.0f;
      config.model.num_threads = 2;
      config.model.provider = "cpu";
      config.max_num_sentences = 1;
      config.silence_scale = 0.2f;
      narrationModel.reset(SherpaOnnxCreateOfflineTts(&config));
      if (!narrationModel) return;
      narrationDirectory = job.directory;
    }
    const std::unique_ptr<const SherpaOnnxGeneratedAudio, decltype(&SherpaOnnxDestroyOfflineTtsGeneratedAudio)>
        audio(SherpaOnnxOfflineTtsGenerate(narrationModel.get(), job.text.c_str(), 0, static_cast<float>(job.speed)),
              SherpaOnnxDestroyOfflineTtsGeneratedAudio);
    job.success = audio && audio->samples && audio->n > 0 &&
        SherpaOnnxWriteWave(audio->samples, audio->n, audio->sample_rate, job.path.c_str());
  } catch (...) {}
}

void CompleteNarration(napi_env env, napi_status status, void *data) {
  const std::unique_ptr<NarrationWork> job(static_cast<NarrationWork *>(data));
  napi_value value;
  if (status == napi_ok && job->success) {
    napi_get_undefined(env, &value);
    napi_resolve_deferred(env, job->deferred, value);
  } else {
    napi_value message;
    napi_create_string_utf8(env, "无法生成本地朗读音频，请检查模型文件", NAPI_AUTO_LENGTH, &message);
    napi_create_error(env, nullptr, message, &value);
    napi_reject_deferred(env, job->deferred, value);
  }
  napi_delete_async_work(env, job->work);
}

napi_value Synthesize(napi_env env, napi_callback_info info) {
  size_t argc = 4;
  napi_value args[4], promise, label;
  auto job = std::make_unique<NarrationWork>();
  try {
    if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc != 4)
      throw std::runtime_error("Invalid narration arguments");
    job->directory = String(env, args[0]);
    job->text = String(env, args[1]);
    job->path = String(env, args[2]);
    if (napi_get_value_double(env, args[3], &job->speed) != napi_ok ||
        !std::isfinite(job->speed) || job->speed < 0.5 || job->speed > 2 || job->text.empty()) {
      throw std::runtime_error("Invalid narration parameters");
    }
  } catch (...) { napi_throw_error(env, nullptr, "本地朗读参数无效"); return nullptr; }
  napi_create_promise(env, &job->deferred, &promise);
  napi_create_string_utf8(env, "LocalNarration", NAPI_AUTO_LENGTH, &label);
  if (napi_create_async_work(env, nullptr, label, GenerateNarration, CompleteNarration, job.get(), &job->work) != napi_ok ||
      napi_queue_async_work(env, job->work) != napi_ok) {
    if (job->work) napi_delete_async_work(env, job->work);
    napi_throw_error(env, nullptr, "无法启动本地朗读"); return nullptr;
  }
  job.release();
  return promise;
}

napi_value Init(napi_env env, napi_value exports) {
  napi_property_descriptor methods[] = {
    {"prepare", nullptr, Prepare, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"synthesize", nullptr, Synthesize, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"release", nullptr, Release, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"open", nullptr, Open, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"accept", nullptr, Accept, nullptr, nullptr, nullptr, napi_default, nullptr},
    {"close", nullptr, Close, nullptr, nullptr, nullptr, napi_default, nullptr}
  };
  napi_define_properties(env, exports, sizeof(methods) / sizeof(methods[0]), methods);
  return exports;
}
}
static napi_module module = {1, 0, nullptr, Init, "studyhelper_speech", nullptr, {0}};
extern "C" __attribute__((constructor)) void RegisterLocalSpeechModule() { napi_module_register(&module); }
