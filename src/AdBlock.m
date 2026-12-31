// iOs20sSAdBlock - lightweight system-wide hosts-based ad blocking for jailbroken iOS.
// Hooks getaddrinfo/gethostbyname/getaddrinfo_async_start and NSURLSession tasks with ElleKit. The blocklist lives in
// /var/jb/Library/iOs20sSAdBlock/hosts.txt (sorted, one domain per line) and is
// enabled by /var/jb/Library/iOs20sSAdBlock/enabled containing "1".

#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import <fcntl.h>
#import <netdb.h>
#import <mach/mach.h>
#import <pthread.h>
#import <stddef.h>
#import <stdint.h>
#import <string.h>
#import <sys/mman.h>
#import <sys/stat.h>
#import <time.h>
#import <unistd.h>

#define ADB_ENABLED_PATH "/var/jb/Library/iOs20sSAdBlock/enabled"
#define ADB_HOSTS_PATH   "/var/jb/Library/iOs20sSAdBlock/hosts.txt"

typedef int (*getaddrinfo_fn)(const char *, const char *, const struct addrinfo *, struct addrinfo **);
typedef struct hostent *(*gethostbyname_fn)(const char *);
typedef void (*getaddrinfo_async_callback)(int32_t status, struct addrinfo *res, void *context);
typedef int32_t (*getaddrinfo_async_start_fn)(mach_port_t *p, const char *nodename, const char *servname, const struct addrinfo *hints, getaddrinfo_async_callback callback, void *context);

static char *g_hosts_map;
static size_t g_hosts_size;
static pthread_mutex_t g_hosts_lock = PTHREAD_MUTEX_INITIALIZER;
static int g_enabled_cached;
static uint64_t g_enabled_checked_ms;

static uint64_t adb_monotonic_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)ts.tv_nsec / 1000000ULL;
}

static int adb_is_enabled(void) {
    uint64_t now = adb_monotonic_ms();
    if (g_enabled_checked_ms != 0 && now - g_enabled_checked_ms < 250) return g_enabled_cached;
    int fd = open(ADB_ENABLED_PATH, O_RDONLY);
    int enabled = 0;
    if (fd >= 0) {
        char c = 0;
        ssize_t n = read(fd, &c, 1);
        close(fd);
        enabled = (n == 1 && c == '1');
    }
    g_enabled_cached = enabled;
    g_enabled_checked_ms = now;
    return enabled;
}

static void adb_load_hosts(void) {
    if (__atomic_load_n(&g_hosts_map, __ATOMIC_ACQUIRE) != NULL) return;
    pthread_mutex_lock(&g_hosts_lock);
    if (g_hosts_map == NULL) {
        int fd = open(ADB_HOSTS_PATH, O_RDONLY);
        if (fd >= 0) {
            struct stat st;
            if (fstat(fd, &st) == 0 && st.st_size > 0) {
                void *map = mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
                if (map != MAP_FAILED) {
                    g_hosts_size = (size_t)st.st_size;
                    __atomic_store_n(&g_hosts_map, (char *)map, __ATOMIC_RELEASE);
                }
            }
            close(fd);
        }
    }
    pthread_mutex_unlock(&g_hosts_lock);
}

