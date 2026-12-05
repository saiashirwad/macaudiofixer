/* CoreAudio device enumeration, default switching, and listeners (non-ARC). */

#include "ma_bridge.h"

#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
  uint32_t id;
  int32_t transport;
  char *uid;
  char *name;
} ma_audio_item_t;

static ma_audio_item_t *s_snap_items = NULL;
static int32_t s_snap_count = 0;
static bool s_listeners_installed = false;

static void ma_snap_clear(void) {
  if (s_snap_items != NULL) {
    for (int32_t i = 0; i < s_snap_count; i++) {
      free(s_snap_items[i].uid);
      free(s_snap_items[i].name);
    }
    free(s_snap_items);
    s_snap_items = NULL;
  }
  s_snap_count = 0;
}

static AudioObjectPropertyAddress ma_addr(AudioObjectPropertySelector selector,
                                          AudioObjectPropertyScope scope) {
  AudioObjectPropertyAddress addr = {
      .mSelector = selector,
      .mScope = scope,
      .mElement = kAudioObjectPropertyElementMain,
  };
  return addr;
}

static AudioObjectPropertyScope ma_kind_scope(int32_t kind) {
  return kind == 0 ? kAudioObjectPropertyScopeInput
                   : kAudioObjectPropertyScopeOutput;
}

static AudioObjectPropertySelector ma_kind_default_selector(int32_t kind) {
  return kind == 0 ? kAudioHardwarePropertyDefaultInputDevice
                   : kAudioHardwarePropertyDefaultOutputDevice;
}

static char *ma_copy_cfstring(CFStringRef cf) {
  if (cf == NULL) return NULL;
  CFIndex len = CFStringGetLength(cf);
  CFIndex max_size =
      CFStringGetMaximumSizeForEncoding(len, kCFStringEncodingUTF8) + 1;
  char *buf = (char *)malloc((size_t)max_size);
  if (buf == NULL) return NULL;
  if (!CFStringGetCString(cf, buf, max_size, kCFStringEncodingUTF8)) {
    free(buf);
    return NULL;
  }
  return buf;
}

static char *ma_string_prop(AudioDeviceID id,
                            AudioObjectPropertySelector selector) {
  AudioObjectPropertyAddress addr =
      ma_addr(selector, kAudioObjectPropertyScopeGlobal);
  CFStringRef cf = NULL;
  UInt32 size = (UInt32)sizeof(CFStringRef);
  OSStatus st = AudioObjectGetPropertyData(id, &addr, 0, NULL, &size, &cf);
  if (st != noErr || cf == NULL) return NULL;
  char *out = ma_copy_cfstring(cf);
  CFRelease(cf);
  return out;
}

static int32_t ma_channel_count(AudioDeviceID id, int32_t kind) {
  AudioObjectPropertyAddress addr =
      ma_addr(kAudioDevicePropertyStreamConfiguration, ma_kind_scope(kind));
  UInt32 size = 0;
  if (AudioObjectGetPropertyDataSize(id, &addr, 0, NULL, &size) != noErr ||
      size == 0) {
    return 0;
  }
  AudioBufferList *list = (AudioBufferList *)malloc(size);
  if (list == NULL) return 0;
  int32_t channels = 0;
  if (AudioObjectGetPropertyData(id, &addr, 0, NULL, &size, list) == noErr) {
    for (UInt32 i = 0; i < list->mNumberBuffers; i++) {
      channels += (int32_t)list->mBuffers[i].mNumberChannels;
    }
  }
  free(list);
  return channels;
}

static bool ma_can_be_default(AudioDeviceID id, int32_t kind) {
  AudioObjectPropertyAddress addr =
      ma_addr(kAudioDevicePropertyDeviceCanBeDefaultDevice, ma_kind_scope(kind));
  UInt32 val = 0;
  UInt32 size = (UInt32)sizeof(UInt32);
  OSStatus st = AudioObjectGetPropertyData(id, &addr, 0, NULL, &size, &val);
  return st == noErr && val != 0;
}

static int32_t ma_transport_kind(AudioDeviceID id) {
  AudioObjectPropertyAddress addr =
      ma_addr(kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal);
  UInt32 transport = 0;
  UInt32 size = (UInt32)sizeof(UInt32);
  if (AudioObjectGetPropertyData(id, &addr, 0, NULL, &size, &transport) !=
      noErr) {
    return 0;
  }
  switch (transport) {
    case kAudioDeviceTransportTypeBuiltIn:
      return 1;
    case kAudioDeviceTransportTypeBluetooth:
    case kAudioDeviceTransportTypeBluetoothLE:
      return 2;
    case kAudioDeviceTransportTypeUSB:
      return 3;
    case kAudioDeviceTransportTypeDisplayPort:
    case kAudioDeviceTransportTypeHDMI:
    case kAudioDeviceTransportTypeThunderbolt:
      return 4;
    case kAudioDeviceTransportTypeVirtual:
    case kAudioDeviceTransportTypeAggregate:
    case kAudioDeviceTransportTypeAutoAggregate:
      return 5;
    default:
      return 0;
  }
}

int32_t mbt_ma_bridge_check(void) {
  AudioObjectPropertyAddress addr =
      ma_addr(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal);
  UInt32 size = 0;
  OSStatus st = AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &addr,
                                               0, NULL, &size);
  return st == noErr ? 1 : 0;
}

