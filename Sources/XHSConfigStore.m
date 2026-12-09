//
//  XHSConfigStore.m
//

#import "XHSConfigStore.h"
#import "XHSSandbox.h"

#include <sys/stat.h>
#include <sys/sysctl.h>
#include <dirent.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>

static NSString *const kRepresentationSuffix = @".representation";
static const NSUInteger kMaxBackups = 10;

/// 沙盒扩展只保证 open/read/write 可用，NSFileManager 枚举会失败，所以统一走 POSIX。
static NSData *XHSReadData(NSString *path) {
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return nil;
    NSMutableData *out = [NSMutableData data];
    uint8_t buffer[65536];
    ssize_t n = 0;
    while ((n = read(fd, buffer, sizeof(buffer))) > 0) {
        [out appendBytes:buffer length:(NSUInteger)n];
    }
    close(fd);
    return n < 0 ? nil : out;
}

static BOOL XHSWriteData(NSData *data, NSString *path) {
    int fd = open(path.fileSystemRepresentation, O_WRONLY | O_TRUNC | O_CREAT | O_CLOEXEC, 0700);
    if (fd < 0) return NO;
    const uint8_t *cursor = data.bytes;
    NSUInteger remaining = data.length;
    BOOL ok = YES;
    while (remaining) {
        ssize_t w = write(fd, cursor, remaining);
        if (w <= 0) { ok = NO; break; }
        cursor += w;
        remaining -= (NSUInteger)w;
    }
    if (ok) fsync(fd);
    close(fd);
    return ok;
}

@implementation XHSWriteResult
+ (instancetype)ok:(NSString *)message paths:(NSArray<NSString *> *)paths {
    XHSWriteResult *r = [XHSWriteResult new];
    r.ok = YES; r.message = message; r.changedPaths = paths ?: @[];
    return r;
}
+ (instancetype)fail:(NSString *)message {
    XHSWriteResult *r = [XHSWriteResult new];
    r.ok = NO; r.message = message; r.changedPaths = @[];
    return r;
}
@end

@implementation XHSConfigFile
@end

/// 34 个液态玻璃开关（来自对小红书 9.58 的逆向，configCenter 配置项）。
static NSDictionary<NSString *, NSNumber *> *XHSProfile(void) {
    static NSDictionary *profile;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        profile = @{
            @"ios_liquid_glass_enable": @YES,
            @"ios_applet_liquid_glass_adapter": @YES,
            @"ios_base_vc_liquid_glass_adapter_enable": @YES,
            @"ios_bcim_duo_glass_enable": @YES,
            @"ios_board_profile_liquid_glass_adapter_0730": @YES,
            @"ios_cmt_feedback_panel_duo_liquid_glass_enable": @YES,
            @"ios_comment_at_vc_adapt_liquid_glass": @YES,
            @"ios_con_profile_private_notes_liquid_glass_adapter": @YES,
            @"ios_dots_liquid_glass_enabled": @YES,
            @"ios_follow_requests_adapt_liquid_glass": @YES,
            @"ios_hybrid_liquid_glass_adapt_enable": @YES,
            @"ios_im_duo_glass_viewport_reentrancy_fix": @YES,
            @"ios_im_duo_input_glass_enable": @YES,
            @"ios_interact_follow_adapt_liquid_glass": @YES,
            @"ios_like_and_collect_adapt_liquid_glass": @YES,
            @"ios_live_enable_liquid_glass_opt": @YES,
            @"ios_live_liquid_glass_adapt_enable": @YES,
            @"ios_live_push_bottom_glass_duo": @YES,
            @"ios_live_vod_slide_liquid_glass_opt": @YES,
            @"ios_message_box_comment_adapt_liquid_glass": @YES,
            @"ios_message_center_disable_liquid_glass": @NO,
            @"ios_note_duo_layout_v2_enable": @YES,
            @"ios_note_duo_toolbar_background_layout_fix_enable": @YES,
            @"ios_note_duo_toolbar_share_capsule_enable": @YES,
            @"ios_note_liquid_glass_adapter_enable": @YES,
            @"ios_relation_following_batch_manage_adapt_liquid_glass": @YES,
            @"ios_relation_vc_adapt_liquid_glass": @YES,
            @"ios_social_liquid_glass_disable_glass_navbar_button": @NO,
            @"ios_social_liquid_glass_fix_create_group_uiswitch_size": @YES,
            @"ios_social_liquid_glass_fix_transparent_keyboard": @YES,
            @"ios_tabbar_adapt_liquid_glass": @YES,
            @"ios_vf_duo_glass_background_style_enable": @YES,
            @"ios_vf_duo_glass_cancel_exit_fix_enable": @YES,
            @"ios_xyqrcode_adapt_liquid_glass": @YES,
        };
    });
    return profile;
}

