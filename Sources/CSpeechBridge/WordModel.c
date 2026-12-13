#include <stdlib.h>
#include "SpeechBridge.h"
#include "onnxruntime_c_api.h"

struct WordModel {
    const OrtApi *api;
    OrtEnv *environment;
    OrtSession *session;
    OrtMemoryInfo *memory;
};

static bool succeeded(const OrtApi *api, OrtStatus *status) {
    if (!status) return true;
    api->ReleaseStatus(status);
    return false;
}

WordModel *OpenWordModel(const char *path, int threads) {
    const OrtApi *api = OrtGetApiBase()->GetApi(ORT_API_VERSION);
    if (!api) return NULL;
    WordModel *model = calloc(1, sizeof(*model));
    if (!model) return NULL;
    model->api = api;

    OrtSessionOptions *options = NULL;
    const bool opened =
        succeeded(api, api->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "clear-english-words", &model->environment)) &&
        succeeded(api, api->CreateSessionOptions(&options)) &&
        succeeded(api, api->SetIntraOpNumThreads(options, threads)) &&
        succeeded(api, api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &model->memory)) &&
        succeeded(api, api->CreateSession(model->environment, path, options, &model->session));
    if (options) api->ReleaseSessionOptions(options);
    if (opened) return model;
    CloseWordModel(model);
    return NULL;
}

void CloseWordModel(WordModel *model) {
    const OrtApi *api = model->api;
    if (model->session) api->ReleaseSession(model->session);
    if (model->memory) api->ReleaseMemoryInfo(model->memory);
    if (model->environment) api->ReleaseEnv(model->environment);
    free(model);
}

bool RenderWord(WordModel *model, int64_t *tokens, size_t count, float *style, float speed, WordAudio *audio) {
    const OrtApi *api = model->api;
    const int64_t tokenShape[] = {1, (int64_t)count};
    const int64_t styleShape[] = {1, 256};
    const int64_t speedShape[] = {1};
    OrtValue *inputs[3] = {NULL};
    OrtValue *output = NULL;
    OrtTensorTypeAndShapeInfo *shape = NULL;
    const char *names[] = {"tokens", "style", "speed"};
    const char *audioName = "audio";
    void *samples = NULL;

    const bool rendered =
        succeeded(api, api->CreateTensorWithDataAsOrtValue(model->memory, tokens, count * sizeof(*tokens),
                    tokenShape, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &inputs[0])) &&
        succeeded(api, api->CreateTensorWithDataAsOrtValue(model->memory, style, sizeof(float) * 256,
                    styleShape, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &inputs[1])) &&
        succeeded(api, api->CreateTensorWithDataAsOrtValue(model->memory, &speed, sizeof(speed),
                    speedShape, 1, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &inputs[2])) &&
        succeeded(api, api->Run(model->session, NULL, names, (const OrtValue *const *)inputs, 3,
                    &audioName, 1, &output)) &&
        succeeded(api, api->GetTensorTypeAndShape(output, &shape)) &&
        succeeded(api, api->GetTensorShapeElementCount(shape, &audio->count)) &&
        succeeded(api, api->GetTensorMutableData(output, &samples));

    if (shape) api->ReleaseTensorTypeAndShapeInfo(shape);
    for (size_t index = 0; index < 3; ++index) {
        if (inputs[index]) api->ReleaseValue(inputs[index]);
    }
    if (!rendered) {
        if (output) api->ReleaseValue(output);
        return false;
    }

    audio->samples = samples;
    audio->handle = output;
    return true;
}

void ReleaseWordAudio(WordModel *model, WordAudio *audio) {
    model->api->ReleaseValue(audio->handle);
}
