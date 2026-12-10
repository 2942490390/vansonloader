/**
 * VansonLoader L2.3 - Memory Engine Implementation
 * ObjC 桥接层实现 (简化版：仅内存搜索)
 */

#import "VLMemEngine.h"
#import "../Core/VLMemCore.hpp"
#import <mach-o/dyld.h>
#include <stdio.h>
#include <stdlib.h>

// 浮点显示：先按「能看清」的有效位数排版，再回读校验，
// 若回读与原值不一致则提升到能精确往返的位数。
// float 最短可靠是 7 位有效数字，最坏需 9 位；double 是 15/17。
static NSString *VLFormatFloatValue(float v) {
    char buf[64];
    snprintf(buf, sizeof(buf), "%.7g", v);
    float back = (float)strtod(buf, NULL);
    if (back != v) snprintf(buf, sizeof(buf), "%.9g", v);
    return [NSString stringWithUTF8String:buf];
}

static NSString *VLFormatDoubleValue(double v) {
    char buf[64];
    snprintf(buf, sizeof(buf), "%.15g", v);
    double back = strtod(buf, NULL);
    if (back != v) snprintf(buf, sizeof(buf), "%.17g", v);
    return [NSString stringWithUTF8String:buf];
}
#include <memory>
#include <cmath>


// 判断一个 UTF-8 多字节序列是否合法，返回该字符占用的字节数，0 表示不合法。
// 旧实现只允许 0x20-0x7E 和 >= 0xC0，把 0x80-0xBF 的续字节当成不可见，
// 于是任何中文/emoji 字符串都会在第一个续字节处被截断成空串（"str:" 后面一片空白）。
static NSUInteger VLUTF8SequenceLength(const uint8_t *b, NSUInteger avail) {
    if (avail == 0) return 0;
    uint8_t c = b[0];
    if (c < 0x80) return 1;
    NSUInteger need = 0;
    if (c >= 0xC2 && c <= 0xDF) need = 1;
    else if (c >= 0xE0 && c <= 0xEF) need = 2;
    else if (c >= 0xF0 && c <= 0xF4) need = 3;
    else return 0;                       // 0x80-0xBF 孤立续字节 / 0xC0 0xC1 / 0xF5+ 非法
    if (avail < need + 1) return 0;
    for (NSUInteger i = 1; i <= need; i++) {
        if ((b[i] & 0xC0) != 0x80) return 0;
    }
    // 拒绝过长编码与 UTF-16 代理区
    if (c == 0xE0 && b[1] < 0xA0) return 0;
    if (c == 0xED && b[1] >= 0xA0) return 0;
    if (c == 0xF0 && b[1] < 0x90) return 0;
    if (c == 0xF4 && b[1] > 0x8F) return 0;
    return need + 1;
}

static NSString *VLStringFromVisibleBytes(const uint8_t *bytes, NSUInteger length) {
    if (!bytes || length == 0) return @"";
    NSUInteger len = 0;
    while (len < length) {
        uint8_t b = bytes[len];
        if (b == 0) break;                 // \0 结束
        if (b < 0x20 || b == 0x7F) break;  // 控制字符结束
        if (b < 0x80) { len += 1; continue; }
        NSUInteger n = VLUTF8SequenceLength(bytes + len, length - len);
        if (n == 0) break;
        len += n;
    }
    if (len == 0) return @"";
    NSString *str = [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding];
    if (!str) {   // 极端情况兜底，至少不要把内容吞掉
        str = [[NSString alloc] initWithBytes:bytes length:len encoding:NSISOLatin1StringEncoding];
    }
    return str ?: @"";
}

// 注意：这里的入参可能是 NSNumber（旧版本存的是 NSNumber），
// 直接对它调 stringByTrimmingCharactersInSet: 会抛 unrecognized selector 把 SpringBoard 打崩。
static uint64_t VLParseUnsignedSetting(id text, uint64_t fallback) {
    NSString *str = nil;
    if ([text isKindOfClass:[NSNumber class]]) {
        return [(NSNumber *)text unsignedLongLongValue];
    } else if ([text isKindOfClass:[NSString class]]) {
        str = (NSString *)text;
    } else {
        return fallback;
    }
    NSString *trimmed = [str stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return fallback;

    const char *cstr = [trimmed UTF8String];
    char *end = nullptr;
    unsigned long long parsed = strtoull(cstr, &end, 0);
    if (end == cstr) return fallback;
    return (uint64_t)parsed;
}

static NSString *VLNormalizedGroupRangeText(NSString *text) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0 || [trimmed isEqualToString:@"100"] || [trimmed isEqualToString:@"200"]) {
        return @"0x100";
    }
    return trimmed;
}

