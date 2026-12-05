#include "ma_bridge.h"

#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
  ma_evt_queue_t *q;
  int id;
  int count;
} producer_arg_t;

static void *producer_main(void *raw) {
  producer_arg_t *arg = (producer_arg_t *)raw;
  char buf[64];
  for (int i = 0; i < arg->count; i++) {
    snprintf(buf, sizeof(buf), "t%d-%d", arg->id, i);
    bool ok = ma_evt_queue_push(arg->q, MA_EVT_AUDIO_DEVICES, arg->id, i, buf);
    assert(ok);
  }
  return NULL;
}

int main(void) {
  ma_evt_queue_t q;
  ma_evt_queue_init(&q);

  const int nthreads = 4;
  const int per_thread = 500;
  pthread_t threads[4];
  producer_arg_t args[4];
  for (int i = 0; i < nthreads; i++) {
    args[i].q = &q;
    args[i].id = i;
    args[i].count = per_thread;
    assert(pthread_create(&threads[i], NULL, producer_main, &args[i]) == 0);
  }
  for (int i = 0; i < nthreads; i++) {
    assert(pthread_join(threads[i], NULL) == 0);
  }

  int popped = 0;
  ma_evt_t ev;
  while (ma_evt_queue_pop(&q, &ev)) {
    assert(ev.kind == MA_EVT_AUDIO_DEVICES);
    assert(ev.text != NULL);
    free(ev.text);
    popped++;
  }
  assert(popped == nthreads * per_thread);

  ma_evt_queue_destroy(&q);
  printf("asan_test ok (%d events)\n", popped);
  return 0;
}
