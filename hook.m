/**
 * KedamangaVIP - 巨魔兼容终极版
 *
 * Key解码:
 *   前缀: "PROD" (生产) / "DEBUG" (调试)
 *   完整Key:
 *     PROD_STORE_PURCHASED_KEY
 *     PROD_STORE_PURCHASED_AS_OLD_FAN_KEY
 */

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

#define LOG(fmt, ...) NSLog(@"[KedamangaVIP] " fmt, ##__VA_ARGS__)

static __weak id g_storeHelper = nil;

// ============================================================
// 工具: 强制设置 StoreHelper IVAR
// ============================================================

static void patchInstance(id instance) {
    if (!instance) return;
    Class cls = object_getClass(instance);
    Ivar iv1 = class_getInstanceVariable(cls, "purchasedAsOldUser");
    Ivar iv2 = class_getInstanceVariable(cls, "purchasedAsNormalUser");
    if (iv1) {
        BOOL *p = (BOOL *)((uint8_t *)(__bridge void *)instance + ivar_getOffset(iv1));
        if (!*p) { *p = YES; LOG(@"🔧 purchasedAsOldUser → YES"); }
    }
    if (iv2) {
        BOOL *p = (BOOL *)((uint8_t *)(__bridge void *)instance + ivar_getOffset(iv2));
        if (!*p) { *p = YES; LOG(@"🔧 purchasedAsNormalUser → YES"); }
    }
}

// ============================================================
// 策略A: 直接预写入已知的 UserDefaults Key
// ============================================================

static void preWriteDefaults(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];

    // 生产环境 Key
    [ud setBool:YES forKey:@"PROD_STORE_PURCHASED_KEY"];
    [ud setBool:YES forKey:@"PROD_STORE_PURCHASED_AS_OLD_FAN_KEY"];

    // 调试环境 Key (以防万一)
    [ud setBool:YES forKey:@"DEBUG_STORE_PURCHASED_KEY"];
    [ud setBool:YES forKey:@"DEBUG_STORE_PURCHASED_AS_OLD_FAN_KEY"];

    [ud synchronize];
    LOG(@"A: ✅ 预写入购买Key完成");

    // 验证
    LOG(@"A: PROD_STORE_PURCHASED_KEY = %d",
        [ud boolForKey:@"PROD_STORE_PURCHASED_KEY"]);
    LOG(@"A: PROD_STORE_PURCHASED_AS_OLD_FAN_KEY = %d",
        [ud boolForKey:@"PROD_STORE_PURCHASED_AS_OLD_FAN_KEY"]);
}

// ============================================================
// 策略B: Hook NSUserDefaults (ObjC兜底)
// ============================================================

static IMP orig_boolForKey;
static BOOL new_boolForKey(id self, SEL _cmd, NSString *key) {
    if (key && [key containsString:@"STORE_PURCHASED"]) {
        LOG(@"B: boolForKey: %@ → YES", key);
        return YES;
    }
    return ((BOOL (*)(id, SEL, NSString *))orig_boolForKey)(self, _cmd, key);
}

static IMP orig_objectForKey;
static id new_objectForKey(id self, SEL _cmd, NSString *key) {
    if (key && [key containsString:@"STORE_PURCHASED"]) {
        LOG(@"B: objectForKey: %@ → @YES", key);
        return @YES;
    }
    return ((id (*)(id, SEL, NSString *))orig_objectForKey)(self, _cmd, key);
}

static void installUDHooks(void) {
    Class cls = [NSUserDefaults class];
    Method m1 = class_getInstanceMethod(cls, @selector(boolForKey:));
    Method m2 = class_getInstanceMethod(cls, @selector(objectForKey:));
    if (m1) orig_boolForKey = method_setImplementation(m1, (IMP)new_boolForKey);
    if (m2) orig_objectForKey = method_setImplementation(m2, (IMP)new_objectForKey);
    LOG(@"B: ✅ NSUserDefaults hooked");
}

// ============================================================
// 策略C: Hook StoreHelper init → 捕获实例
// ============================================================

static IMP orig_sh_init;
static id new_sh_init(id self, SEL _cmd) {
    id result = ((id (*)(id, SEL))orig_sh_init)(self, _cmd);
    LOG(@"C: StoreHelper init! instance=%p", result);
    g_storeHelper = result;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        patchInstance(result);
    });
    return result;
}

static void installSHHook(void) {
    Class cls = objc_getClass("_TtC9kedamanga11StoreHelper");
    if (!cls) {
        LOG(@"C: ⚠️ StoreHelper 类尚未加载");
        return;
    }

    // 列出所有方法
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    LOG(@"C: StoreHelper %u 个ObjC方法:", count);
    for (unsigned int i = 0; i < count; i++) {
        LOG(@"C:   %s", sel_getName(method_getName(methods[i])));
    }
    free(methods);

    Method m = class_getInstanceMethod(cls, @selector(init));
    if (m) {
        orig_sh_init = method_setImplementation(m, (IMP)new_sh_init);
        LOG(@"C: ✅ StoreHelper init hooked");
    } else {
        LOG(@"C: ⚠️ 无 init 方法");
    }
}

// ============================================================
// 策略D: 定时巡检
// ============================================================

static void startWatchdog(void) {
    __block int tick = 0;
    dispatch_source_t timer = dispatch_source_create(
        DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC),
                              1ull * NSEC_PER_SEC, 100 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer, ^{
        tick++;
        if (g_storeHelper) {
            patchInstance(g_storeHelper);
        }
        // 持续预写入 (前10秒)
        if (tick <= 10) {
            NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
            [ud setBool:YES forKey:@"PROD_STORE_PURCHASED_KEY"];
            [ud setBool:YES forKey:@"PROD_STORE_PURCHASED_AS_OLD_FAN_KEY"];
            [ud synchronize];
        }
        if (tick >= 30) {
            dispatch_source_cancel(timer);
            LOG(@"D: 巡检结束");
        }
    });
    dispatch_resume(timer);
    LOG(@"D: ✅ 巡检启动");
}

// ============================================================
// 策略E: 文本替换
// ============================================================

static IMP orig_localizedString;
static NSString *new_localizedString(id self, SEL _cmd, NSString *key,
                                      NSString *value, NSString *table) {
    NSString *r = ((NSString *(*)(id, SEL, NSString *, NSString *, NSString *))
                   orig_localizedString)(self, _cmd, key, value, table);
    if (key && [key containsString:@"Purchase - Thank you"]) return @"xwzios";
    return r;
}

static void installBundleHook(void) {
    Method m = class_getInstanceMethod([NSBundle class],
                @selector(localizedStringForKey:value:table:));
    if (m) {
        orig_localizedString = method_setImplementation(m, (IMP)new_localizedString);
        LOG(@"E: ✅ 文本替换 hooked");
    }
}

// ============================================================
// 入口
// ============================================================

__attribute__((constructor))
static void kedamangavip_init(void) {
    @autoreleasepool {
        LOG(@"🚀 加载中...");

        preWriteDefaults();       // A: 直接写入已知Key
        installUDHooks();         // B: Hook UserDefaults
        installSHHook();          // C: Hook StoreHelper
        startWatchdog();          // D: 定时巡检
        installBundleHook();      // E: 文本替换

        LOG(@"🎉 全部策略部署完毕!");
    }
}
