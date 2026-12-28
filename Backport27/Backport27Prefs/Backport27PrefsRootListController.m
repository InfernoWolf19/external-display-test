// Backport27PrefsRootListController.m - Settings pane for Backport27.
// Each switch directly creates or removes /var/jb/tmp/Backport27.off.<key> (inverted: switch ON = file absent),
// matching BP27Compat, BPGuard, Backport27PTR, Backport27AUD, Backport27BBD, Backport27AV, and Backport27UIK.

#import "Backport27PrefsRootListController.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <fcntl.h>
#include <notify.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *bp27prefs_switch_path(NSString *key) {
    if ([key isEqualToString:@"master"]) {
        return @"/var/jb/tmp/Backport27.off.all";
    }
    if ([key isEqualToString:@"debug"]) {
        return @"/var/jb/tmp/Backport27.debug";
    }
    return [NSString stringWithFormat:@"/var/jb/tmp/Backport27.off.%@", key];
}

static BOOL bp27prefs_file_exists(NSString *path) {
    struct stat st;
    return stat(path.fileSystemRepresentation, &st) == 0;
}

static void bp27prefs_set_file(NSString *path, BOOL shouldExist) {
    const char *p = path.fileSystemRepresentation;
    if (shouldExist) {
        mkdir("/var/jb/tmp", 0755);
        int fd = open(p, O_WRONLY | O_CREAT | O_CLOEXEC, 0644);
        if (fd >= 0) close(fd);
    } else {
        unlink(p);
    }
}

@implementation Backport27PrefsRootListController

- (NSArray *)specifiers {
    Ivar iv = class_getInstanceVariable([self class], "_specifiers");
    if (!iv) iv = class_getInstanceVariable(class_getSuperclass([self class]), "_specifiers");
    id existing = iv ? object_getIvar(self, iv) : nil;
    if (!existing) {
        NSArray *loaded = [self loadSpecifiersFromPlistName:@"Root" target:self];
        if (iv && loaded) object_setIvar(self, iv, loaded);
        return loaded;
    }
    return existing;
}

- (id)readPreferenceValue:(id)specifier {
    NSString *key = [specifier respondsToSelector:@selector(propertyForKey:)]
        ? ((id (*)(id, SEL, id))objc_msgSend)(specifier, @selector(propertyForKey:), @"key")
        : nil;
    if (!key.length) return @YES;
    NSString *path = bp27prefs_switch_path(key);
    if ([key isEqualToString:@"debug"]) {
        return @(bp27prefs_file_exists(path));
    }
    return @(!bp27prefs_file_exists(path));
}

- (void)setPreferenceValue:(id)value specifier:(id)specifier {
    NSString *key = [specifier respondsToSelector:@selector(propertyForKey:)]
        ? ((id (*)(id, SEL, id))objc_msgSend)(specifier, @selector(propertyForKey:), @"key")
        : nil;
    if (!key.length) return;
    BOOL on = [value boolValue];
    NSString *path = bp27prefs_switch_path(key);
    if ([key isEqualToString:@"debug"]) {
        bp27prefs_set_file(path, on);
    } else {
        bp27prefs_set_file(path, !on);
    }
}

- (void)respringTapped {
    notify_post("com.infernowolf19.backport27.respring");
}

- (void)viewLogTapped {
    NSString *log = [NSString stringWithContentsOfFile:@"/var/jb/tmp/Backport27.log" encoding:NSUTF8StringEncoding error:nil];
    if (!log.length) {
        log = @"(Backport27.log is empty or does not exist yet.)";
    } else if (log.length > 4000) {
        log = [@"…\n" stringByAppendingString:[log substringFromIndex:log.length - 4000]];
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Backport27.log"
                                                                message:log
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Copy" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        (void)a;
        [UIPasteboard generalPasteboard].string = log;
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