// Binary search over sorted newline-delimited domains without building an index.
static int adb_host_is_blocked(const char *rawHost) {
    if (rawHost == NULL) return 0;
    size_t rawLen = strlen(rawHost);
    if (rawLen == 0 || rawLen > 253) return 0;

    char host[256];
    size_t len = 0;
    for (size_t i = 0; i < rawLen; i++) {
        unsigned char c = (unsigned char)rawHost[i];
        if (c == '.' && i + 1 == rawLen) break; // trailing root dot
        if (c >= 'A' && c <= 'Z') c = (unsigned char)(c - 'A' + 'a');
        host[len++] = (char)c;
    }
    if (len == 0) return 0;
    host[len] = '\0';

    char *buf = __atomic_load_n(&g_hosts_map, __ATOMIC_ACQUIRE);
    size_t size = g_hosts_size;
    if (buf == NULL || size == 0) return 0;

    size_t lo = 0, hi = size;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        size_t start = mid;
        while (start > 0 && buf[start - 1] != '\n') start--;
        size_t end = start;
        while (end < size && buf[end] != '\n') end++;
        size_t lineLen = end - start;
        size_t common = lineLen < len ? lineLen : len;
        int cmp = memcmp(buf + start, host, common);
        if (cmp == 0) cmp = lineLen < len ? -1 : (lineLen > len ? 1 : 0);
        if (cmp == 0) return 1;
        if (cmp < 0) {
            lo = end < size ? end + 1 : size;
        } else {
            hi = start;
        }
    }
    return 0;
}

static int adb_should_block(const char *host) {
    if (host == NULL || !adb_is_enabled()) return 0;
    adb_load_hosts();
    return adb_host_is_blocked(host);
}

static getaddrinfo_fn g_orig_getaddrinfo;
static gethostbyname_fn g_orig_gethostbyname;
static getaddrinfo_async_start_fn g_orig_getaddrinfo_async_start;

static int adb_getaddrinfo(const char *node, const char *service,
                           const struct addrinfo *hints, struct addrinfo **res) {
    if (adb_should_block(node)) return EAI_NONAME;
    if (g_orig_getaddrinfo == NULL) return EAI_FAIL;
    return g_orig_getaddrinfo(node, service, hints, res);
}

static struct hostent *adb_gethostbyname(const char *name) {
    if (adb_should_block(name)) {
        h_errno = HOST_NOT_FOUND;
        return NULL;
    }
    if (g_orig_gethostbyname == NULL) {
        h_errno = NETDB_INTERNAL;
        return NULL;
    }
    return g_orig_gethostbyname(name);
}

static int32_t adb_getaddrinfo_async_start(mach_port_t *p, const char *nodename, const char *servname,
                                           const struct addrinfo *hints,
                                           getaddrinfo_async_callback callback, void *context) {
    const char *effective = nodename;
    if (adb_should_block(nodename)) effective = "blocked.invalid";
    if (g_orig_getaddrinfo_async_start == NULL) return EAI_FAIL;
    return g_orig_getaddrinfo_async_start(p, effective, servname, hints, callback, context);
}

// NSURLSession / CFNetwork requests resolve through Network.framework instead of
// libsystem getaddrinfo. Hook the private task resume methods lazily on the first
// real NSURLSession creation so processes that never use networking pay nothing.
static void adb_hook_task_resume(NSURLSession *session) {
    static int hooked = 0;
    if (session == nil) return;
    if (__atomic_exchange_n(&hooked, 1, __ATOMIC_ACQ_REL)) return;
    @autoreleasepool {
        @try {
            NSURLSessionTask *probe = [session dataTaskWithURL:[NSURL URLWithString:@"https://probe.invalid/"]];
            if (probe == nil) return;
            SEL resume = @selector(resume);
            for (Class cls = object_getClass(probe); cls != Nil && cls != NSObject.class; cls = class_getSuperclass(cls)) {
                unsigned int count = 0;
                Method *methods = class_copyMethodList(cls, &count);
                BOOL declares = NO;
                for (unsigned int i = 0; i < count; i++) {
                    if (sel_isEqual(method_getName(methods[i]), resume)) { declares = YES; break; }
                }
                free(methods);
                if (!declares) continue;
                Method method = class_getInstanceMethod(cls, resume);
                if (method == NULL) continue;
                __block IMP original = NULL;
                IMP replacement = imp_implementationWithBlock(^(NSURLSessionTask *task) {
                    @try {
                        NSURL *url = task.currentRequest.URL ?: task.originalRequest.URL;
                        NSString *host = url.host;
                        if (host.length > 0 && task.state == NSURLSessionTaskStateSuspended &&
                            adb_should_block(host.UTF8String)) {
                            [task cancel];
                        }
                    } @catch (__unused NSException *exception) {}
                    if (original != NULL) ((void (*)(id, SEL))original)(task, resume);
                });
                original = method_setImplementation(method, replacement);
            }
            [probe cancel];
        } @catch (__unused NSException *exception) {}
    }
}