static double VLParseDoubleSetting(NSString *text, double fallback) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return fallback;

    const char *cstr = [trimmed UTF8String];
    char *end = nullptr;
    double parsed = strtod(cstr, &end);
    if (end == cstr) return fallback;
    return parsed;
}

@implementation VLLDMemResultItem
@end
@implementation VLLDMemTimelineItem
@end
@implementation VLLDMemWriteUndoItem
@end
@implementation VLLDMemWriteUndoBatch
@end

@interface VLLDMemEngine () {
    std::unique_ptr<vcore::MemCore> _core;
}
@property (nonatomic, copy) NSString *resultFilePath;
@property (nonatomic, strong) NSMutableArray<VLLDMemTimelineItem *> *timeline;
@property (nonatomic, strong) NSMutableArray<VLLDMemWriteUndoItem *> *manualWriteUndoStack;
@property (nonatomic, strong) NSMutableArray<VLLDMemWriteUndoBatch *> *manualWriteUndoBatches;
@property (nonatomic, strong) NSMutableDictionary<NSString *, VLLDMemWriteUndoBatch *> *valueSnapshots;
@end

@implementation VLLDMemEngine

+ (instancetype)shared {
    static VLLDMemEngine *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[VLLDMemEngine alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _core = std::make_unique<vcore::MemCore>();
        
        NSString *tmpDir = NSTemporaryDirectory();
        NSString *pathA = [tmpDir stringByAppendingPathComponent:@"vmem_scan_a.bin"];
        NSString *pathB = [tmpDir stringByAppendingPathComponent:@"vmem_scan_b.bin"];
        _core->setStoragePath([pathA UTF8String], [pathB UTF8String]);
        _resultFilePath = [pathA copy];
        _timeline = [NSMutableArray array];
        _manualWriteUndoStack = [NSMutableArray array];
        _manualWriteUndoBatches = [NSMutableArray array];
        _valueSnapshots = [NSMutableDictionary dictionary];
        
        NSUserDefaults *def = [NSUserDefaults standardUserDefaults];

        NSString *toleranceText = [def objectForKey:@"floatTolerance"];
        _floatTolerance = VLParseDoubleSetting(toleranceText ?: @"0.001", 0.001);
        _core->setFloatTolerance(_floatTolerance);

        NSString *groupRangeText = VLNormalizedGroupRangeText([def objectForKey:@"groupRange"] ?: @"");
        [def setObject:groupRangeText forKey:@"groupRange"];
        _groupSearchRange = VLParseUnsignedSetting(groupRangeText, 0x100);
        _core->setGroupSearchRange(_groupSearchRange);

        // 搜索地址范围（默认 0x100000000 ~ 0x200000000）
        _searchRangeStart = VLParseUnsignedSetting([def objectForKey:@"searchRangeStart"], 0x100000000ULL);
        _searchRangeEnd = VLParseUnsignedSetting([def objectForKey:@"searchRangeEnd"], 0x200000000ULL);
        if (_searchRangeStart < 0x10000ULL) _searchRangeStart = 0x100000000ULL;
        if (_searchRangeEnd <= _searchRangeStart) _searchRangeEnd = _searchRangeStart + 0x10000000ULL;
        _core->setSearchRange(_searchRangeStart, _searchRangeEnd);

        id anchorObj = [def objectForKey:@"groupAnchorMode"];
        _groupAnchorMode = anchorObj ? [def boolForKey:@"groupAnchorMode"] : NO;
        _core->setGroupAnchorMode(_groupAnchorMode);

    }
    return self;
}

- (void)dealloc {
    if (_core) {
        _core->clearResults();
    }
    [self clearTimeline];
    [self clearManualWriteUndo];
    [self clearAllValueSnapshots];
    NSString *tmpDir = NSTemporaryDirectory();
    [[NSFileManager defaultManager] removeItemAtPath:[tmpDir stringByAppendingPathComponent:@"vmem_scan_a.bin"] error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:[tmpDir stringByAppendingPathComponent:@"vmem_scan_b.bin"] error:nil];
}

- (void)initialize {
    static dispatch_once_t initOnce;
    dispatch_once(&initOnce, ^{
        _core->init();
        

    });
}

- (BOOL)isReady {
    return _core && _core->isReady();
}

#pragma mark - 配置

- (void)setFloatTolerance:(double)floatTolerance {
    _floatTolerance = floatTolerance;
    _core->setFloatTolerance(floatTolerance);
}

- (void)setGroupSearchRange:(uint64_t)groupSearchRange {
    _groupSearchRange = groupSearchRange;
    _core->setGroupSearchRange(groupSearchRange);
}

