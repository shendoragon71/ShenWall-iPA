#import "Hotd0gShim.h"
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <xpc/xpc.h>
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>
#import <stdlib.h>

extern int64_t sandbox_extension_consume(const char *token);
extern int sandbox_extension_release(int64_t handle);

typedef void *(*KAMUICreateQuery)(void);
typedef void (*KAMUISetU64)(void *, uint64_t);
typedef void (*KAMUISetObject)(void *, xpc_object_t);
typedef void *(*KAMUIGetResult)(void *);
typedef char *(*KAMUICopyToken)(void *);
typedef const char *(*KAMUIGetPath)(void *);
typedef void (*KAMUIFreeQuery)(void *);
typedef xpc_object_t (*KAMUIStringCreate)(const char *);
typedef void (*KAMUIXPCRelease)(xpc_object_t);

static NSRecursiveLock *KamuiLock(void) {
    static NSRecursiveLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSRecursiveLock new]; });
    return lock;
}

static NSString *KamuiGroupContainer(void) {
    void *security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW | RTLD_LOCAL);
    typedef CFTypeRef (*CreateTask)(CFAllocatorRef);
    typedef CFTypeRef (*CopyEntitlement)(CFTypeRef, CFStringRef, CFErrorRef *);
    CreateTask createTask = (CreateTask)dlsym(security ?: RTLD_DEFAULT, "SecTaskCreateFromSelf");
    CopyEntitlement copyEntitlement = (CopyEntitlement)dlsym(security ?: RTLD_DEFAULT, "SecTaskCopyValueForEntitlement");
    if (!createTask || !copyEntitlement) return nil;

    CFTypeRef task = createTask(kCFAllocatorDefault);
    if (!task) return nil;
    CFTypeRef groupsValue = copyEntitlement(task, CFSTR("com.apple.security.application-groups"), NULL);
    NSString *root = nil;
    if (groupsValue && CFGetTypeID(groupsValue) == CFArrayGetTypeID()) {
        CFArrayRef groups = (CFArrayRef)groupsValue;
        for (CFIndex i = 0; i < CFArrayGetCount(groups); i++) {
            CFTypeRef item = CFArrayGetValueAtIndex(groups, i);
            if (!item || CFGetTypeID(item) != CFStringGetTypeID()) continue;
            NSString *groupID = (__bridge NSString *)item;
            NSURL *url = [[NSFileManager defaultManager] containerURLForSecurityApplicationGroupIdentifier:groupID];
            if (url.path.length) { root = url.path; break; }
        }
    }
    if (groupsValue) CFRelease(groupsValue);
    CFRelease(task);
    return root;
}

static BOOL KamuiRestoreCaches(NSString *caches, NSString *backup) {
    NSFileManager *fm = NSFileManager.defaultManager;
    if ([fm fileExistsAtPath:backup]) {
        // Never remove a real Caches directory belonging to a shared group.
        // Only recover our own interrupted symlink operation.
        struct stat existing;
        if (lstat(caches.fileSystemRepresentation, &existing) == 0) {
            if (!S_ISLNK(existing.st_mode) || unlink(caches.fileSystemRepresentation) != 0) return NO;
        } else if (errno != ENOENT) return NO;
        NSError *error = nil;
        if (![fm moveItemAtPath:backup toPath:caches error:&error]) return NO;
        return YES;
    }
    struct stat st;
    // A symlink without our backup may belong to another application.
    if (lstat(caches.fileSystemRepresentation, &st) == 0 && S_ISLNK(st.st_mode)) return NO;
    if (![fm fileExistsAtPath:caches]) {
        NSError *error = nil;
        if (![fm createDirectoryAtPath:caches withIntermediateDirectories:YES attributes:nil error:&error]) return NO;
    }
    return YES;
}

BOOL hd_kamui_has_app_group(void) {
    return KamuiGroupContainer().length > 0;
}