void mbt_ma_audio_install(void) {
  if (s_listeners_installed) return;
  s_listeners_installed = true;

  AudioObjectPropertyAddress dev_addr =
      ma_addr(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal);
  AudioObjectAddPropertyListenerBlock(
      kAudioObjectSystemObject, &dev_addr, dispatch_get_main_queue(),
      ^(UInt32 inNumberAddresses,
        const AudioObjectPropertyAddress *inAddresses) {
        (void)inNumberAddresses;
        (void)inAddresses;
        ma_evt_push(MA_EVT_AUDIO_DEVICES, 0, 0, NULL);
      });

  AudioObjectPropertyAddress in_addr =
      ma_addr(kAudioHardwarePropertyDefaultInputDevice,
              kAudioObjectPropertyScopeGlobal);
  AudioObjectAddPropertyListenerBlock(
      kAudioObjectSystemObject, &in_addr, dispatch_get_main_queue(),
      ^(UInt32 inNumberAddresses,
        const AudioObjectPropertyAddress *inAddresses) {
        (void)inNumberAddresses;
        (void)inAddresses;
        ma_evt_push(MA_EVT_DEFAULT_INPUT, 0, 0, NULL);
      });

  AudioObjectPropertyAddress out_addr =
      ma_addr(kAudioHardwarePropertyDefaultOutputDevice,
              kAudioObjectPropertyScopeGlobal);
  AudioObjectAddPropertyListenerBlock(
      kAudioObjectSystemObject, &out_addr, dispatch_get_main_queue(),
      ^(UInt32 inNumberAddresses,
        const AudioObjectPropertyAddress *inAddresses) {
        (void)inNumberAddresses;
        (void)inAddresses;
        ma_evt_push(MA_EVT_DEFAULT_OUTPUT, 0, 0, NULL);
      });
}

int32_t mbt_ma_audio_snapshot(int32_t kind) {
  ma_snap_clear();

  AudioObjectPropertyAddress addr =
      ma_addr(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal);
  UInt32 size = 0;
  if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &addr, 0, NULL,
                                     &size) != noErr ||
      size == 0) {
    return 0;
  }
  UInt32 total = size / (UInt32)sizeof(AudioDeviceID);
  AudioDeviceID *ids = (AudioDeviceID *)calloc(total, sizeof(AudioDeviceID));
  if (ids == NULL) return 0;

  if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, NULL,
                                 &size, ids) != noErr) {
    free(ids);
    return 0;
  }

  s_snap_items = (ma_audio_item_t *)calloc(total, sizeof(ma_audio_item_t));
  if (s_snap_items == NULL) {
    free(ids);
    return 0;
  }

  int32_t count = 0;
  for (UInt32 i = 0; i < total; i++) {
    AudioDeviceID id = ids[i];
    if (ma_channel_count(id, kind) <= 0 || !ma_can_be_default(id, kind)) {
      continue;
    }
    char *uid = ma_string_prop(id, kAudioDevicePropertyDeviceUID);
    char *name = ma_string_prop(id, kAudioObjectPropertyName);
    if (uid == NULL || name == NULL) {
      free(uid);
      free(name);
      continue;
    }
    s_snap_items[count].id = (uint32_t)id;
    s_snap_items[count].transport = ma_transport_kind(id);
    s_snap_items[count].uid = uid;
    s_snap_items[count].name = name;
    count++;
  }

  free(ids);
  s_snap_count = count;
  return count;
}

uint32_t mbt_ma_audio_item_id(int32_t idx) {
  if (idx < 0 || idx >= s_snap_count) return 0;
  return s_snap_items[idx].id;
}

int32_t mbt_ma_audio_item_transport(int32_t idx) {
  if (idx < 0 || idx >= s_snap_count) return 0;
  return s_snap_items[idx].transport;
}

void *mbt_ma_audio_item_uid(int32_t idx) {
  if (idx < 0 || idx >= s_snap_count || s_snap_items[idx].uid == NULL) {
    return objc2_cstr_to_bytes("");
  }
  return objc2_cstr_to_bytes(s_snap_items[idx].uid);
}

void *mbt_ma_audio_item_name(int32_t idx) {
  if (idx < 0 || idx >= s_snap_count || s_snap_items[idx].name == NULL) {
    return objc2_cstr_to_bytes("");
  }
  return objc2_cstr_to_bytes(s_snap_items[idx].name);
}

uint32_t mbt_ma_audio_default_device(int32_t kind) {
  AudioObjectPropertyAddress addr =
      ma_addr(ma_kind_default_selector(kind), kAudioObjectPropertyScopeGlobal);
  AudioDeviceID dev_id = 0;
  UInt32 size = (UInt32)sizeof(AudioDeviceID);
  if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, NULL,
                                 &size, &dev_id) != noErr) {
    return 0;
  }
  return (uint32_t)dev_id;
}

int32_t mbt_ma_audio_set_default_device(int32_t kind, uint32_t dev_id) {
  AudioObjectPropertyAddress addr =
      ma_addr(ma_kind_default_selector(kind), kAudioObjectPropertyScopeGlobal);
  AudioDeviceID id = (AudioDeviceID)dev_id;
  OSStatus st = AudioObjectSetPropertyData(kAudioObjectSystemObject, &addr, 0,
                                           NULL, (UInt32)sizeof(AudioDeviceID),
                                           &id);
  if (st != noErr) {
    fprintf(stderr, "macaudiofixer: failed to set default %s device (%d)\n",
            kind == 0 ? "input" : "output", (int)st);
    return 0;
  }
  return 1;
}