- (void)setSearchRangeStart:(uint64_t)searchRangeStart {
    _searchRangeStart = searchRangeStart;
    if (_searchRangeEnd <= _searchRangeStart) _searchRangeEnd = _searchRangeStart + 0x10000000ULL;
    _core->setSearchRange(_searchRangeStart, _searchRangeEnd);
}

- (void)setSearchRangeEnd:(uint64_t)searchRangeEnd {
    _searchRangeEnd = searchRangeEnd;
    if (_searchRangeEnd <= _searchRangeStart) _searchRangeStart = (_searchRangeEnd > 0x10000000ULL) ? (_searchRangeEnd - 0x10000000ULL) : 0x10000ULL;
    _core->setSearchRange(_searchRangeStart, _searchRangeEnd);
}

- (void)setGroupAnchorMode:(BOOL)groupAnchorMode {
    _groupAnchorMode = groupAnchorMode;
    _core->setGroupAnchorMode(groupAnchorMode);
}

- (void)setResultLimit:(NSUInteger)resultLimit {
    _resultLimit = resultLimit;
    _core->setResultLimit(resultLimit);
}

#pragma mark - 类型转换

static vcore::MemDataType toMemDataType(VMemDataType type) {
    return static_cast<vcore::MemDataType>(type);
}

#pragma mark - 内存搜索

- (void)scanWithMode:(VMemSearchMode)mode
              value:(NSString *)valueStr
               type:(VMemDataType)type
         completion:(void (^)(NSUInteger, NSString *))completion {
    [self scanWithMode:mode
                 value:valueStr
                  type:type
            rangeStart:0
              rangeEnd:0
            completion:completion];
}

- (void)scanWithMode:(VMemSearchMode)mode
              value:(NSString *)valueStr
               type:(VMemDataType)type
         rangeStart:(uint64_t)start
           rangeEnd:(uint64_t)end
         completion:(void (^)(NSUInteger, NSString *))completion {
    
    if (!_core->isReady()) {
        if (completion) completion(0, @"Engine not initialized");
        return;
    }
    
    
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        vcore::MemDataType coreType = toMemDataType(type);
        std::string cValStr = [valueStr UTF8String] ?: "";
        
        self->_core->scan(coreType, cValStr, (int)mode, start, end);
        NSUInteger count = self->_core->getResultCount();
        
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                NSString *msg = count > 0 ? @"Search completed" : @"No results found";
                completion(count, msg);
            }
        });
    });
}

- (void)nextScanWithValue:(NSString *)valueStr
                     type:(VMemDataType)type
               filterMode:(VMemFilterMode)mode
               completion:(void (^)(NSUInteger, NSString *))completion {
    
    if (!_core->isReady()) {
        if (completion) completion(0, @"Engine not initialized");
        return;
    }
    
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        vcore::MemDataType coreType = toMemDataType(type);
        std::string cValStr = [valueStr UTF8String] ?: "";
        
        int searchMode = 6;
        switch (mode) {
            case VMemFilterModeDecreased: searchMode = 0; break;
            case VMemFilterModeIncreased: searchMode = 1; break;
            case VMemFilterModeChanged: searchMode = 5; break;
            case VMemFilterModeUnchanged: searchMode = 6; break;
            default: searchMode = 100; break;
        }
        
        self->_core->nextScan(coreType, cValStr, searchMode);
        NSUInteger count = self->_core->getResultCount();
        
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                NSString *msg = count > 0 ? @"Filter completed" : @"No results found";
                completion(count, msg);
            }
        });
    });
}

- (void)scanNearbyWithValue:(NSString *)valueStr
                       type:(VMemDataType)type
                      range:(uint64_t)range
                 completion:(void (^)(NSUInteger, NSString *))completion {
    
    if (!_core->isReady()) {
        if (completion) completion(0, @"Engine not initialized");
        return;
    }
    
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        vcore::MemDataType coreType = toMemDataType(type);
        std::string cValStr = [valueStr UTF8String] ?: "";
        
        self->_core->scanNearby(coreType, cValStr, range);
        NSUInteger count = self->_core->getResultCount();
        
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                NSString *msg = count > 0 ? @"Nearby search completed" : @"No results found";
                completion(count, msg);
            }
        });
    });
}

