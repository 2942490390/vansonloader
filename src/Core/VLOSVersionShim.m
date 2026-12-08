/**
 * VLOSVersionShim
 *
 * clang 在把 @available(iOS x.y, *) 降到运行时判断时会引用
 * ___isOSVersionAtLeast（注意 Mach-O 侧多一个下划线前缀）。
 * 该符号通常由 compiler-rt 的 libclang_rt.ios.a 提供，但部分 Theos / CI 工具链
 * 没有链接这份 builtins，于是链接期直接报：
 *     Undefined symbols: "___isOSVersionAtLeast"
 *
 * 这里给一份 weak 定义兜底：工具链自带（强符号）时自动让位，
 * 缺失时由它顶上，语义与系统实现一致（按 major/minor/patch 逐级比较）。
 */

#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>

__attribute__((weak)) int __isOSVersionAtLeast(int major, int minor, int patch) {
    static NSOperatingSystemVersion systemVersion;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        systemVersion = [NSProcessInfo processInfo].operatingSystemVersion;
    });

    if (systemVersion.majorVersion != major) return systemVersion.majorVersion > major;
    if (systemVersion.minorVersion != minor) return systemVersion.minorVersion > minor;
    return systemVersion.patchVersion >= patch;
}
