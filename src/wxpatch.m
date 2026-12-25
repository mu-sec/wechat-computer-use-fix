// wxpatch v4:
//  A. v3 全部保留：轮询强扭 NSWindow.sharingType(None->ReadOnly)，击穿被动模式隐形。
//  B. 新增 ScreenCaptureKit 观测+干扰：微信用 WxSckCaptureSession/sckgrabber 在窗口
//     "曝光"期间做捕获自检（ExposurePunish 状态机）。v4 钩住它用到的 SCK 入口：
//       - SCShareableContent 两个 getShareableContent 变体：记录返回的 displays/windows
//         概况，并把可疑自动化窗口（Skydive/ChatGPT 等）从 windows 列表里剔除；
//       - SCContentFilter initWithDisplay:excludingWindows:：记录微信自己排除了谁；
//       - SCStream startCapture：记录启动成败；
//       - CGPreflightScreenCaptureAccess：记录调用。
//     日志同时走 stderr 与 os_log（Dock 启动时可用 `log show --predicate 'eventMessage
//     CONTAINS "[wxpatch]"'` 收集）。
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#import <os/log.h>
#import <stdio.h>
#import <stdarg.h>
#import <errno.h>
#import <fcntl.h>
#import <stdlib.h>
#import <unistd.h>
#import <execinfo.h>
#import <string.h>
#import <pthread.h>
#import <sys/time.h>

// ---------- 统一日志 ----------
static void wxl(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    fprintf(stderr, "[wxpatch] %s\n", s.UTF8String);
    fflush(stderr);
    os_log(OS_LOG_DEFAULT, "[wxpatch] %{public}@", s);
    // Dock/launchd 启动时 stderr 丢失，落一份文件日志
    FILE *f = fopen("/tmp/wxpatch.log", "a");
    if (f) {
        struct timeval tv; gettimeofday(&tv, NULL);
        struct tm tmv; localtime_r(&tv.tv_sec, &tmv);
        fprintf(f, "%02d:%02d:%02d.%03ld [wxpatch] %s\n", tmv.tm_hour, tmv.tm_min, tmv.tm_sec,
                (long)(tv.tv_usec / 1000), s.UTF8String);
        fclose(f);
    }
}

// ---------- A. sharingType ----------
static IMP g_orig_setSharingType = NULL;

static NSString *wx_title(id win) {
    @try { return [win valueForKey:@"title"]; } @catch (__unused id e) { return nil; }
}

static void wx_setSharingType(id self, SEL _cmd, NSInteger type) {
    if (type == 0) {
        wxl(@"setSharingType(None) win='%@' -> ReadOnly", wx_title(self) ?: @"?");
        type = 1;
    }
    ((void (*)(id, SEL, NSInteger))g_orig_setSharingType)(self, _cmd, type);
}

static void force_all_windows(void) {
    NSArray<NSWindow *> *wins = [NSApp windows];
    for (NSWindow *w in wins) {
        if ([w sharingType] == NSWindowSharingNone) {
            wxl(@"poll: '%@' None->ReadOnly", wx_title(w) ?: @"?");
            if (g_orig_setSharingType)
                ((void (*)(id, SEL, NSInteger))g_orig_setSharingType)(w, @selector(setSharingType:), 1);
            else
                [w setSharingType:NSWindowSharingReadOnly];
        }
    }
}

static void rearm(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ force_all_windows(); rearm(); });
}

// ---------- B. SCK 观测/干扰 ----------
static NSArray *g_suspect_tokens = nil;   // 命中即从 windows 列表剔除

static NSString *wx_ownerOf(id scWindow) {
    @try {
        id app = [scWindow valueForKey:@"owningApplication"];   // NSRunningApplication
        NSString *name = [app valueForKey:@"localizedName"];
        if (name.length) return name;
        return [app valueForKey:@"bundleIdentifier"] ?: @"?";
    } @catch (__unused id e) { return @"?"; }
}

static BOOL wx_suspicious(NSString *owner) {
    for (NSString *t in g_suspect_tokens)
        if ([owner rangeOfString:t options:NSCaseInsensitiveSearch].location != NSNotFound)
            return YES;
    return NO;
}

// 把 content.windows 里的可疑自动化窗口剔除（尽力而为，失败保持原样）
static id wx_filterContent(id content) {
    if (!content) return content;
    @try {
        NSArray *wins = [content valueForKey:@"windows"];
        NSMutableArray *keep = [NSMutableArray array];
        NSMutableArray *dropped = [NSMutableArray array];
        for (id w in wins) {
            NSString *o = wx_ownerOf(w);
            if (wx_suspicious(o)) [dropped addObject:o]; else [keep addObject:w];
        }
        if (dropped.count) {
            NSSet *uniq = [NSSet setWithArray:dropped];
            wxl(@"SCK filter: drop %lu windows owners=%@", (unsigned long)dropped.count, [uniq allObjects]);
            [content setValue:keep forKey:@"windows"];
        }
        return content;
    } @catch (id e) {
        wxl(@"SCK filter failed: %@", e);
        return content;
    }
}