- (void)filterResultsWithMode:(VMemFilterMode)mode
                        val1:(NSString *)v1
                        val2:(NSString *)v2
                        type:(VMemDataType)type
                  completion:(void (^)(NSUInteger, NSString *))completion {
    
    if (!_core->isReady()) {
        if (completion) completion(0, @"Engine not initialized");
        return;
    }
    
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        vcore::MemDataType coreType = toMemDataType(type);
        vcore::FilterMode coreMode = static_cast<vcore::FilterMode>(mode);
        std::string s1 = [v1 UTF8String] ?: "";
        std::string s2 = [v2 UTF8String] ?: "";
        
        self->_core->filterResults(coreMode, coreType, s1, s2);
        NSUInteger count = self->_core->getResultCount();
        
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                NSString *msg = count > 0 ? @"Filter completed" : @"No results found";
                completion(count, msg);
            }
        });
    });
}

#pragma mark - 结果管理

- (NSUInteger)resultCount {
    return _core->getResultCount();
}

- (VMemResultItem *)getResultAtIndex:(NSUInteger)index type:(VMemDataType)type {
    if (index >= _core->getResultCount()) return nil;
    
    auto results = _core->getResults(index, 1);
    if (results.empty()) return nil;
    
    auto& cppItem = results[0];
    VMemResultItem *item = [VMemResultItem new];
    item.address = cppItem.address;
    item.type = (VMemDataType)cppItem.type;
    
    size_t sz = vcore::getSizeForType(cppItem.type);
    if (cppItem.type == vcore::MemDataType::String) {
        item.valueStr = [self vl_readStringAt:cppItem.address];
        item.prevValue = @(0);
    } else if (vcore::isFloatType(cppItem.type)) {
        uint8_t valueBuf[8] = {0};
        if (!_core->readMem(cppItem.address, valueBuf, sz)) {
            memcpy(valueBuf, &cppItem.value, sz > 8 ? 8 : sz);
        }
        double val;
        if (sz == 4) {
            float temp;
            memcpy(&temp, valueBuf, 4);
            val = temp;
        } else {
            memcpy(&val, valueBuf, 8);
        }
        item.prevValue = @(val);
        item.valueStr = (sz == 4) ? VLFormatFloatValue((float)val)
                                  : VLFormatDoubleValue(val);
    } else {
        uint8_t valueBuf[8] = {0};
        if (!_core->readMem(cppItem.address, valueBuf, sz)) {
            memcpy(valueBuf, &cppItem.value, sz > 8 ? 8 : sz);
        }
        long long val = 0;
        memcpy(&val, valueBuf, sz > 8 ? 8 : sz);
        item.prevValue = @(val);
        item.valueStr = [NSString stringWithFormat:@"%lld", val];
    }
    
    return item;
}

- (void)removeResultAtIndex:(NSUInteger)index {
    _core->removeResult(index);
}

- (void)clearResults {
    _core->clearResults();
    [self clearTimeline];
    [self clearManualWriteUndo];
}

- (NSString *)timelineSnapshotPath {
    NSString *uuid = [[NSUUID UUID] UUIDString];
    NSString *name = [NSString stringWithFormat:@"vl_timeline_%@.bin", uuid];
    return [NSTemporaryDirectory() stringByAppendingPathComponent:name];
}

- (NSArray<VLLDMemTimelineItem *> *)timelineItems {
    return [self.timeline copy];
}

- (void)trimTimelineIfNeeded {
    const NSUInteger maxItems = 20;
    NSFileManager *fm = [NSFileManager defaultManager];
    while (self.timeline.count > maxItems) {
        VLLDMemTimelineItem *old = self.timeline.lastObject;
        if (old.filePath.length > 0) {
            [fm removeItemAtPath:old.filePath error:nil];
        }
        [self.timeline removeLastObject];
    }
}

- (void)captureTimelineWithTitle:(NSString *)title
                           detail:(NSString *)detail
                         dataType:(VMemDataType)type {
    if (self.resultCount == 0 || self.resultFilePath.length == 0) return;

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:self.resultFilePath]) return;

    NSString *snapPath = [self timelineSnapshotPath];
    if (![fm copyItemAtPath:self.resultFilePath toPath:snapPath error:nil]) return;

    VLLDMemTimelineItem *item = [VLLDMemTimelineItem new];
    item.title = title ?: @"";
    item.detail = detail ?: @"";
    item.filePath = snapPath;
    item.resultCount = self.resultCount;
    item.dataType = type;
    item.date = [NSDate date];
    [self.timeline insertObject:item atIndex:0];
    [self trimTimelineIfNeeded];
}

- (BOOL)restoreTimelineAtIndex:(NSUInteger)index {
    if (index >= self.timeline.count) return NO;
    VLLDMemTimelineItem *item = self.timeline[index];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (item.filePath.length == 0 || ![fm fileExistsAtPath:item.filePath]) return NO;

    NSString *copyPath = [self timelineSnapshotPath];
    if (![fm copyItemAtPath:item.filePath toPath:copyPath error:nil]) return NO;

    BOOL ok = _core->restoreResultsFromFile([copyPath UTF8String], item.resultCount);
    if (!ok) [fm removeItemAtPath:copyPath error:nil];
    return ok;
}

