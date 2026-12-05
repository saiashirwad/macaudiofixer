/* Native NSStatusItem with SF Symbol, anchor rect, and right-click menu (non-ARC). */

#include "ma_bridge.h"

#import <AppKit/AppKit.h>

static NSStatusItem *s_status_item = nil;
static id s_status_target = nil;
static int32_t s_mode = 0; /* 0 = Auto, 1 = Holding, 2 = Paused */
static int32_t s_login_enabled = 0;

@interface MAStatusTarget : NSObject
- (void)onButtonClick:(id)sender;
- (void)onMenuPause:(id)sender;
- (void)onMenuLogin:(id)sender;
- (void)onMenuQuit:(id)sender;
@end

@implementation MAStatusTarget

- (void)onButtonClick:(id)sender {
  (void)sender;
  NSEvent *ev = [NSApp currentEvent];
  if (ev != nil) {
    BOOL isRight = (ev.type == NSEventTypeRightMouseUp) ||
                   ((ev.modifierFlags & NSEventModifierFlagControl) != 0);
    if (isRight) {
      NSMenu *menu = [[NSMenu alloc] initWithTitle:@"MacAudioFixer"];
      NSMenuItem *pauseItem = [[NSMenuItem alloc]
          initWithTitle:(s_mode == 2 ? @"Resume Auto-Priority"
                                     : @"Pause Auto-Priority")
                 action:@selector(onMenuPause:)
          keyEquivalent:@""];
      [pauseItem setTarget:self];
      [menu addItem:pauseItem];
      [pauseItem release];

      NSMenuItem *loginItem = [[NSMenuItem alloc]
          initWithTitle:@"Launch at Login"
                 action:@selector(onMenuLogin:)
          keyEquivalent:@""];
      [loginItem setTarget:self];
      [loginItem setState:(s_login_enabled ? NSControlStateValueOn
                                           : NSControlStateValueOff)];
      [menu addItem:loginItem];
      [loginItem release];

      [menu addItem:[NSMenuItem separatorItem]];

      NSMenuItem *quitItem = [[NSMenuItem alloc]
          initWithTitle:@"Quit MacAudioFixer"
                 action:@selector(onMenuQuit:)
          keyEquivalent:@"q"];
      [quitItem setTarget:self];
      [menu addItem:quitItem];
      [quitItem release];

      [s_status_item setMenu:menu];
      [[s_status_item button] performClick:nil];
      [s_status_item setMenu:nil];
      [menu release];
      return;
    }

    if ((ev.modifierFlags & NSEventModifierFlagOption) != 0) {
      ma_evt_push(MA_EVT_TRAY_OPTION_CLICK, 0, 0, NULL);
      return;
    }
  }
  ma_evt_push(MA_EVT_TRAY_CLICK, 0, 0, NULL);
}

- (void)onMenuPause:(id)sender {
  (void)sender;
  ma_evt_push(MA_EVT_TRAY_PAUSE, 0, 0, NULL);
}

- (void)onMenuLogin:(id)sender {
  (void)sender;
  ma_evt_push(MA_EVT_TRAY_LOGIN, 0, 0, NULL);
}

- (void)onMenuQuit:(id)sender {
  (void)sender;
  ma_evt_push(MA_EVT_TRAY_QUIT, 0, 0, NULL);
}

@end

static void ma_apply_status_icon(int32_t mode) {
  NSStatusBarButton *btn = [s_status_item button];
  if (btn == nil) return;
  NSString *symbol = @"mic.fill";
  if (mode == 2) {
    symbol = @"mic.slash";
  } else if (mode == 1) {
    symbol = @"mic.circle.fill";
  }
  NSImage *img =
      [NSImage imageWithSystemSymbolName:symbol
                accessibilityDescription:@"MacAudioFixer"];
  if (img != nil) {
    [img setTemplate:YES];
    [btn setImage:img];
    [btn setTitle:@""];
  } else {
    [btn setTitle:(mode == 2 ? @"⊘" : @"🎙")];
  }
  [btn setAppearsDisabled:(mode == 2)];
}

void mbt_ma_status_install(void) {
  if (s_status_item != nil) return;
  s_status_target = [[MAStatusTarget alloc] init];
  s_status_item = [[[NSStatusBar systemStatusBar]
      statusItemWithLength:NSVariableStatusItemLength] retain];
  NSStatusBarButton *btn = [s_status_item button];
  if (btn != nil) {
    [btn setTarget:s_status_target];
    [btn setAction:@selector(onButtonClick:)];
    [btn sendActionOn:(NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp)];
  }
  ma_apply_status_icon(0);
}

void mbt_ma_status_set_state(int32_t mode, int32_t login_enabled,
                             const char *tooltip) {
  s_mode = mode;
  s_login_enabled = login_enabled;
  if (s_status_item == nil) return;
  ma_apply_status_icon(mode);
  NSStatusBarButton *btn = [s_status_item button];
  if (btn != nil && tooltip != NULL) {
    [btn setToolTip:[NSString stringWithUTF8String:tooltip]];
  }
}

int32_t mbt_ma_status_anchor_rect(double *out_xywh) {
  if (out_xywh == NULL || s_status_item == nil) return 0;
  NSStatusBarButton *btn = [s_status_item button];
  if (btn == nil || [btn window] == nil) return 0;
  NSRect win_frame = [[btn window] frame];
  out_xywh[0] = (double)win_frame.origin.x;
  out_xywh[1] = (double)win_frame.origin.y;
  out_xywh[2] = (double)win_frame.size.width;
  out_xywh[3] = (double)win_frame.size.height;
  return 1;
}
