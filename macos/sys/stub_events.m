/* Thread-safe growable MPSC event queue and process utilities (non-ARC). */

#include "ma_bridge.h"

#ifndef MA_TEST_NO_APPKIT
#include <moonbit.h>
#import <Foundation/Foundation.h>
#endif

#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

#define MA_EVT_INIT_CAP 64

void ma_evt_queue_init(ma_evt_queue_t *q) {
  q->buf = NULL;
  q->cap = 0;
  q->head = 0;
  q->len = 0;
  pthread_mutex_init(&q->mu, NULL);
}

void ma_evt_queue_destroy(ma_evt_queue_t *q) {
  pthread_mutex_lock(&q->mu);
  if (q->buf != NULL) {
    for (size_t i = 0; i < q->len; i++) {
      size_t idx = (q->head + i) % q->cap;
      free(q->buf[idx].text);
    }
    free(q->buf);
    q->buf = NULL;
  }
  q->cap = 0;
  q->head = 0;
  q->len = 0;
  pthread_mutex_unlock(&q->mu);
  pthread_mutex_destroy(&q->mu);
}

static bool ma_evt_queue_grow_locked(ma_evt_queue_t *q) {
  size_t new_cap = q->cap == 0 ? MA_EVT_INIT_CAP : q->cap * 2;
  ma_evt_t *new_buf = (ma_evt_t *)calloc(new_cap, sizeof(ma_evt_t));
  if (new_buf == NULL) {
    return false;
  }
  for (size_t i = 0; i < q->len; i++) {
    new_buf[i] = q->buf[(q->head + i) % q->cap];
  }
  free(q->buf);
  q->buf = new_buf;
  q->cap = new_cap;
  q->head = 0;
  return true;
}

bool ma_evt_queue_push(ma_evt_queue_t *q, int32_t kind, int32_t arg1,
                       int32_t arg2, const char *text) {
  char *copy = NULL;
  if (text != NULL) {
    copy = strdup(text);
    if (copy == NULL) {
      return false;
    }
  }
  pthread_mutex_lock(&q->mu);
  if (q->len == q->cap) {
    if (!ma_evt_queue_grow_locked(q)) {
      pthread_mutex_unlock(&q->mu);
      free(copy);
      return false;
    }
  }
  size_t tail = (q->head + q->len) % q->cap;
  q->buf[tail].kind = kind;
  q->buf[tail].arg1 = arg1;
  q->buf[tail].arg2 = arg2;
  q->buf[tail].text = copy;
  q->len++;
  pthread_mutex_unlock(&q->mu);
  return true;
}

bool ma_evt_queue_pop(ma_evt_queue_t *q, ma_evt_t *out) {
  pthread_mutex_lock(&q->mu);
  if (q->len == 0) {
    pthread_mutex_unlock(&q->mu);
    return false;
  }
  *out = q->buf[q->head];
  q->buf[q->head].kind = MA_EVT_NONE;
  q->buf[q->head].arg1 = 0;
  q->buf[q->head].arg2 = 0;
  q->buf[q->head].text = NULL;
  q->head = (q->head + 1) % q->cap;
  q->len--;
  pthread_mutex_unlock(&q->mu);
  return true;
}

#ifndef MA_TEST_NO_APPKIT

static ma_evt_queue_t s_evt_queue = {
    .buf = NULL,
    .cap = 0,
    .head = 0,
    .len = 0,
    .mu = PTHREAD_MUTEX_INITIALIZER,
};
static _Atomic int32_t s_wake_pending = 0;
static ma_evt_t s_cur_evt = {0, 0, 0, NULL};

void ma_evt_push(int32_t kind, int32_t arg1, int32_t arg2, const char *text) {
  if (!ma_evt_queue_push(&s_evt_queue, kind, arg1, arg2, text)) {
    fprintf(stderr, "macaudiofixer: out of memory pushing event kind=%d\n", kind);
    return;
  }

  int32_t expected = 0;
  if (atomic_compare_exchange_strong(&s_wake_pending, &expected, 1)) {
    dispatch_async(dispatch_get_main_queue(), ^{
      @autoreleasepool {
        atomic_store(&s_wake_pending, 0);
        [[NSNotificationCenter defaultCenter]
            postNotificationName:@"MacAudioFixerBridgeEventsReady"
                          object:nil];
      }
    });
  }
}

int32_t mbt_ma_pop_event(void) {
  free(s_cur_evt.text);
  s_cur_evt.text = NULL;
  ma_evt_t next = {0, 0, 0, NULL};
  if (!ma_evt_queue_pop(&s_evt_queue, &next)) {
    s_cur_evt.kind = MA_EVT_NONE;
    s_cur_evt.arg1 = 0;
    s_cur_evt.arg2 = 0;
    return MA_EVT_NONE;
  }
  s_cur_evt = next;
  return s_cur_evt.kind;
}

int32_t mbt_ma_event_arg1(void) { return s_cur_evt.arg1; }
int32_t mbt_ma_event_arg2(void) { return s_cur_evt.arg2; }
void *mbt_ma_event_text(void) {
  return objc2_cstr_to_bytes(s_cur_evt.text ? s_cur_evt.text : "");
}

int64_t mbt_ma_now_ms(void) {
  struct timeval tv;
  gettimeofday(&tv, NULL);
  return (int64_t)tv.tv_sec * 1000LL + (int64_t)(tv.tv_usec / 1000);
}

void mbt_ma_exit(int32_t code) { exit(code); }
void mbt_ma_eprintln(const char *msg) {
  fprintf(stderr, "%s\n", msg ? msg : "");
}

#endif