- (BOOL)canRestoreTimelineValuesAtIndex:(NSUInteger)index {
    if (index >= self.timeline.count) return NO;
    NSUInteger count = self.timeline[index].resultCount;
    return count > 0 && count <= 10000 && _core->isReady();
}

- (NSUInteger)restoreTimelineValuesAtIndex:(NSUInteger)index {
    if (![self canRestoreTimelineValuesAtIndex:index]) return 0;
    VLLDMemTimelineItem *item = self.timeline[index];
    if (item.filePath.length == 0 ||
        ![[NSFileManager defaultManager] fileExistsAtPath:item.filePath]) return 0;
    return _core->restoreValuesFromFile([item.filePath UTF8String],
                                        item.resultCount, 10000);
}

- (void)removeTimelineAtIndex:(NSUInteger)index {
    if (index >= self.timeline.count) return;
    VLLDMemTimelineItem *item = self.timeline[index];
    if (item.filePath.length > 0) {
        [[NSFileManager defaultManager] removeItemAtPath:item.filePath error:nil];
    }
    [self.timeline removeObjectAtIndex:index];
}

- (void)clearTimeline {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (VLLDMemTimelineItem *item in self.timeline) {
        if (item.filePath.length > 0) {
            [fm removeItemAtPath:item.filePath error:nil];
        }
    }
    [self.timeline removeAllObjects];
}

- (void)rememberManualWriteUndoAtAddress:(uint64_t)address
                                    type:(VMemDataType)type
                                oldValue:(NSString *)oldValue
                                 oldData:(NSData *)oldData
                                newValue:(NSString *)newValue {
    if (!oldData || oldData.length == 0) return;

    VLLDMemWriteUndoItem *item = [VLLDMemWriteUndoItem new];
    item.address = address;
    item.type = type;
    item.oldValue = oldValue ?: @"";
    item.writtenValue = newValue ?: @"";
    item.oldData = oldData;
    item.date = [NSDate date];
    [self.manualWriteUndoStack insertObject:item atIndex:0];

    const NSUInteger maxItems = 30;
    while (self.manualWriteUndoStack.count > maxItems) {
        [self.manualWriteUndoStack removeLastObject];
    }
}

- (VLLDMemWriteUndoItem *)lastManualWriteUndoForAddress:(uint64_t)address
                                                 type:(VMemDataType)type {
    for (VLLDMemWriteUndoItem *item in self.manualWriteUndoStack) {
        if (item.address == address && item.type == type) return item;
    }
    return nil;
}

- (BOOL)undoLastManualWriteForAddress:(uint64_t)address type:(VMemDataType)type {
    VLLDMemWriteUndoItem *item = [self lastManualWriteUndoForAddress:address type:type];
    if (!item) return NO;
    BOOL ok = [self writeMemory:address data:item.oldData];
    if (ok) [self.manualWriteUndoStack removeObject:item];
    return ok;
}

- (void)clearManualWriteUndo {
    [self.manualWriteUndoStack removeAllObjects];
    [self.manualWriteUndoBatches removeAllObjects];
}

