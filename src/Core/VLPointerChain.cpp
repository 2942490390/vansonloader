/**
 * VansonLoader - 指针链搜索引擎实现
 *
 * 反向算法：
 *   level 1 目标 = 用户长按的地址 T
 *   在可扫描内存里找所有 8 字节槽位 S，使 *(S) + off = T，|off| <= maxOffset
 *   每个命中的 S 成为下一层的目标，直到 S 落在某个已加载模块内，
 *   此时该 S 就是链的起点： 基址 + (S - 模块基址)，偏移列表反向排列。
 */

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "VLPointerChain.hpp"
#include "VLCore.hpp"

#include <cstring>
#include <cstdio>
#include <map>
#include <set>
#include <unistd.h>
#include <mach/mach.h>
#include <mach/vm_map.h>
#include <mach/vm_region.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <unordered_map>
#include <unordered_set>
#include <algorithm>

namespace vcore {

namespace {

constexpr size_t kChunkSize = 1 << 20;   // 每次读取 1MB

struct Region {
    uint64_t start;
    uint64_t size;
};

struct ModuleInfo {
    uint64_t start;
    uint64_t end;
    uint64_t base;
    std::string name;
};

struct LevelNode {
    uint64_t addr;      // 槽位地址
    int32_t parent;     // 上一层节点下标，-1 表示起点
    int32_t offset;     // 该层偏移
};

std::string imageBasename(const char *p) {
    if (!p) return std::string();
    const char *last = strrchr(p, '/');
    return std::string(last ? last + 1 : p);
}

// proc_regionfilename 在部分 iOS 版本不可用，用弱链接避免启动失败
extern "C" int proc_regionfilename(int pid, uint64_t address, void *buffer,
                                   uint32_t buffersize) __attribute__((weak_import));

// 从 Mach-O 头里取一个可读名字（dyld 名字为空时兜底）
std::string nameFromHeader(const struct mach_header_64 *hdr, uint64_t base) {
    if (!hdr || hdr->magic != MH_MAGIC_64) return std::string();
    const uint8_t *p = (const uint8_t *)hdr + sizeof(struct mach_header_64);
    uint32_t ncmds = hdr->ncmds;
    for (uint32_t c = 0; c < ncmds; c++) {
        const struct load_command *lc = (const struct load_command *)p;
        if (lc->cmdsize == 0) break;
        if (lc->cmd == LC_ID_DYLIB) {
            const struct dylib_command *d = (const struct dylib_command *)lc;
            if (d->dylib.name.offset < lc->cmdsize) {
                const char *nm = (const char *)lc + d->dylib.name.offset;
                std::string base2 = imageBasename(nm);
                if (!base2.empty()) return base2;
            }
        }
        p += lc->cmdsize;
    }
    char buf[32];
    snprintf(buf, sizeof(buf), "anon_0x%llX", (unsigned long long)base);
    return std::string(buf);
}

bool imageRange(const struct mach_header_64 *hdr, intptr_t slide,
                uint64_t *outMin, uint64_t *outMax) {
    if (!hdr) return false;
    uint64_t minAddr = UINT64_MAX, maxAddr = 0;
    const uint8_t *p = (const uint8_t *)hdr + sizeof(struct mach_header_64);
    uint32_t ncmds = hdr->ncmds;
    for (uint32_t c = 0; c < ncmds; c++) {
        const struct load_command *lc = (const struct load_command *)p;
        if (lc->cmdsize == 0) break;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            bool pageZero = (strncmp(seg->segname, "__PAGEZERO", 16) == 0);
            if (seg->vmsize > 0 && !pageZero) {
                uint64_t s2 = seg->vmaddr + slide;
                uint64_t e2 = s2 + seg->vmsize;
                if (s2 < minAddr) minAddr = s2;
                if (e2 > maxAddr) maxAddr = e2;
            }
        }
        p += lc->cmdsize;
    }
    if (maxAddr <= minAddr) return false;
    *outMin = minAddr;
    *outMax = maxAddr;
    return true;
}


// 只把「真正的可执行镜像」当模块：必须以 Mach-O 头开头、含可执行 __TEXT 段、
// 不是 MH_OBJECT。这样 .png/.ttf/.plist 这类被映射进来的数据文件不会混进列表。
bool readTaskBytes(uint64_t addr, void *buf, size_t len) {
    vm_size_t got = 0;
    kern_return_t kr = vm_read_overwrite(mach_task_self(), (vm_address_t)addr, (vm_size_t)len,
                                         (vm_address_t)buf, &got);
    return (kr == KERN_SUCCESS && got == len);
}

bool machOAtAddress(uint64_t base, uint64_t *outStart, uint64_t *outEnd) {
    uint32_t magic = 0;
    if (!readTaskBytes(base, &magic, sizeof(magic))) return false;
    // fat/通用二进制容器不是单个模块，直接排除
    if (magic != MH_MAGIC_64 && magic != MH_CIGAM_64) return false;

    struct mach_header_64 hdr;
    if (!readTaskBytes(base, &hdr, sizeof(hdr))) return false;
    if (hdr.filetype == MH_OBJECT || hdr.filetype == MH_CORE) return false;

    size_t cmdsSize = hdr.sizeofcmds;
    if (cmdsSize == 0 || cmdsSize > 65536) return false;
    std::vector<uint8_t> cmds(cmdsSize);
    if (!readTaskBytes(base + sizeof(hdr), cmds.data(), cmdsSize)) return false;

    bool execText = false;
    uint64_t textStart = 0, textEnd = 0;
    const uint8_t *p = cmds.data();
    const uint8_t *end = p + cmdsSize;
    for (uint32_t c = 0; c < hdr.ncmds && p + sizeof(struct load_command) <= end; c++) {
        const struct load_command *lc = (const struct load_command *)p;
        if (lc->cmdsize < sizeof(struct load_command) || p + lc->cmdsize > end) break;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            const char *nm = seg->segname;
            if (seg->vmsize > 0 && strncmp(nm, "__PAGEZERO", 16) != 0) {
                uint64_t s2 = seg->vmaddr;
                if (c == 0 || s2 < textStart || textStart == 0) textStart = s2;
                if (s2 + seg->vmsize > textEnd) textEnd = s2 + seg->vmsize;
                if (strncmp(nm, "__TEXT", 16) == 0 && (seg->initprot & VM_PROT_EXECUTE)) {
                    execText = true;
                }
            }
        }
        p += lc->cmdsize;
    }
    if (!execText) return false;
    *outStart = textStart;
    *outEnd = textEnd;
    return true;
}