BOOL hd_kamui_grant(NSString *target, NSString **pathOut, int64_t *handleOut, NSString **detailOut) {
    [KamuiLock() lock];
    NSString *groupRoot = KamuiGroupContainer();
    if (!groupRoot.length) {
        if (detailOut) *detailOut = @"App Group entitlement отсутствует или контейнер группы недоступен";
        [KamuiLock() unlock];
        return NO;
    }

    NSString *library = [groupRoot stringByAppendingPathComponent:@"Library"];
    NSString *caches = [library stringByAppendingPathComponent:@"Caches"];
    NSString *backup = [library stringByAppendingPathComponent:@"Caches.shenwall-backup"];
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtPath:library withIntermediateDirectories:YES attributes:nil error:nil];
    if (!KamuiRestoreCaches(caches, backup)) {
        if (detailOut) *detailOut = @"не удалось восстановить исходный App Group Library/Caches";
        [KamuiLock() unlock];
        return NO;
    }
    if ([fm fileExistsAtPath:caches]) {
        NSError *moveError = nil;
        if (![fm moveItemAtPath:caches toPath:backup error:&moveError]) {
            if (detailOut) *detailOut = [NSString stringWithFormat:@"не удалось сохранить Caches: %@", moveError.localizedDescription];
            [KamuiLock() unlock];
            return NO;
        }
    }
    unlink(caches.fileSystemRepresentation);
    if (symlink(target.fileSystemRepresentation, caches.fileSystemRepresentation) != 0) {
        [fm moveItemAtPath:backup toPath:caches error:nil];
        if (detailOut) *detailOut = [NSString stringWithFormat:@"symlink Caches -> target завершился errno=%d", errno];
        [KamuiLock() unlock];
        return NO;
    }

    void *mcm = dlopen("/usr/lib/system/libsystem_containermanager.dylib", RTLD_NOW | RTLD_LOCAL);
    KAMUICreateQuery create = (KAMUICreateQuery)dlsym(mcm, "container_query_create");
    KAMUISetU64 setClass = (KAMUISetU64)dlsym(mcm, "container_query_set_class");
    KAMUISetObject setGroup = (KAMUISetObject)dlsym(mcm, "container_query_set_group_identifiers");
    KAMUISetU64 setFlags = (KAMUISetU64)dlsym(mcm, "container_query_operation_set_flags");
    if (!setFlags) setFlags = (KAMUISetU64)dlsym(mcm, "container_query_set_flags");
    KAMUISetU64 setPart = (KAMUISetU64)dlsym(mcm, "container_query_operation_set_part");
    if (!setPart) setPart = (KAMUISetU64)dlsym(mcm, "container_query_set_part");
    KAMUIGetResult getResult = (KAMUIGetResult)dlsym(mcm, "container_query_get_single_result");
    KAMUICopyToken copyToken = (KAMUICopyToken)dlsym(mcm, "container_copy_sandbox_token");
    KAMUIFreeQuery freeQuery = (KAMUIFreeQuery)dlsym(mcm, "container_query_free");
    KAMUIStringCreate makeString = (KAMUIStringCreate)dlsym(RTLD_DEFAULT, "xpc_string_create");
    KAMUIXPCRelease releaseXPC = (KAMUIXPCRelease)dlsym(RTLD_DEFAULT, "xpc_release");
    if (!mcm || !create || !setClass || !setGroup || !setFlags || !setPart || !getResult || !copyToken || !freeQuery || !makeString || !releaseXPC) {
        KamuiRestoreCaches(caches, backup);
        if (detailOut) *detailOut = @"не удалось загрузить необходимые символы MCM/XPC для class-7";
        [KamuiLock() unlock];
        return NO;
    }

    NSString *groupID = nil;
    // Foundation does not expose the entitlement identifier from its URL; ask SecTask again.
    void *security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW | RTLD_LOCAL);
    typedef CFTypeRef (*CreateTask)(CFAllocatorRef);
    typedef CFTypeRef (*CopyEntitlement)(CFTypeRef, CFStringRef, CFErrorRef *);
    CreateTask createTask = (CreateTask)dlsym(security ?: RTLD_DEFAULT, "SecTaskCreateFromSelf");
    CopyEntitlement copyEntitlement = (CopyEntitlement)dlsym(security ?: RTLD_DEFAULT, "SecTaskCopyValueForEntitlement");
    CFTypeRef task = createTask ? createTask(kCFAllocatorDefault) : NULL;
    CFTypeRef groupList = (task && copyEntitlement) ? copyEntitlement(task, CFSTR("com.apple.security.application-groups"), NULL) : NULL;
    if (groupList && CFGetTypeID(groupList) == CFArrayGetTypeID()) {
        CFArrayRef groups = (CFArrayRef)groupList;
        for (CFIndex i = 0; i < CFArrayGetCount(groups); i++) {
            CFTypeRef item = CFArrayGetValueAtIndex(groups, i);
            if (item && CFGetTypeID(item) == CFStringGetTypeID()) {
                NSString *candidate = (__bridge NSString *)item;
                NSURL *url = [fm containerURLForSecurityApplicationGroupIdentifier:candidate];
                if ([url.path isEqualToString:groupRoot]) { groupID = candidate; break; }
            }
        }
    }
    if (groupList) CFRelease(groupList);
    if (task) CFRelease(task);

    void *query = create();
    xpc_object_t xpcGroup = groupID.length ? makeString(groupID.UTF8String) : NULL;
    if (query && xpcGroup) {
        setClass(query, 7);
        setGroup(query, xpcGroup);
        setPart(query, 3);
        setFlags(query, 0x8100000000ULL);
        if (releaseXPC) releaseXPC(xpcGroup);
        void *result = getResult(query);
        char *token = result ? copyToken(result) : NULL;
        int64_t handle = token ? sandbox_extension_consume(token) : -1;
        NSString *resultPath = nil;
        if (result) {
            KAMUIGetPath getPath = (KAMUIGetPath)dlsym(mcm, "container_object_get_path");
            const char *p = getPath ? getPath(result) : NULL;
            if (p) resultPath = [NSString stringWithUTF8String:p];
        }
        if (token) free(token);
        freeQuery(query);
        if (handle >= 0) {
            if (pathOut) *pathOut = caches;
            if (handleOut) *handleOut = handle;
            if (detailOut) *detailOut = [NSString stringWithFormat:@"class7-symlink token принят; MCM path=%@", resultPath ?: @"(нет)"];
            // Keep Caches symlink installed and lock held until hd_kamui_end.
            return YES;
        }
        KamuiRestoreCaches(caches, backup);
        if (detailOut) *detailOut = [NSString stringWithFormat:@"class7 вернул результат без токена (consume=%lld)", (long long)handle];
    } else {
        if (xpcGroup && releaseXPC) releaseXPC(xpcGroup);
        if (query) freeQuery(query);
        KamuiRestoreCaches(caches, backup);
        if (detailOut) *detailOut = groupID.length ? @"не удалось создать MCM query" : @"App Group entitlement не прочитан";
    }
    [KamuiLock() unlock];
    return NO;
}

void hd_kamui_end(int64_t handle) {
    NSString *groupRoot = KamuiGroupContainer();
    NSString *library = [groupRoot stringByAppendingPathComponent:@"Library"];
    NSString *caches = [library stringByAppendingPathComponent:@"Caches"];
    NSString *backup = [library stringByAppendingPathComponent:@"Caches.shenwall-backup"];
    KamuiRestoreCaches(caches, backup);
    sandbox_extension_release(handle);
    [KamuiLock() unlock];
}