static void wx_describeContent(id content, NSError *err, const char *tag) {
    NSString *t = [NSString stringWithUTF8String:tag];
    if (err) { wxl(@"%@ error: %@", t, err); return; }
    if (!content) { wxl(@"%@: nil content", t); return; }
    @try {
        NSArray *disp = [content valueForKey:@"displays"];
        NSArray *wins = [content valueForKey:@"windows"];
        NSMutableSet *suspects = [NSMutableSet set];
        NSUInteger n = 0;
        for (id w in wins) {
            if (wx_suspicious(wx_ownerOf(w))) { [suspects addObject:wx_ownerOf(w)]; n++; }
        }
        wxl(@"%@: displays=%lu windows=%lu suspect=%lu %@",
            t, (unsigned long)disp.count, (unsigned long)wins.count,
            (unsigned long)n, suspects.count ? [suspects allObjects] : @"");
    } @catch (__unused id e) { wxl(@"%@: describe failed", t); }
}

typedef id (*ssc2_t)(id, SEL, BOOL, BOOL, id);
typedef id (*ssc1_t)(id, SEL, id);
static ssc2_t g_orig_ssc2 = NULL;
static ssc1_t g_orig_ssc1 = NULL;

static id wx_ssc2(id self, SEL _cmd, BOOL excl, BOOL onscreen, id handler) {
    void (^orig)(id, NSError *) = handler;
    void (^wrap)(id, NSError *) = ^(id content, NSError *err) {
        wx_describeContent(content, err, "getShareable(excl)");
        if (orig) orig(wx_filterContent(content), err);
    };
    return g_orig_ssc2(self, _cmd, excl, onscreen, wrap);
}

static id wx_ssc1(id self, SEL _cmd, id handler) {
    void (^orig)(id, NSError *) = handler;
    void (^wrap)(id, NSError *) = ^(id content, NSError *err) {
        wx_describeContent(content, err, "getShareable");
        if (orig) orig(wx_filterContent(content), err);
    };
    return g_orig_ssc1(self, _cmd, wrap);
}

typedef id (*fltinit_t)(id, SEL, id, id);
static fltinit_t g_orig_fltinit = NULL;
static id wx_fltinit(id self, SEL _cmd, id display, id excluding) {
    id r = g_orig_fltinit(self, _cmd, display, excluding);
    @try {
        NSMutableSet *o = [NSMutableSet set];
        for (id w in (NSArray *)excluding) [o addObject:wx_ownerOf(w)];
        wxl(@"SCContentFilter(excluding=%lu: %@)", (unsigned long)[(NSArray *)excluding count],
            o.count ? [o allObjects] : @"none");
    } @catch (__unused id e) {}
    return r;
}

typedef void (*startcap_t)(id, SEL, id);
static startcap_t g_orig_startcap = NULL;
static void wx_startcap(id self, SEL _cmd, id handler) {
    void (^orig)(NSError *) = handler;
    void (^wrap)(NSError *) = ^(NSError *err) {
        wxl(@"SCStream startCapture -> %@", err ? [err localizedDescription] : @"OK");
        if (orig) orig(err);
    };
    g_orig_startcap(self, _cmd, wrap);
}

static void wx_hook_sck(void) {
    g_suspect_tokens = @[@"Skydive", @"SkyComputerUse", @"Sky", @"ChatGPT", @"Codex",
                         @"cua", @"screenshot", @"screen studio"];
    Class ssc = NSClassFromString(@"SCShareableContent");
    if (ssc) {
        Method m = class_getClassMethod(ssc, @selector(getShareableContentExcludingDesktopWindows:onScreenWindowsOnly:completionHandler:));
        if (m) g_orig_ssc2 = (ssc2_t)method_setImplementation(m, (IMP)wx_ssc2);
        Method m2 = class_getClassMethod(ssc, @selector(getShareableContentWithCompletionHandler:));
        if (m2) g_orig_ssc1 = (ssc1_t)method_setImplementation(m2, (IMP)wx_ssc1);
        wxl(@"SCShareableContent hooked");
    } else wxl(@"SCShareableContent class not present");
    Class flt = NSClassFromString(@"SCContentFilter");
    if (flt) {
        Method m = class_getInstanceMethod(flt, @selector(initWithDisplay:excludingWindows:));
        if (m) g_orig_fltinit = (fltinit_t)method_setImplementation(m, (IMP)wx_fltinit);
    }
    Class strm = NSClassFromString(@"SCStream");
    if (strm) {
        Method m = class_getInstanceMethod(strm, @selector(startCaptureWithCompletionHandler:));
        if (m) g_orig_startcap = (startcap_t)method_setImplementation(m, (IMP)wx_startcap);
    }
}