// 数据文件后缀黑名单（即使某个数据段意外可执行也不收）
bool nameLooksDataFile(const std::string &name) {
    static const char *exts[] = {
        ".png", ".jpg", ".jpeg", ".gif", ".webp", ".ttf", ".otf", ".ttc",
        ".plist", ".json", ".xml", ".strings", ".car", ".dat", ".pak",
        ".mp3", ".wav", ".ogg", ".pcm", ".bnk", ".mp4", ".mov"
    };
    std::string lower = name;
    for (auto &c : lower) c = (char)tolower(c);
    for (auto ext : exts) {
        size_t n = strlen(ext);
        if (lower.size() >= n && lower.compare(lower.size() - n, n, ext) == 0) return true;
    }
    return false;
}

bool pathLooksApp(const std::string &path) {
    return path.find("/Bundle/Application/") != std::string::npos ||
           path.find(".app/") != std::string::npos;
}

} // namespace

// ── 1. dyld 镜像表 ────────────────────────────────────────────────
static void collectDyldModules(std::vector<PtrChainModule> &out,
                               std::unordered_set<uint64_t> &seenBase) {
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const struct mach_header_64 *hdr =
            (const struct mach_header_64 *)_dyld_get_image_header(i);
        if (!hdr) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        uint64_t base = (uint64_t)hdr;
        uint64_t minAddr = 0, maxAddr = 0;
        if (!imageRange(hdr, slide, &minAddr, &maxAddr)) continue;
        if (seenBase.count(base)) continue;
        seenBase.insert(base);

        const char *rawPath = _dyld_get_image_name(i);
        struct PtrChainModule m;
        m.path = rawPath ? rawPath : "";
        m.name = rawPath ? imageBasename(rawPath) : std::string();
        if (m.name.empty()) m.name = nameFromHeader(hdr, base);
        m.base = base;
        m.start = minAddr;
        m.end = maxAddr;
        m.isMain = (i == 0);
        m.isApp = pathLooksApp(m.path);
        out.push_back(m);
    }
}

