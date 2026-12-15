// wxpatch v3: 轮询强制所有 NSWindow sharingType != None（微信绕过公开 setter 直接改 ivar）
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#import <stdio.h>
#import <stdarg.h>
#import <errno.h>
#import <fcntl.h>
#import <stdlib.h>
#import <unistd.h>
#import <execinfo.h>
#import <string.h>
#import <pthread.h>

static IMP g_orig_setSharingType = NULL;

static NSString *wx_title(id win) {
    @try { return [win valueForKey:@"title"]; } @catch (__unused id e) { return nil; }
}

static void wx_setSharingType(id self, SEL _cmd, NSInteger type) {
    if (type == 0) {
        fprintf(stderr, "[wxpatch] setSharingType(None) win='%s' -> ReadOnly\n",
                wx_title(self).UTF8String ?: "?");
        fflush(stderr);
        type = 1;
    }
    ((void (*)(id, SEL, NSInteger))g_orig_setSharingType)(self, _cmd, type);
}

// ---------- 轮询强制 ----------
static void force_all_windows(void) {
    NSArray<NSWindow *> *wins = [NSApp windows];
    for (NSWindow *w in wins) {
        if ([w sharingType] == NSWindowSharingNone) {
            fprintf(stderr, "[wxpatch] poll: '%s' None->ReadOnly\n",
                    (wx_title(w) ?: @"?").UTF8String);
            fflush(stderr);
            // 直接调原始 setter 路径（经 swizzle 也行，但用原 IMP 防止再被改）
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

// ---------- 文件访问追踪 ----------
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

static ip_entry ip_open, ip_access, ip_exit, ip_quick;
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

static pthread_once_t g_once = PTHREAD_ONCE_INIT;
static void wxpatch_bind(void) {
    real_open = (open_t)ip_open.o;
    real_access = (access_t)ip_access.o;
    real_exit = (exit_t)ip_exit.o;
    real_quick_exit = (quick_t)ip_quick.o;
}
#define ENSURE_INIT() pthread_once(&g_once, wxpatch_bind)

static int wx_open(const char *p, int f, ...) {
    ENSURE_INIT();
    mode_t m = 0;
    int creat = (f & (O_CREAT | O_DIRECTORY | O_SYMLINK)) != 0;
    if (creat) { va_list ap; va_start(ap, f); m = (mode_t)va_arg(ap, int); va_end(ap); }
    int r = creat ? real_open(p, f, m) : real_open(p, f);
    if (r < 0 && errno == ENOENT) miss("open", p);
    return r;
}

static int wx_access(const char *p, int m) {
    ENSURE_INIT();
    int r = real_access(p, m);
    if (r < 0 && errno == ENOENT) miss("access", p);
    return r;
}

// ---------- exit 追踪 ----------
static void wx_exit(int code) {
    fprintf(stderr, "[wxpatch-exit] code=%d\n", code);
    void *bt[24];
    int n = backtrace(bt, 24);
    backtrace_symbols_fd(bt, n, 2);
    fflush(stderr);
    ENSURE_INIT();
    real_exit(code);
}

static void wx_quick_exit(int code) {
    fprintf(stderr, "[wxpatch-quick_exit] code=%d\n", code);
    void *bt[24];
    int n = backtrace(bt, 24);
    backtrace_symbols_fd(bt, n, 2);
    fflush(stderr);
    ENSURE_INIT();
    real_quick_exit(code);
}

__attribute__((constructor)) static void wxpatch_init(void) {
    ENSURE_INIT();
    Class cls = objc_getClass("NSWindow");
    Method m = class_getInstanceMethod(cls, @selector(setSharingType:));
    if (m) g_orig_setSharingType = method_setImplementation(m, (IMP)wx_setSharingType);
    rearm();
    fprintf(stderr, "[wxpatch] v3 已加载 poll=0.4s\n");
    fflush(stderr);
}
