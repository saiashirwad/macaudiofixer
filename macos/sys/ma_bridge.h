#ifndef MACAUDIOFIXER_BRIDGE_H
#define MACAUDIOFIXER_BRIDGE_H

#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum {
  MA_EVT_NONE = 0,
  MA_EVT_AUDIO_DEVICES = 1,
  MA_EVT_DEFAULT_INPUT = 2,
  MA_EVT_DEFAULT_OUTPUT = 3,
  MA_EVT_TRAY_CLICK = 4,
  MA_EVT_TRAY_OPTION_CLICK = 5,
  MA_EVT_TRAY_PAUSE = 6,
  MA_EVT_TRAY_LOGIN = 7,
  MA_EVT_TRAY_QUIT = 8,
};

typedef struct {
  int32_t kind;
  int32_t arg1;
  int32_t arg2;
  char *text;
} ma_evt_t;

typedef struct {
  ma_evt_t *buf;
  size_t cap;
  size_t head;
  size_t len;
  pthread_mutex_t mu;
} ma_evt_queue_t;

void ma_evt_queue_init(ma_evt_queue_t *q);
void ma_evt_queue_destroy(ma_evt_queue_t *q);
bool ma_evt_queue_push(ma_evt_queue_t *q, int32_t kind, int32_t arg1,
                       int32_t arg2, const char *text);
bool ma_evt_queue_pop(ma_evt_queue_t *q, ma_evt_t *out);

void ma_evt_push(int32_t kind, int32_t arg1, int32_t arg2, const char *text);

extern void *objc2_cstr_to_bytes(const char *utf8);

#endif