// 单个区域是否是一个 Mach-O 模块；是则填好名字/路径
static bool regionModuleAt(uint64_t addr, vm_size_t size, PtrChainModule *outModule) {
    uint64_t moStart = 0, moEnd = 0;
    if (!machOAtAddress(addr, &moStart, &moEnd)) return false;
    if (!proc_regionfilename) return false;

    char path[1024];
    int n = proc_regionfilename(getpid(), addr, path, sizeof(path));
    if (n <= 0 || !path[0]) return false;

    std::string nm = imageBasename(path);
    if (nm.empty() || nameLooksDataFile(nm)) return false;

    outModule->name = nm;
    outModule->path = std::string(path);
    outModule->base = addr;
    outModule->start = addr;
    outModule->end = addr + size;
    outModule->isMain = false;
    outModule->isApp = pathLooksApp(outModule->path);
    return true;
}

// ── 2. 区域扫描补齐：只有 vm 映射、没有 dyld 名字/条目的模块 ──────
static void collectRegionModules(std::vector<PtrChainModule> &out,
                                 std::unordered_set<uint64_t> &seenBase) {
    if (!proc_regionfilename) return;

    // 同一个文件可能有多段映射，按名字聚合成一个模块
    std::map<std::string, PtrChainModule> byName;
    vm_address_t addr = 0;
    vm_size_t size = 0;
    while (true) {
        vm_region_basic_info_data_64_t info;
        mach_msg_type_number_t infoCount = VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t objectName = MACH_PORT_NULL;
        size = 0;
        kern_return_t kr = vm_region_64(mach_task_self(), &addr, &size,
                                        VM_REGION_BASIC_INFO_64,
                                        (vm_region_info_t)&info, &infoCount,
                                        &objectName);
        if (kr != KERN_SUCCESS || size == 0) break;

        PtrChainModule m;
        if (regionModuleAt((uint64_t)addr, size, &m)) {
            auto it = byName.find(m.name);
            if (it == byName.end()) {
                byName[m.name] = m;
            } else {
                if (m.start < it->second.start) {
                    it->second.start = m.start;
                    it->second.base = m.start;
                }
                if (m.end > it->second.end) it->second.end = m.end;
            }
        }
        addr += size;
        if (addr < (vm_address_t)size) break;
    }

    // 已被 dyld 覆盖（区间重叠或同名）的不重复加入
    for (auto &kv : byName) {
        PtrChainModule &rm = kv.second;
        bool covered = false;
        for (auto &dm : out) {
            if (rm.start < dm.end && dm.start < rm.end) { covered = true; break; }
            if (rm.name == dm.name) { covered = true; break; }
        }
        if (covered || seenBase.count(rm.base)) continue;
        seenBase.insert(rm.base);
        out.push_back(rm);
    }
}

// ── 3. 同名去重（主模块固定首位，其余保留最先出现者） ─────────────
static std::vector<PtrChainModule> dedupModules(std::vector<PtrChainModule> in) {
    std::vector<PtrChainModule> dedup;
    std::unordered_set<std::string> names;
    for (auto &m : in) {
        if (m.name.empty()) continue;
        if (m.isMain) { dedup.insert(dedup.begin(), m); names.insert(m.name); continue; }
        if (names.count(m.name)) continue;
        names.insert(m.name);
        dedup.push_back(m);
    }
    return dedup;
}

std::vector<PtrChainModule> enumerateModules() {
    std::vector<PtrChainModule> out;
    std::unordered_set<uint64_t> seenBase;

    collectDyldModules(out, seenBase);
    collectRegionModules(out, seenBase);

    std::sort(out.begin(), out.end(), [](const PtrChainModule &a, const PtrChainModule &b) {
        if (a.isMain != b.isMain) return a.isMain;
        if (a.isApp != b.isApp) return a.isApp;
        return a.base < b.base;
    });

    return dedupModules(std::move(out));
}