@implementation XHSConfigStore

+ (NSDictionary<NSString *, NSNumber *> *)profileBooleans { return XHSProfile(); }

+ (NSArray<NSString *> *)profileKeys {
    return [XHSProfile().allKeys sortedArrayUsingSelector:@selector(compare:)];
}

+ (NSString *)backupRoot {
    NSString *docs = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
    NSString *root = [docs stringByAppendingPathComponent:@"Backups"];
    [NSFileManager.defaultManager createDirectoryAtPath:root
                           withIntermediateDirectories:YES attributes:nil error:nil];
    return root;
}

#pragma mark - 锁

static BOOL XHSFileLocked(NSString *path) {
    struct stat info;
    if (lstat(path.fileSystemRepresentation, &info) != 0) return NO;
    return (info.st_flags & UF_IMMUTABLE) != 0;
}

static BOOL XHSSetLock(NSString *path, BOOL locked) {
    struct stat info;
    if (lstat(path.fileSystemRepresentation, &info) != 0) return NO;
    u_int32_t flags = locked ? (info.st_flags | UF_IMMUTABLE) : (info.st_flags & ~UF_IMMUTABLE);
    if (flags == info.st_flags) return YES;
    return chflags(path.fileSystemRepresentation, flags) == 0;
}

#pragma mark - 读

+ (NSDictionary<NSString *, id> *)loadConfig:(NSString *)path error:(NSError **)error {
    NSData *data = XHSReadData(path);
    if (!data.length) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
    return [obj isKindOfClass:NSDictionary.class] ? obj : nil;
}

