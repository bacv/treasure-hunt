#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "c-api.h"

static double now(void) {
  struct timespec t;
  timespec_get(&t, TIME_UTC);
  return t.tv_sec + t.tv_nsec / 1e9;
}

static char *join(const char *folder, const char *file) {
  size_t size = strlen(folder) + strlen(file) + 2;
  char *out = malloc(size);
  snprintf(out, size, "%s/%s", folder, file);
  return out;
}

static int letters(const char *text, int32_t *out, int most) {
  const unsigned char *p = (const unsigned char *)text;
  int n = 0;
  while (*p && n < most) {
    int more = *p < 0x80 ? 0 : *p < 0xe0 ? 1 : *p < 0xf0 ? 2 : 3;
    int32_t one = more == 0 ? *p : *p & (0x3f >> more);
    p++;
    while (more-- > 0 && (*p & 0xc0) == 0x80) {
      one = one << 6 | (*p++ & 0x3f);
    }
    out[n++] = one;
  }
  return n;
}

int main(int count, char **words) {
  if (count < 3) {
    fprintf(stderr, "usage: mouth <model folder> <threads>\n");
    return 2;
  }
  if (!getenv("MOUTH_DEBUG") && !freopen("/dev/null", "w", stderr)) {
    return 1;
  }
  SherpaOnnxOfflineTtsConfig config;
  memset(&config, 0, sizeof config);
  config.model.kokoro.model = join(words[1], "model.int8.onnx");
  config.model.kokoro.voices = join(words[1], "voices.bin");
  config.model.kokoro.tokens = join(words[1], "tokens.txt");
  config.model.kokoro.length_scale = 1.0f;
  config.model.num_threads = atoi(words[2]);
  config.model.debug = getenv("MOUTH_DEBUG") != NULL;
  config.model.provider = "cpu";
  config.max_num_sentences = 1;
  config.silence_scale = 0.2f;
  const SherpaOnnxOfflineTts *tts = SherpaOnnxCreateOfflineTts(&config);
  if (!tts) {
    puts("broken");
    return 1;
  }
  puts("ready");
  fflush(stdout);
  static char line[8192];
  while (fgets(line, sizeof line, stdin)) {
    line[strcspn(line, "\r\n")] = 0;
    char *number = strtok(line, "\t");
    char *voice = strtok(NULL, "\t");
    char *path = strtok(NULL, "\t");
    char *text = strtok(NULL, "\t");
    if (!number || !voice || !path || !text) {
      continue;
    }
    double begun = now();
    SherpaOnnxGenerationConfig how;
    memset(&how, 0, sizeof how);
    how.sid = atoi(voice);
    static int32_t sounds[512];
    int32_t length = letters(text, sounds, 512);
    how.phoneme_codepoints = sounds;
    how.phoneme_codepoints_lens = &length;
    how.phoneme_codepoints_num_sentences = 1;
    how.speed = 1.0f;
    how.silence_scale = 0.2f;
    const SherpaOnnxGeneratedAudio *sound = SherpaOnnxOfflineTtsGenerateWithConfig(tts, "", &how, NULL, NULL);
    int fine = sound && sound->n > 0 && SherpaOnnxWriteWave(sound->samples, sound->n, sound->sample_rate, path);
    printf("%s %s %.3f %.3f\n", fine ? "made" : "failed", number, now() - begun, fine ? (double)sound->n / sound->sample_rate : 0.0);
    fflush(stdout);
    if (sound) {
      SherpaOnnxDestroyOfflineTtsGeneratedAudio(sound);
    }
  }
  SherpaOnnxDestroyOfflineTts(tts);
  return 0;
}