namespace {

std::vector<ModuleInfo> collectModules() {
    std::vector<ModuleInfo> out;
    for (auto &m : enumerateModules()) {
        ModuleInfo mi;
        mi.start = m.start;
        mi.end = m.end;
        mi.base = m.base;
        mi.name = m.name;
        out.push_back(mi);
    }
    return out;
}

const ModuleInfo *moduleContaining(const std::vector<ModuleInfo> &mods,
                                   uint64_t addr) {
    // 模块数量很少（几十到几百），线性扫描即可，且比二分更省事
    for (const auto &m : mods) {
        if (addr >= m.start && addr < m.end) return &m;
    }
    return nullptr;
}

std::vector<Region> collectRegions(bool deep) {
    std::vector<Region> out;
    // 指针槽位大多在可写堆里，只扫只读区会几乎搜不到链，
    // 所以两种模式都包含可写区：快速模式跳过超大映射，深度模式放宽上限。
    const uint64_t fastLimit = 1ULL << 30;     // 1GB
    const uint64_t deepLimit = 8ULL << 30;     // 8GB
    vm_address_t addr = 0;
    vm_size_t size = 0;
    while (true) {
        vm_region_basic_info_data_64_t info;
        mach_msg_type_number_t infoCount = VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t objectName = MACH_PORT_NULL;
        size = 0;
        kern_return_t kr = vm_region_64(mach_task_self(), &addr, &size,
                                        VM_REGION_BASIC_INFO_64,
                                        (vm_region_info_t)&info, &infoCount,
                                        &objectName);
        if (kr != KERN_SUCCESS || size == 0) break;

        int prot = info.protection;
        bool readable = (prot & VM_PROT_READ) != 0;

        if (readable && size > 0) {
            uint64_t limit = deep ? deepLimit : fastLimit;
            if ((uint64_t)size <= limit) {
                out.push_back({(uint64_t)addr, (uint64_t)size});
            }
        }
        addr += size;
        if (addr < (vm_address_t)size) break; // 溢出保护
    }
    return out;
}

// 目标区间索引：page -> 区间下标列表
class IntervalIndex {
public:
    void build(const std::vector<LevelNode> &nodes, uint64_t prevTargetBase,
               uint64_t maxOffset, std::vector<uint64_t> &targets) {
        _pageMap.clear();
        _bounds.clear();
        _lo = UINT64_MAX;
        _hi = 0;
        for (size_t i = 0; i < nodes.size(); i++) {
            uint64_t t = targets[i];
            uint64_t lo = (t > maxOffset) ? (t - maxOffset) : 0;
            uint64_t hi = t + maxOffset;
            _bounds.push_back({lo, hi, (uint32_t)i});
            if (lo < _lo) _lo = lo;
            if (hi > _hi) _hi = hi;
            uint64_t p0 = lo >> 12;
            uint64_t p1 = hi >> 12;
            for (uint64_t pg = p0; pg <= p1 && pg - p0 < 64; pg++) {
                _pageMap[pg].push_back((uint32_t)i);
            }
        }
        (void)prevTargetBase;
    }

    uint64_t lowerBound() const { return _lo; }
    uint64_t upperBound() const { return _hi; }

    // 返回命中的区间下标，未命中返回 -1
    int lookup(uint64_t value) const {
        if (value < _lo || value > _hi) return -1;
        auto it = _pageMap.find(value >> 12);
        if (it == _pageMap.end()) return -1;
        for (uint32_t idx : it->second) {
            const auto &b = _bounds[idx];
            if (value >= b.lo && value <= b.hi) return (int)idx;
        }
        return -1;
    }

private:
    struct Bound {
        uint64_t lo;
        uint64_t hi;
        uint32_t idx;
    };
    std::unordered_map<uint64_t, std::vector<uint32_t>> _pageMap;
    std::vector<Bound> _bounds;
    uint64_t _lo = UINT64_MAX;
    uint64_t _hi = 0;
};

} // namespace

PtrChainScanner::PtrChainScanner() {}

PtrChainScanner::~PtrChainScanner() {}

void PtrChainScanner::cancel() { _cancel.store(true); }