+ (BOOL)isOn:(NSString *)key inConfig:(NSDictionary *)config {
    id value = config[key];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

+ (NSInteger)glassOnCountInConfig:(NSDictionary *)config {
    NSInteger n = 0;
    for (NSString *key in XHSProfile()) {
        if ([self isOn:key inConfig:config]) n++;
    }
    return n;
}

+ (NSArray<XHSConfigFile *> *)filesInDirectory:(NSString *)dir {
    NSMutableArray<NSString *> *names = [NSMutableArray array];

    // 沙盒扩展下 readdir 可能被拦，但 open 可用；文件名是固定的，直接探测。
    NSArray<NSString *> *known = @[
        @"storage.infra.configCenter.representation",
        @"storage.infra.experiment.representation",
        @"XYStoragePrivateData.representation",
    ];
    for (NSString *candidate in known) {
        NSString *probe = [dir stringByAppendingPathComponent:candidate];
        int fd = open(probe.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
        if (fd >= 0) {
            close(fd);
            [names addObject:candidate];
        }
    }

    // 兜底：能枚举就枚举。
    if (names.count == 0) {
        DIR *dp = opendir(dir.fileSystemRepresentation);
        if (dp) {
            struct dirent *entry = NULL;
            while ((entry = readdir(dp)) != NULL) {
                if (entry->d_name[0] == '.') continue;
                NSString *name = [NSString stringWithUTF8String:entry->d_name];
                if ([name hasSuffix:kRepresentationSuffix]) [names addObject:name];
            }
            closedir(dp);
        }
    }

    NSMutableArray<XHSConfigFile *> *files = [NSMutableArray array];
    for (NSString *name in names) {
        NSString *path = [dir stringByAppendingPathComponent:name];
        XHSConfigFile *f = [XHSConfigFile new];
        f.path = path;
        f.name = name;
        f.locked = XHSFileLocked(path);
        NSDictionary *cfg = [self loadConfig:path error:nil];
        f.keyCount = cfg.count;
        f.glassOnCount = cfg ? [self glassOnCountInConfig:cfg] : 0;
        [files addObject:f];
    }

    [files sortUsingComparator:^NSComparisonResult(XHSConfigFile *a, XHSConfigFile *b) {
        return [a.name compare:b.name];
    }];
    return files;
}

#pragma mark - 备份

static NSString *XHSBackupForPath(NSString *path) {
    NSString *root = [XHSConfigStore backupRoot];
    NSArray<NSString *> *items = [NSFileManager.defaultManager contentsOfDirectoryAtPath:root error:nil];
    NSArray *sorted = [items sortedArrayUsingSelector:@selector(compare:)];
    for (NSString *name in sorted.reverseObjectEnumerator) {
        NSString *candidate = [[root stringByAppendingPathComponent:name]
                               stringByAppendingPathComponent:path.lastPathComponent];
        if ([NSFileManager.defaultManager fileExistsAtPath:candidate]) return candidate;
    }
    return nil;
}

+ (BOOL)hasBackupForPath:(NSString *)path {
    return XHSBackupForPath(path) != nil;
}

static NSString *XHSWriteBackup(NSData *data, NSString *fileName) {
    NSDateFormatter *fmt = [NSDateFormatter new];
    fmt.dateFormat = @"yyyyMMdd-HHmmss";
    NSString *folder = [[XHSConfigStore backupRoot]
                        stringByAppendingPathComponent:[fmt stringFromDate:NSDate.date]];
    [NSFileManager.defaultManager createDirectoryAtPath:folder
                           withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *target = [folder stringByAppendingPathComponent:fileName];
    if (![data writeToFile:target atomically:YES]) return nil;

    NSArray *all = [[NSFileManager.defaultManager contentsOfDirectoryAtPath:[XHSConfigStore backupRoot]
                                                                      error:nil]
                    sortedArrayUsingSelector:@selector(compare:)];
    for (NSUInteger i = 0; i + kMaxBackups < all.count; i++) {
        [NSFileManager.defaultManager removeItemAtPath:
            [[XHSConfigStore backupRoot] stringByAppendingPathComponent:all[i]] error:nil];
    }
    return target;
}

#pragma mark - 写

+ (XHSWriteResult *)applyBooleans:(NSDictionary<NSString *, NSNumber *> *)booleans
                           toPath:(NSString *)path
                           locked:(BOOL)locked {
    if (!path.length) return [XHSWriteResult fail:@"路径为空"];
    if (![NSFileManager.defaultManager fileExistsAtPath:path]) {
        return [XHSWriteResult fail:@"配置文件不存在"];
    }

    NSError *error = nil;
    NSData *original = XHSReadData(path);
    if (!original.length) return [XHSWriteResult fail:@"读取失败（沙盒权限不足）"];

    NSString *text = [[NSString alloc] initWithData:original encoding:NSUTF8StringEncoding];
    if (!text.length) return [XHSWriteResult fail:@"不是 UTF-8 文本"];

    NSMutableString *result = [text mutableCopy];
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    NSUInteger replaced = 0;

    // 先替换已经存在的键，避免重复插入。
    for (NSString *key in booleans) {
        BOOL on = [booleans[key] boolValue];
        NSString *escaped = [NSRegularExpression escapedPatternForString:key];
        NSString *pattern = [NSString stringWithFormat:@"\"%@\"\\s*:\\s*(true|false)", escaped];
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                           options:0 error:nil];
        NSString *replacement = [NSString stringWithFormat:@"\"%@\":%@", key, on ? @"true" : @"false"];
        NSRange range = [re rangeOfFirstMatchInString:result
                                              options:0
                                                range:NSMakeRange(0, result.length)];
        if (range.location != NSNotFound) {
            [result replaceCharactersInRange:range withString:replacement];
            replaced++;
        } else {
            [missing addObject:key];
        }
    }

    // 不存在的键追加到末尾的 } 之前。
    if (missing.count) {
        NSRange brace = [result rangeOfString:@"}" options:NSBackwardsSearch];
        if (brace.location == NSNotFound) return [XHSWriteResult fail:@"JSON 结构异常（找不到结尾）"];
        NSMutableString *addition = [NSMutableString string];
        for (NSString *key in missing) {
            [addition appendFormat:@",\"%@\":%@", key,
             [booleans[key] boolValue] ? @"true" : @"false"];
        }
        [result insertString:addition atIndex:brace.location];
    }

    // 写前校验：必须仍是合法 JSON。
    NSData *output = [result dataUsingEncoding:NSUTF8StringEncoding];
    id check = [NSJSONSerialization JSONObjectWithData:output options:0 error:&error];
    if (![check isKindOfClass:NSDictionary.class]) {
        return [XHSWriteResult fail:
                [NSString stringWithFormat:@"改完不是合法 JSON（%@），已中止",
                 error.localizedDescription ?: @"未知"]];
    }

    if (!XHSWriteBackup(original, path.lastPathComponent)) {
        return [XHSWriteResult fail:@"备份失败，已中止"];
    }

    BOOL wasLocked = XHSFileLocked(path);
    if (wasLocked) XHSSetLock(path, NO);

    BOOL ok = XHSWriteData(output, path);
    if (!ok) {
        XHSSetLock(path, wasLocked);
        return [XHSWriteResult fail:@"写入失败（小红书可能正在运行）"];
    }

    if (locked) XHSSetLock(path, YES);

    return [XHSWriteResult ok:
            [NSString stringWithFormat:@"替换 %lu，新增 %lu，%@",
             (unsigned long)replaced, (unsigned long)missing.count,
             locked ? @"已加锁" : @"未加锁"]
                          paths:@[path]];
}

+ (XHSWriteResult *)disableAllInPath:(NSString *)path locked:(BOOL)locked {
    NSMutableDictionary *off = [NSMutableDictionary dictionary];
    for (NSString *key in XHSProfile()) off[key] = @NO;
    return [self applyBooleans:off toPath:path locked:locked];
}

+ (XHSWriteResult *)restoreBackupForPath:(NSString *)path {
    NSString *backup = XHSBackupForPath(path);
    if (!backup) return [XHSWriteResult fail:@"没有可用的备份"];

    NSData *data = [NSData dataWithContentsOfFile:backup options:0 error:nil];
    if (!data.length) return [XHSWriteResult fail:@"备份读取失败"];

    BOOL wasLocked = XHSFileLocked(path);
    if (wasLocked) XHSSetLock(path, NO);

    if (!XHSWriteData(data, path)) {
        if (wasLocked) XHSSetLock(path, YES);
        return [XHSWriteResult fail:@"还原失败"];
    }
    return [XHSWriteResult ok:[NSString stringWithFormat:@"已从 %@ 还原", backup.lastPathComponent]
                        paths:@[path]];
}

#pragma mark - 诊断

+ (BOOL)processRunning {
    pid_t pids[4096]; int count = 0;
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
    size_t size = sizeof(pids);
    if (sysctl(mib, 4, pids, &size, NULL, 0) != 0) return NO;
    count = (int)(size / sizeof(pid_t));
    for (int i = 0; i < count; i++) {
        char name[256] = {0};
        int mib2[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, pids[i]};
        struct kinfo_proc info; size_t sz = sizeof(info);
        if (sysctl(mib2, 4, &info, &sz, NULL, 0) != 0) continue;
        strncpy(name, info.kp_proc.p_comm, sizeof(name) - 1);
        if (strcmp(name, "discover") == 0) return YES;
    }
    return NO;
}

+ (NSString *)diagnosticsForDirectory:(NSString *)dir {
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"配置目录：%@\n", dir.length ? dir : @"(未定位)"];
    [out appendFormat:@"小红书进程：%@\n", [self processRunning] ? @"运行中（写入会被覆盖，请先退出）" : @"未运行"];
    [out appendFormat:@"\n内置开关：%lu 个\n", (unsigned long)XHSProfile().count];
    [out appendString:@"\n"];

    NSArray<XHSConfigFile *> *files = [self filesInDirectory:dir];
    if (!files.count) {
        [out appendString:@"目录里没有 .representation 快照\n"];
        return out;
    }
    for (XHSConfigFile *f in files) {
        [out appendFormat:@"• %@\n", f.name];
        [out appendFormat:@"  条目 %ld，玻璃开关已开 %ld/%lu\n",
         (long)f.keyCount, (long)f.glassOnCount, (unsigned long)XHSProfile().count];
        [out appendFormat:@"  锁定：%@\n", f.locked ? @"已加 UF_IMMUTABLE" : @"未锁"];
        [out appendFormat:@"  备份：%@\n", [self hasBackupForPath:f.path] ? @"有" : @"无"];
    }
    return out;
}

@end
