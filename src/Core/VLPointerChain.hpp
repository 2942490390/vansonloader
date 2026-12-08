/**
 * VansonLoader - 指针链搜索引擎
 * 从目标地址反向逐层扫描，找出指向它的指针槽位，直到命中模块基址，
 * 得到 "模块 + 基址偏移 + 偏移列表" 形式的指针链。
 */

#ifndef VLPointerChain_hpp
#define VLPointerChain_hpp

#include <atomic>
#include <cstdint>
#include <functional>
#include <string>
#include <vector>

namespace vcore {

struct PtrChainConfig {
    int levels = 4;              // 级数：最多回溯多少层
    uint64_t maxOffset = 0x2000; // 偏移 HEX：每层允许的最大偏移
    size_t nodesPerLevel = 50000;// 每层节点：单层最多保留多少个候选
    bool deep = false;           // false=快速(只扫只读区域) true=深度(全部可读)
    size_t maxChains = 50000;    // 最多保存多少条链
    std::string moduleName;      // 空 = 全部内存模块
};

// 模块条目：用于「扫描范围」列表与引擎的基址判定
struct PtrChainModule {
    std::string name;      // 展示名（basename）
    std::string path;      // 完整路径，可能为空
    uint64_t base = 0;     // 镜像基址（对应 header 地址）
    uint64_t start = 0;    // 覆盖区间起点
    uint64_t end = 0;      // 覆盖区间终点
    bool isMain = false;   // 主可执行文件
    bool isApp = false;    // 位于 app bundle 内
};

// 枚举当前进程的全部模块。
// 同时使用 dyld 镜像表与 vm_region + proc_regionfilename，
// 后者能补上 dyld 名字为空（共享缓存/被注入的镜像）以及只有区域没有镜像信息的模块。
std::vector<PtrChainModule> enumerateModules();

struct PtrChainResult {
    std::string module;          // 模块名
    uint64_t moduleBase = 0;     // 模块基址
    uint64_t baseOffset = 0;     // 基址偏移
    std::vector<int64_t> offsets;// 依次偏移
    uint64_t finalAddress = 0;   // 目标地址
    int depth = 0;               // 实际层数
};

// 进度回调：level 当前层(1 起)，levels 总层数，pct 当前层进度 0~1，
// found 已找到链数，stage 文本。返回 false 表示取消。
typedef std::function<bool(int level, int levels, double pct, size_t found,
                           const char *stage)> PtrChainProgress;

class PtrChainScanner {
public:
    PtrChainScanner();
    ~PtrChainScanner();

    // 执行搜索（阻塞，需在后台线程调用）
    std::vector<PtrChainResult> scan(uint64_t target, const PtrChainConfig &cfg,
                                     const PtrChainProgress &progress);

    // 从任意线程请求取消
    void cancel();
    bool cancelled() const { return _cancel.load(); }

    // 扫描到的可读区域字节数（用于 UI 提示）
    uint64_t lastScannedBytes() const { return _scannedBytes; }

private:
    std::atomic<bool> _cancel{false};
    uint64_t _scannedBytes = 0;
};

} // namespace vcore

#endif /* VLPointerChain_hpp */