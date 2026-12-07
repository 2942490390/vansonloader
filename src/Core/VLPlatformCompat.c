/**
 * VansonLoader - Platform compat shim
 *
 * Linux/LLVM 构建环境缺少 iOS compiler-rt，clang 把 @available 降级为对
 * ___isPlatformVersionAtLeast 的调用。这里提供一个与 Apple compiler-rt
 * 语义一致的实现：读取 kern.osproductversion 与请求版本比较。
 * 在真机上（iOS 14+）行为与官方实现等价。
 */

#include <stdint.h>
#include <string.h>
#include <sys/sysctl.h>

/* rdar 平台编号：1=macOS 2=iOS 3=tvOS 4=watchOS 6=visionOS */
#define VL_PLATFORM_IOS 2

static int vl_parse_version(const char *s, int out[3]) {
    int idx = 0;
    out[0] = out[1] = out[2] = 0;
    if (!s) return 0;
    while (*s && idx < 3) {
        int v = 0, digits = 0;
        while (*s >= '0' && *s <= '9') {
            v = v * 10 + (*s - '0');
            s++;
            digits++;
        }
        if (!digits) break;
        out[idx++] = v;
        if (*s == '.') s++;
        else break;
    }
    return idx > 0;
}

int __isPlatformVersionAtLeast(uint32_t platform, uint32_t major,
                               uint32_t minor, uint32_t subminor) {
    (void)platform;

    static int cached[3] = {-1, -1, -1};
    if (cached[0] < 0) {
        char buf[64];
        size_t size = sizeof(buf);
        int parsed[3] = {0, 0, 0};
        if (sysctlbyname("kern.osproductversion", buf, &size, NULL, 0) == 0) {
            buf[sizeof(buf) - 1] = '\0';
            vl_parse_version(buf, parsed);
        }
        cached[0] = parsed[0];
        cached[1] = parsed[1];
        cached[2] = parsed[2];
    }

    if ((uint32_t)cached[0] != major) return (uint32_t)cached[0] > major;
    if ((uint32_t)cached[1] != minor) return (uint32_t)cached[1] > minor;
    return (uint32_t)cached[2] >= subminor;
}