static IMP g_orig_session_wc_dq;
static IMP g_orig_session_wc;
static IMP g_orig_shared_session;
static IMP g_orig_session_init_dq;

static id adb_session_with_config_delegate_queue(id self, SEL _cmd, NSURLSessionConfiguration *configuration,
                                                 id delegate, NSOperationQueue *queue) {
    id result = ((id (*)(id, SEL, id, id, id))g_orig_session_wc_dq)(self, _cmd, configuration, delegate, queue);
    if (result != nil) adb_hook_task_resume(result);
    return result;
}

static id adb_session_with_config(id self, SEL _cmd, NSURLSessionConfiguration *configuration) {
    id result = ((id (*)(id, SEL, id))g_orig_session_wc)(self, _cmd, configuration);
    if (result != nil) adb_hook_task_resume(result);
    return result;
}

static id adb_shared_session(id self, SEL _cmd) {
    id result = ((id (*)(id, SEL))g_orig_shared_session)(self, _cmd);
    if (result != nil) adb_hook_task_resume(result);
    return result;
}

static id adb_session_init(id self, SEL _cmd, NSURLSessionConfiguration *configuration,
                           id delegate, NSOperationQueue *queue) {
    id result = ((id (*)(id, SEL, id, id, id))g_orig_session_init_dq)(self, _cmd, configuration, delegate, queue);
    if (result != nil) adb_hook_task_resume(result);
    return result;
}

static void adb_install_session_hooks(void) {
    Class cls = NSClassFromString(@"NSURLSession");
    if (cls == Nil) return;
    Method m;
    m = class_getClassMethod(cls, @selector(sessionWithConfiguration:delegate:delegateQueue:));
    if (m != NULL) g_orig_session_wc_dq = method_setImplementation(m, (IMP)adb_session_with_config_delegate_queue);
    m = class_getClassMethod(cls, @selector(sessionWithConfiguration:));
    if (m != NULL) g_orig_session_wc = method_setImplementation(m, (IMP)adb_session_with_config);
    m = class_getClassMethod(cls, @selector(sharedSession));
    if (m != NULL) g_orig_shared_session = method_setImplementation(m, (IMP)adb_shared_session);
    m = class_getInstanceMethod(cls, @selector(initWithConfiguration:delegate:delegateQueue:));
    if (m != NULL) g_orig_session_init_dq = method_setImplementation(m, (IMP)adb_session_init);
}

typedef void (*mshook_fn)(void *symbol, void *replacement, void **original);

__attribute__((constructor)) static void adb_init(void) {
    mshook_fn hook_fn = (mshook_fn)dlsym(RTLD_DEFAULT, "MSHookFunction");
    if (hook_fn == NULL) {
        void *handle = dlopen("/var/jb/usr/lib/libellekit.dylib", RTLD_LAZY);
        if (handle != NULL) hook_fn = (mshook_fn)dlsym(handle, "MSHookFunction");
    }
    if (hook_fn != NULL) {
        hook_fn((void *)getaddrinfo, (void *)adb_getaddrinfo, (void **)&g_orig_getaddrinfo);
        hook_fn((void *)gethostbyname, (void *)adb_gethostbyname, (void **)&g_orig_gethostbyname);
        void *async_start = dlsym(RTLD_DEFAULT, "getaddrinfo_async_start");
        if (async_start != NULL) {
            hook_fn(async_start, (void *)adb_getaddrinfo_async_start, (void **)&g_orig_getaddrinfo_async_start);
        }
    }
    @autoreleasepool {
        adb_install_session_hooks();
    }
}
