//
//  XHSConfigStore.h
//  小红书液态玻璃开关存储引擎。
//
//  小红书的开关不在 UserDefaults，而是「配置中心」的服务端配置：
//    <容器>/Documents/XYStorageCoreRoot/Infra/storage.infra.configCenter/
//        Files/storage.infra.configCenter.representation   ← JSON 快照，启动时读取
//        KVPairs/specialCharacter/<hash>                   ← MMKV 原始数据 + .crc
//
//  本引擎改写 representation（JSON），并在写入后给文件加 UF_IMMUTABLE，
//  防止小红书启动后用服务端下发的配置把它覆盖回去。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 一次写操作的结果。
@interface XHSWriteResult : NSObject
@property (nonatomic, assign) BOOL ok;
@property (nonatomic, copy) NSString *message;
@property (nonatomic, copy) NSArray<NSString *> *changedPaths;
+ (instancetype)ok:(NSString *)message paths:(NSArray<NSString *> *)paths;
+ (instancetype)fail:(NSString *)message;
@end

/// 一个配置快照文件的概况。
@interface XHSConfigFile : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) NSInteger keyCount;        // JSON 里总条目
@property (nonatomic, assign) NSInteger glassOnCount;    // 34 个开关里已开的数量
@property (nonatomic, assign) BOOL locked;               // 是否已加 UF_IMMUTABLE
@end

@interface XHSConfigStore : NSObject

/// App 自己的备份根目录（不是小红书的容器）。
+ (NSString *)backupRoot;

/// 内置的 34 个液态玻璃开关（key -> @YES）。
+ (NSDictionary<NSString *, NSNumber *> *)profileBooleans NS_SWIFT_NAME(profileBooleans());
+ (NSArray<NSString *> *)profileKeys NS_SWIFT_NAME(profileKeys());

/// 扫描目录里的 *.representation 快照。
+ (NSArray<XHSConfigFile *> *)filesInDirectory:(NSString *)dir NS_SWIFT_NAME(files(in:));

/// 读 JSON。
+ (NSDictionary<NSString *, id> *_Nullable)loadConfig:(NSString *)path error:(NSError **)error;

/// 某个开关是否开启。
+ (BOOL)isOn:(NSString *)key inConfig:(NSDictionary *)config;

/// 34 个开关里开启的数量。
+ (NSInteger)glassOnCountInConfig:(NSDictionary *)config;

/// 合并写入：原 JSON 基础上覆盖 34 个键，备份原文件，写回，按需加锁。
+ (XHSWriteResult *)applyBooleans:(NSDictionary<NSString *, NSNumber *> *)booleans
                           toPath:(NSString *)path
                           locked:(BOOL)locked;

/// 关闭：把 34 个键全部写 false（保留键，避免再次被服务端覆盖成 true）。
+ (XHSWriteResult *)disableAllInPath:(NSString *)path locked:(BOOL)locked NS_SWIFT_NAME(disableAll(inPath:locked:));

/// 是否有该文件的备份。
+ (BOOL)hasBackupForPath:(NSString *)path NS_SWIFT_NAME(hasBackup(forPath:));

/// 用最近一次备份还原。
+ (XHSWriteResult *)restoreBackupForPath:(NSString *)path NS_SWIFT_NAME(restoreBackup(forPath:));

/// 诊断文本：文件状态、键数量、锁、进程。
+ (NSString *)diagnosticsForDirectory:(NSString *)dir NS_SWIFT_NAME(diagnostics(forDirectory:));

/// 小红书进程是否在运行。
+ (BOOL)processRunning NS_SWIFT_NAME(isRunning());

@end

NS_ASSUME_NONNULL_END
