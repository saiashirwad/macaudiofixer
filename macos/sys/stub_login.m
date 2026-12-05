/* Launch-at-login management via ~/Library/LaunchAgents plist (non-ARC). */

#import <Foundation/Foundation.h>

#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static NSString *ma_agent_path(void) {
  return [NSHomeDirectory()
      stringByAppendingPathComponent:
          @"Library/LaunchAgents/app.macaudiofixer.plist"];
}

static NSString *ma_executable_path(void) {
  NSString *installed =
      @"/Applications/MacAudioFixer.app/Contents/MacOS/MacAudioFixer";
  if ([[NSFileManager defaultManager] isExecutableFileAtPath:installed]) {
    return installed;
  }
  NSString *mainExec = [[NSBundle mainBundle] executablePath];
  if (mainExec != nil && [mainExec length] > 0) {
    return mainExec;
  }
  return installed;
}

static void ma_run_launchctl(NSArray<NSString *> *args) {
  @autoreleasepool {
    NSTask *task = [[NSTask alloc] init];
    [task setExecutableURL:[NSURL fileURLWithPath:@"/bin/launchctl"]];
    [task setArguments:args];
    [task setStandardOutput:[NSPipe pipe]];
    [task setStandardError:[NSPipe pipe]];
    NSError *err = nil;
    if ([task launchAndReturnError:&err]) {
      [task waitUntilExit];
    }
    [task release];
  }
}

int32_t mbt_ma_login_is_enabled(void) {
  @autoreleasepool {
    return [[NSFileManager defaultManager] fileExistsAtPath:ma_agent_path()]
               ? 1
               : 0;
  }
}

int32_t mbt_ma_login_set_enabled(int32_t on) {
  @autoreleasepool {
    NSString *path = ma_agent_path();
    NSString *domain = [NSString stringWithFormat:@"gui/%u", getuid()];
    NSFileManager *fm = [NSFileManager defaultManager];

    if (!on) {
      ma_run_launchctl(@[ @"bootout", domain, path ]);
      [fm removeItemAtPath:path error:nil];
      return 1;
    }

    NSString *dir = [path stringByDeletingLastPathComponent];
    [fm createDirectoryAtPath:dir
        withIntermediateDirectories:YES
                         attributes:nil
                              error:nil];

    NSDictionary *plist = @{
      @"Label" : @"app.macaudiofixer",
      @"ProgramArguments" : @[ ma_executable_path() ],
      @"RunAtLoad" : @YES,
    };
    NSError *err = nil;
    NSData *data =
        [NSPropertyListSerialization dataWithPropertyList:plist
                                                   format:NSPropertyListXMLFormat_v1_0
                                                  options:0
                                                    error:&err];
    if (data == nil) return 0;
    if (![data writeToFile:path atomically:YES]) return 0;

    /* Register with launchd without spawning a duplicate immediately. */
    ma_run_launchctl(@[ @"enable", [NSString stringWithFormat:@"%@/app.macaudiofixer", domain] ]);
    return 1;
  }
}
