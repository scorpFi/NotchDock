#ifndef CLEAR_ENGLISH_SPEECH_BRIDGE_H
#define CLEAR_ENGLISH_SPEECH_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "sherpa-v1.13.3.h"

typedef struct WordModel WordModel;
typedef struct {
    const float *samples;
    size_t count;
    void *handle;
} WordAudio;

WordModel *OpenWordModel(const char *path, int threads);
void CloseWordModel(WordModel *model);
bool RenderWord(WordModel *model, int64_t *tokens, size_t count, float *style, float speed, WordAudio *audio);
void ReleaseWordAudio(WordModel *model, WordAudio *audio);

#endif