std::vector<PtrChainResult> PtrChainScanner::scan(uint64_t target,
                                                  const PtrChainConfig &cfg,
                                                  const PtrChainProgress &progress) {
    std::vector<PtrChainResult> results;
    std::unordered_set<std::string> chainKeys;
    _scannedBytes = 0;
    if (target == 0) return results;

    int levels = cfg.levels > 0 ? cfg.levels : 1;
    if (levels > 32) levels = 32;
    uint64_t maxOffset = cfg.maxOffset ? cfg.maxOffset : 0x2000;
    size_t perLevel = cfg.nodesPerLevel ? cfg.nodesPerLevel : 50000;
    size_t maxChains = cfg.maxChains ? cfg.maxChains : (size_t)-1; // 0 = 不限制

    std::vector<ModuleInfo> mods = collectModules();
    // 由小到大排序，命中时优先取最外层（最小）的模块，避免被大模块吞掉
    std::sort(mods.begin(), mods.end(), [](const ModuleInfo &a, const ModuleInfo &b) {
        return (a.end - a.start) < (b.end - b.start);
    });
    std::vector<Region> regions = collectRegions(cfg.deep);
    if (regions.empty()) return results;
    uint64_t totalBytes = 0;
    for (const auto &rg : regions) totalBytes += rg.size;
    if (totalBytes == 0) return results;

    std::vector<uint64_t> targets;
    targets.push_back(target);

    std::vector<std::vector<LevelNode>> levelNodes;
    levelNodes.reserve(levels);

    uint8_t *buffer = (uint8_t *)malloc(kChunkSize);
    if (!buffer) return results;

    for (int level = 1; level <= levels; level++) {
        if (_cancel.load()) break;

        std::vector<LevelNode> found;
        std::unordered_set<uint64_t> seen;
        IntervalIndex index;
        index.build(levelNodes.empty() ? std::vector<LevelNode>{{target, -1, 0}}
                                       : levelNodes.back(),
                    target, maxOffset, targets);
        // 注意：上面 build 的 nodes 参数只用于对齐长度，区间实际来自 targets

        if (progress) progress(level, levels, 0.0, results.size(), "start");

        bool hitLimit = false;   // 取消 / 达上限，终止整体扫描
        bool stopLevel = false;  // 本层节点已满，仅停止本层扫描
        size_t doneRegions = 0;
        uint64_t scanned = 0, lastReport = 0;
        for (const Region &rg : regions) {
            if (_cancel.load()) { hitLimit = true; break; }

            uint64_t cursor = rg.start;
            uint64_t end = rg.start + rg.size;
            while (cursor < end) {
                if (_cancel.load()) { hitLimit = true; break; }

                uint64_t remain = end - cursor;
                size_t want = (size_t)std::min<uint64_t>(remain, kChunkSize);
                vm_size_t got = (vm_size_t)want;
                kern_return_t kr = vm_read_overwrite(
                    mach_task_self(), (vm_address_t)cursor, (vm_size_t)want,
                    (vm_address_t)buffer, &got);
                if (kr != KERN_SUCCESS || got < 8) {
                    cursor += want;
                    scanned += want;
                    continue;
                }
                _scannedBytes += got;
                scanned += got;

                uint64_t base = cursor;
                uint64_t limit = cursor + got;
                // 8 字节对齐遍历
                uint64_t p = (base + 7) & ~7ULL;
                for (; p + 8 <= limit; p += 8) {
                    uint64_t value;
                    memcpy(&value, buffer + (p - base), 8);

                    // 指针值预筛（参考 VansonMod / H5GG 的做法）：只保留 48 位地址段内的值，
                    // 直接跳过绝大多数整数 / 浮点数据，扫描快几倍。
                    if (value < 0x100000000ULL || value > 0x800000000000ULL) continue;
                    if (value & 1) continue;
                    if (value < index.lowerBound() || value > index.upperBound()) continue;

                    int hit = index.lookup(value);
                    if (hit < 0) continue;

                    if (seen.find(p) != seen.end()) continue;
                    seen.insert(p);

                    int32_t off = (int32_t)((int64_t)targets[hit] - (int64_t)value);
                    LevelNode node;
                    node.addr = p;
                    node.parent = (int32_t)hit;
                    node.offset = off;
                    found.push_back(node);

                    if (found.size() >= perLevel) { stopLevel = true; break; }
                }
                cursor += got;

                // 每扫 32MB 回调一次：刷新进度、检查取消
                if (progress && scanned - lastReport >= (32ULL << 20)) {
                    lastReport = scanned;
                    if (!progress(level, levels,
                                  totalBytes ? (double)scanned / (double)totalBytes : 0.0,
                                  results.size(), "scan")) {
                        _cancel.store(true);
                        hitLimit = true;
                        break;
                    }
                }
                if (hitLimit || stopLevel) break;
            }
            doneRegions++;
            if (progress && doneRegions % 8 == 0 && !hitLimit && !stopLevel) {
                if (!progress(level, levels,
                              totalBytes ? (double)scanned / (double)totalBytes : 0.0,
                              results.size(), "scan")) {
                    _cancel.store(true);
                    hitLimit = true;
                    break;
                }
            }
            if (hitLimit || stopLevel) break;
        }

        if (progress && !_cancel.load()) {
            progress(level, levels, 1.0, results.size(), "level");
        }

        // 解析本层结果
        std::vector<LevelNode> expandable;
        expandable.reserve(found.size());
        for (const auto &node : found) {
            const ModuleInfo *m = moduleContaining(mods, node.addr);
            if (m) {
                if (!cfg.moduleName.empty() && m->name != cfg.moduleName) {
                    // 不在指定模块内，继续向上回溯
                    expandable.push_back(node);
                    continue;
                }
                PtrChainResult r;
                r.module = m->name;
                r.moduleBase = m->base;
                r.baseOffset = node.addr - m->base;
                r.finalAddress = target;
                r.depth = level;

                // 反向还原偏移：从最后一层往回走
                std::vector<int64_t> rev;
                LevelNode cur = node;
                int li = (int)levelNodes.size() - 1;
                int guard = 0;
                while (guard++ < 64) {
                    rev.push_back((int64_t)cur.offset);
                    if (cur.parent < 0) break;      // 第 1 层，链到此为止
                    if (li < 0) break;              // 上一层就是搜索目标本身
                    const auto &prev = levelNodes[(size_t)li];
                    if (cur.parent >= (int32_t)prev.size()) break;
                    cur = prev[(size_t)cur.parent];
                    li--;
                }
                // 注意：rev 的顺序是「最上层 -> 最下层」，正好等于解析顺序
                // (base+baseOffset) -> +off[0] -> +off[1] ...
                // 之前做了 reverse，导致 depth>=2 的链第一步就用了最底层偏移，
                // 解析出错误地址，列表里全是 (Err)/(Null)/乱码值。
                r.offsets.assign(rev.begin(), rev.end());

                // 落库前实测一遍链：任何一步读不到指针就丢弃，避免把坏链写进列表
                uint64_t walk = (uint64_t)r.moduleBase + r.baseOffset;
                bool valid = true;
                for (int64_t off : r.offsets) {
                    uint64_t ptr = 0;
                    if (walk < 0x10000ULL || !vcore::MemEngine::inst().readMem(walk, &ptr, 8) || ptr == 0) {
                        valid = false;
                        break;
                    }
                    walk = ptr + (uint64_t)off;
                }
                if (!valid || walk != target) continue;

                // 同一模块基址 + 同一串偏移只保留一条，避免重复行
                std::string key = std::to_string(r.moduleBase) + ":" +
                                  std::to_string(r.baseOffset);
                for (int64_t off : r.offsets) key += ":" + std::to_string(off);
                if (!chainKeys.insert(key).second) continue;

                results.push_back(r);
                if (results.size() >= maxChains) { hitLimit = true; break; }
            } else {
                expandable.push_back(node);
            }
        }

        if (hitLimit || _cancel.load()) break;
        if (level == levels) break;

        // 为下一层准备目标
        targets.clear();
        targets.reserve(expandable.size());
        for (const auto &n : expandable) targets.push_back(n.addr);
        if (targets.empty()) break;
        levelNodes.push_back(std::move(expandable));
    }

    free(buffer);
    return results;
}

} // namespace vcore