// ---------- exit / 文件访问追踪（v3 原样） ----------
#define MISS_CAP 2000
static int g_miss_count = 0;
static void miss(const char *tag, const char *path) {
    if (g_miss_count++ < MISS_CAP)
        fprintf(stderr, "[wxpatch-%s-miss] %s\n", tag, path ?: "(null)"), fflush(stderr);
}

typedef struct { const void *r; const void *o; } ip_entry;
#define DYLD_INTERPOSE(_rep, _orig, _slot) \
    __attribute__((used, section("__DATA,__interpose"))) \
    static ip_entry _slot = { (const void *)(unsigned long)&_rep, (const void *)(unsigned long)&_orig }

typedef int (*open_t)(const char *, int, ...);
typedef int (*access_t)(const char *, int);
typedef void (*exit_t)(int);
typedef void (*quick_t)(int) __attribute__((noreturn));

static ip_entry ip_open, ip_access, ip_exit, ip_quick, ip_preflight;
static open_t real_open;
static access_t real_access;
static exit_t real_exit;
static quick_t real_quick_exit;

static int wx_open(const char *p, int f, ...);
static int wx_access(const char *p, int m);
static void wx_exit(int code);
static void wx_quick_exit(int code);

DYLD_INTERPOSE(wx_open, open, ip_open);
DYLD_INTERPOSE(wx_access, access, ip_access);
DYLD_INTERPOSE(wx_exit, exit, ip_exit);
DYLD_INTERPOSE(wx_quick_exit, quick_exit, ip_quick);

typedef bool (*pre_t)(void);
static pre_t real_preflight;
static bool wx_preflight(void);
DYLD_INTERPOSE(wx_preflight, CGPreflightScreenCaptureAccess, ip_preflight);

static pthread_once_t g_once = PTHREAD_ONCE_INIT;
static void wxpatch_bind(void) {
    real_open = (open_t)ip_open.o;
    real_access = (access_t)ip_access.o;
    real_exit = (exit_t)ip_exit.o;
    real_quick_exit = (quick_t)ip_quick.o;
    real_preflight = (pre_t)ip_preflight.o;
}
#define ENSURE_BIND() pthread_once(&g_once, wxpatch_bind)

static int wx_open(const char *p, int f, ...) {
    ENSURE_BIND();
    mode_t m = 0;
    int creat = (f & (O_CREAT | O_DIRECTORY | O_SYMLINK)) != 0;
    if (creat) { va_list ap; va_start(ap, f); m = (mode_t)va_arg(ap, int); va_end(ap); }
    int r = creat ? real_open(p, f, m) : real_open(p, f);
    if (r < 0 && errno == ENOENT) miss("open", p);
    return r;
}

static int wx_access(const char *p, int m) {
    ENSURE_BIND();
    int r = real_access(p, m);
    if (r < 0 && errno == ENOENT) miss("access", p);
    return r;
}

static bool wx_preflight(void) {
    ENSURE_BIND();
    bool r = real_preflight();
    wxl(@"CGPreflightScreenCaptureAccess -> %d", r);
    return r;
}

static void wx_exit(int code) {
    fprintf(stderr, "[wxpatch-exit] code=%d\n", code);
    void *bt[24];
    int n = backtrace(bt, 24);
    backtrace_symbols_fd(bt, n, 2);
    fflush(stderr);
    ENSURE_BIND();
    real_exit(code);
}

static void wx_quick_exit(int code) {
    fprintf(stderr, "[wxpatch-quick_exit] code=%d\n", code);
    void *bt[24];
    int n = backtrace(bt, 24);
    backtrace_symbols_fd(bt, n, 2);
    fflush(stderr);
    ENSURE_BIND();
    real_quick_exit(code);
}

__attribute__((constructor)) static void wxpatch_init(void) {
    ENSURE_BIND();
    Class cls = objc_getClass("NSWindow");
    Method m = class_getInstanceMethod(cls, @selector(setSharingType:));
    if (m) g_orig_setSharingType = method_setImplementation(m, (IMP)wx_setSharingType);
    rearm();
    wx_hook_sck();
    wxl(@"v4 loaded poll=0.4s sck=hook+filter");
}