- (NSUInteger)writeSizeForType:(VMemDataType)type
                      oldValue:(NSString *)oldValue
                      newValue:(NSString *)newValue {
    if (type == VMemDataTypeString) {
        NSUInteger oldLen = [oldValue lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        NSUInteger newLen = [newValue lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        return MAX((NSUInteger)1, MAX(oldLen, newLen) + 1);
    }
    return vcore::getSizeForType(toMemDataType(type));
}

- (NSUInteger)performManualBatchWrites:(NSArray<NSDictionary *> *)writes {
    if (writes.count == 0 || !_core->isReady()) return 0;

    VLLDMemWriteUndoBatch *batch = [VLLDMemWriteUndoBatch new];
    batch.items = [NSMutableArray array];
    batch.date = [NSDate date];
    NSMutableSet<NSString *> *captured = [NSMutableSet set];
    NSUInteger successCount = 0;

    for (NSDictionary *write in writes) {
        uint64_t address = [write[@"address"] unsignedLongLongValue];
        VMemDataType type = (VMemDataType)[write[@"type"] unsignedIntegerValue];
        NSString *newValue = write[@"value"];
        if (address == 0 || newValue.length == 0) continue;

        NSString *oldValue = [self readAddress:address type:type] ?: @"";
        NSUInteger size = [self writeSizeForType:type oldValue:oldValue newValue:newValue];
        NSData *oldData = [self readMemory:address length:size];
        if (!oldData) continue;

        if ([self writeAddress:address value:newValue type:type]) {
            successCount++;
            NSString *key = [NSString stringWithFormat:@"%llX-%lu", address,
                                                       (unsigned long)type];
            if (![captured containsObject:key]) {
                VLLDMemWriteUndoItem *item = [VLLDMemWriteUndoItem new];
                item.address = address;
                item.type = type;
                item.oldValue = oldValue;
                item.writtenValue = newValue;
                item.oldData = oldData;
                item.date = batch.date;
                [batch.items addObject:item];
                [captured addObject:key];
            }
        }
    }

    if (batch.items.count > 0) {
        [self.manualWriteUndoBatches insertObject:batch atIndex:0];
        while (self.manualWriteUndoBatches.count > 10)
            [self.manualWriteUndoBatches removeLastObject];
    }
    return successCount;
}

- (BOOL)canUndoLastManualWriteBatch {
    return self.manualWriteUndoBatches.firstObject.items.count > 0;
}

- (NSUInteger)lastManualWriteBatchCount {
    return self.manualWriteUndoBatches.firstObject.items.count;
}

- (NSUInteger)undoLastManualWriteBatch {
    VLLDMemWriteUndoBatch *batch = self.manualWriteUndoBatches.firstObject;
    if (!batch) return 0;

    NSMutableArray<VLLDMemWriteUndoItem *> *failed = [NSMutableArray array];
    NSUInteger restored = 0;
    for (VLLDMemWriteUndoItem *item in [batch.items reverseObjectEnumerator]) {
        if ([self writeMemory:item.address data:item.oldData]) restored++;
        else [failed addObject:item];
    }
    if (failed.count == 0) [self.manualWriteUndoBatches removeObjectAtIndex:0];
    else batch.items = failed;
    return restored;
}

- (NSUInteger)captureValueSnapshotForKey:(NSString *)key
                                    items:(NSArray<NSDictionary *> *)items {
    if (key.length == 0 || items.count == 0 || !_core->isReady()) return 0;

    VLLDMemWriteUndoBatch *snapshot = [VLLDMemWriteUndoBatch new];
    snapshot.items = [NSMutableArray array];
    snapshot.date = [NSDate date];
    NSMutableSet<NSString *> *captured = [NSMutableSet set];

    for (NSDictionary *entry in items) {
        uint64_t address = [entry[@"address"] unsignedLongLongValue];
        VMemDataType type = (VMemDataType)[entry[@"type"] unsignedIntegerValue];
        if (address == 0) continue;

        NSString *identity = [NSString stringWithFormat:@"%llX-%lu", address,
                                                       (unsigned long)type];
        if ([captured containsObject:identity]) continue;

        NSString *value = [self readAddress:address type:type];
        if (!value) continue;
        NSUInteger size = [self writeSizeForType:type oldValue:value newValue:value];
        NSData *data = [self readMemory:address length:size];
        if (!data) continue;

        VLLDMemWriteUndoItem *item = [VLLDMemWriteUndoItem new];
        item.address = address;
        item.type = type;
        item.oldValue = value;
        item.writtenValue = value;
        item.oldData = data;
        item.date = snapshot.date;
        [snapshot.items addObject:item];
        [captured addObject:identity];
    }

    if (snapshot.items.count > 0) self.valueSnapshots[key] = snapshot;
    return snapshot.items.count;
}

- (BOOL)hasValueSnapshotForKey:(NSString *)key {
    return self.valueSnapshots[key].items.count > 0;
}

- (NSUInteger)valueSnapshotCountForKey:(NSString *)key {
    return self.valueSnapshots[key].items.count;
}

- (NSUInteger)restoreValueSnapshotForKey:(NSString *)key {
    VLLDMemWriteUndoBatch *snapshot = self.valueSnapshots[key];
    if (!snapshot) return 0;

    NSUInteger restored = 0;
    for (VLLDMemWriteUndoItem *item in snapshot.items) {
        if ([self writeMemory:item.address data:item.oldData]) restored++;
    }
    return restored;
}

- (void)clearAllValueSnapshots {
    [self.valueSnapshots removeAllObjects];
}

- (NSString *)batchValueFromInput:(NSString *)input
                            index:(NSUInteger)index
                             type:(VMemDataType)type
                             mode:(int)mode {
    if (mode != 1) return input;
    if (type == VMemDataTypeF32 || type == VMemDataTypeF64)
        return [NSString stringWithFormat:@"%g", [input doubleValue] + index];
    return [NSString stringWithFormat:@"%lld", [input longLongValue] + (long long)index];
}

- (void)batchModifyWithValue:(NSString *)value
                       limit:(NSInteger)limit
                        type:(VMemDataType)type
                        mode:(int)mode {
    NSUInteger count = self.resultCount;
    if (limit > 0) count = MIN(count, (NSUInteger)limit);
    if (count <= 10000) {
        NSMutableArray<NSDictionary *> *writes = [NSMutableArray arrayWithCapacity:count];
        for (NSUInteger i = 0; i < count; i++) {
            VLLDMemResultItem *item = [self getResultAtIndex:i type:type];
            if (!item) continue;
            VMemDataType actualType = item.type <= VMemDataTypeF64 ? item.type : type;
            [writes addObject:@{
                @"address": @(item.address),
                @"type": @(actualType),
                @"value": [self batchValueFromInput:value index:i type:actualType mode:mode]
            }];
        }
        [self performManualBatchWrites:writes];
    } else {
        vcore::MemDataType coreType = toMemDataType(type);
        std::string cVal = [value UTF8String] ?: "";
        _core->batchModify(cVal, (int)limit, coreType, mode);
    }
}

#pragma mark - 字符串读取

// 从地址读一段字符串：256 字节整段失败（跨到未映射页）时逐级缩小，
// 避免只因为尾部几字节不可读就把整条结果显示成 (Err) 或空。
- (NSString *)vl_readStringAt:(uint64_t)address {
    if (address < 0x10000) return @"(Null)";
    static const size_t sizes[] = {256, 128, 72, 48, 32, 24, 16, 8, 4};
    uint8_t buf[256];
    for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
        size_t n = sizes[i];
        if (n > sizeof(buf)) continue;
        memset(buf, 0, n);
        if (_core->readMem(address, buf, n)) {
            NSString *str = VLStringFromVisibleBytes(buf, n);
            if (str.length > 0) return str;
        }
    }
    return @"";
}

#pragma mark - 内存读写

- (NSString *)readAddress:(uint64_t)address type:(VMemDataType)type {
    if (address < 0x10000 || address > 0x800000000000ULL) return @"(Null)";
    
    uint8_t buf[8] = {0};
    size_t sz = vcore::getSizeForType(toMemDataType(type));
    
    if (!_core->readMem(address, buf, sz)) return @"(Err)";
    
    switch (type) {
        case VMemDataTypeI8:  return [NSString stringWithFormat:@"%d", *(int8_t*)buf];
        case VMemDataTypeU8:  return [NSString stringWithFormat:@"%u", *(uint8_t*)buf];
        case VMemDataTypeI16: return [NSString stringWithFormat:@"%d", *(int16_t*)buf];
        case VMemDataTypeU16: return [NSString stringWithFormat:@"%u", *(uint16_t*)buf];
        case VMemDataTypeI32: return [NSString stringWithFormat:@"%d", *(int32_t*)buf];
        case VMemDataTypeU32: return [NSString stringWithFormat:@"%u", *(uint32_t*)buf];
        case VMemDataTypeI64: return [NSString stringWithFormat:@"%lld", *(int64_t*)buf];
        case VMemDataTypeU64: return [NSString stringWithFormat:@"%llu", *(uint64_t*)buf];
        case VMemDataTypeF32: return VLFormatFloatValue(*(float*)buf);
        case VMemDataTypeF64: return VLFormatDoubleValue(*(double*)buf);
        case VMemDataTypeString:
            return [self vl_readStringAt:address];
        default: return @"?";
    }
}

- (BOOL)writeAddress:(uint64_t)address value:(NSString *)value type:(VMemDataType)type {
    if (!value || value.length == 0) return NO;
    if (address < 0x10000 || address > 0x800000000000ULL) return NO;
    
    uint8_t buf[8] = {0};
    size_t sz = vcore::getSizeForType(toMemDataType(type));
    
    switch (type) {
        case VMemDataTypeI8:  { int8_t v = [value intValue]; memcpy(buf, &v, 1); break; }
        case VMemDataTypeU8:  { uint8_t v = [value intValue]; memcpy(buf, &v, 1); break; }
        case VMemDataTypeI16: { int16_t v = [value intValue]; memcpy(buf, &v, 2); break; }
        case VMemDataTypeU16: { uint16_t v = [value intValue]; memcpy(buf, &v, 2); break; }
        case VMemDataTypeI32: { int32_t v = [value intValue]; memcpy(buf, &v, 4); break; }
        case VMemDataTypeU32: { uint32_t v = (uint32_t)[value longLongValue]; memcpy(buf, &v, 4); break; }
        case VMemDataTypeI64: { int64_t v = [value longLongValue]; memcpy(buf, &v, 8); break; }
        case VMemDataTypeU64: { uint64_t v = strtoull([value UTF8String], NULL, 10); memcpy(buf, &v, 8); break; }
        case VMemDataTypeF32: { float v = [value floatValue]; memcpy(buf, &v, 4); break; }
        case VMemDataTypeF64: { double v = [value doubleValue]; memcpy(buf, &v, 8); break; }
        case VMemDataTypeString: {
            const char *cstr = [value UTF8String];
            size_t len = strlen(cstr);
            return _core->writeMem(address, cstr, len);
        }
        default: return NO;
    }
    
    return _core->writeMem(address, buf, sz);
}

- (NSData *)readMemory:(uint64_t)address length:(size_t)length {
    if (address == 0 || length == 0) return nil;
    
    void *buffer = malloc(length);
    if (!buffer) return nil;
    
    if (_core->readMem(address, buffer, length)) {
        return [NSData dataWithBytesNoCopy:buffer length:length freeWhenDone:YES];
    }
    
    free(buffer);
    return nil;
}

- (BOOL)writeMemory:(uint64_t)address data:(NSData *)data {
    if (address == 0 || !data || data.length == 0) return NO;
    return _core->writeMem(address, data.bytes, data.length);
}

#pragma mark - 特征码搜索

- (void)scanSignature:(NSString *)signature
           rangeStart:(uint64_t)start
             rangeEnd:(uint64_t)end
           completion:(void (^)(NSArray<VMemResultItem *> *))completion {
    
    if (!_core->isReady() || !signature || signature.length == 0) {
        if (completion) completion(@[]);
        return;
    }
    
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        auto results = self->_core->scanSignature([signature UTF8String], start, end);
        
        NSMutableArray<VMemResultItem *> *items = [NSMutableArray array];
        for (const auto& res : results) {
            VMemResultItem *item = [VMemResultItem new];
            item.address = res.address;
            item.type = VMemDataTypeI8;
            [items addObject:item];
        }
        
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(items);
        });
    });
}

#pragma mark - 快速模糊搜索

- (void)fastFuzzyInitWithCompletion:(void (^)(BOOL, NSString *, NSUInteger))completion {
    if (!_core->isReady()) {
        if (completion) completion(NO, @"Engine not initialized", 0);
        return;
    }
    
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        self->_core->fastFuzzyInit();
        NSUInteger count = self->_core->getFastFuzzyAddressCount();
        
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                completion(YES, @"Snapshot created", count);
            }
        });
    });
}

- (BOOL)hasFastFuzzySnapshot {
    return _core->hasFastFuzzySnapshot();
}

- (void)fastFuzzyFilterWithMode:(VMemFilterMode)mode
                           type:(VMemDataType)type
                     completion:(void (^)(NSUInteger, NSString *))completion {
    
    if (!_core->isReady()) {
        if (completion) completion(0, @"Engine not initialized");
        return;
    }
    
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        vcore::MemDataType coreType = toMemDataType(type);
        
        // 映射ObjC层的VMemFilterMode到C++层的filterMode
        // C++层: 0=变小, 1=变大, 5=变化, 6=无变化
        // ObjC层: VMemFilterModeIncreased=3, VMemFilterModeDecreased=4, VMemFilterModeChanged=5, VMemFilterModeUnchanged=6
        int filterMode = 5; // 默认变化
        switch (mode) {
            case VMemFilterModeDecreased: filterMode = 0; break;  // 变小
            case VMemFilterModeIncreased: filterMode = 1; break;  // 变大
            case VMemFilterModeChanged:   filterMode = 5; break;  // 变化
            case VMemFilterModeUnchanged: filterMode = 6; break;  // 无变化
            default: filterMode = 5; break;
        }
        
        self->_core->fastFuzzyFilter(coreType, filterMode, 0, 0);
        NSUInteger count = self->_core->getResultCount();
        NSString *tmpDir = NSTemporaryDirectory();
        self.resultFilePath =
            count > 0 ? [tmpDir stringByAppendingPathComponent:@"vmem_scan_a.bin"] : nil;
        
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                NSString *msg = count > 0 ? @"Filter completed" : @"No results found";
                completion(count, msg);
            }
        });
    });
}

- (void)clearFastFuzzySnapshot {
    _core->clearFastFuzzySnapshot();
}

#pragma mark - 快照

- (void)takeSnapshot {
    _core->takeSnapshot(512 * 1024 * 1024);
}

- (void)clearSnapshot {
    _core->clearSnapshot();
}

- (void)saveBaselineSnapshot {
    _core->saveBaselineSnapshot();
}

- (void)clearBaselineSnapshot {
    _core->clearBaselineSnapshot();
}

- (BOOL)hasBaselineSnapshot {
    return _core->hasBaselineSnapshot();
}

@end
