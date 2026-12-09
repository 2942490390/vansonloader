/**
 * VansonLoader L2.3 - ARM64 Disassembler
 * 主引擎：Capstone（随源码内置，仅开启 AArch64）；
 * 兜底：内置轻量手写解码器（Capstone 初始化失败 / 指令被跳过的时候使用）。
 */

#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <vector>
#include <unordered_map>
#include <mutex>
#include <cstdio>
#include <cstring>

#include "VLDisasm.hpp"
#include "VLCore.hpp"
#include <capstone/capstone.h>

namespace vcore {

// =====================================================================
// 手写解码器（兜底，覆盖最常见的控制流 / 算术指令）
// =====================================================================

static const char *xreg(uint32_t r, bool is64) {
    static const char *x[] = {
        "X0","X1","X2","X3","X4","X5","X6","X7",
        "X8","X9","X10","X11","X12","X13","X14","X15",
        "X16","X17","X18","X19","X20","X21","X22","X23",
        "X24","X25","X26","X27","X28","X29","X30","XZR"
    };
    static const char *w[] = {
        "W0","W1","W2","W3","W4","W5","W6","W7",
        "W8","W9","W10","W11","W12","W13","W14","W15",
        "W16","W17","W18","W19","W20","W21","W22","W23",
        "W24","W25","W26","W27","W28","W29","W30","WZR"
    };
    if (r > 31) r = 31;
    return is64 ? x[r] : w[r];
}

static const char *spreg(uint32_t r, bool is64) {
    if (r == 31) return is64 ? "SP" : "WSP";
    return xreg(r, is64);
}

static int64_t signExtend(uint64_t val, uint32_t bits) {
    uint64_t mask = 1ULL << (bits - 1);
    return (int64_t)((val ^ mask) - mask);
}

std::string disasmOne(uint32_t insn, uint64_t pc) {
    char buf[128];

    if (insn == 0xD503201F) return "NOP";

    if ((insn & 0xFFFFFC1F) == 0xD65F0000) {
        uint32_t rn = (insn >> 5) & 0x1F;
        if (rn == 30) return "RET";
        snprintf(buf, sizeof(buf), "RET %s", xreg(rn, true));
        return buf;
    }
    if ((insn & 0xFFFFFC1F) == 0xD61F0000) {
        uint32_t rn = (insn >> 5) & 0x1F;
        snprintf(buf, sizeof(buf), "BR %s", xreg(rn, true));
        return buf;
    }
    if ((insn & 0xFFFFFC1F) == 0xD63F0000) {
        uint32_t rn = (insn >> 5) & 0x1F;
        snprintf(buf, sizeof(buf), "BLR %s", xreg(rn, true));
        return buf;
    }
    if ((insn & 0xFC000000) == 0x14000000) {
        int64_t off = signExtend(insn & 0x3FFFFFF, 26) * 4;
        snprintf(buf, sizeof(buf), "B 0x%llX", (unsigned long long)(pc + off));
        return buf;
    }
    if ((insn & 0xFC000000) == 0x94000000) {
        int64_t off = signExtend(insn & 0x3FFFFFF, 26) * 4;
        snprintf(buf, sizeof(buf), "BL 0x%llX", (unsigned long long)(pc + off));
        return buf;
    }
    if ((insn & 0xFF000010) == 0x54000000) {
        static const char *conds[] = {
            "EQ","NE","CS","CC","MI","PL","VS","VC",
            "HI","LS","GE","LT","GT","LE","AL","NV"
        };
        uint32_t cond = insn & 0xF;
        int64_t off = signExtend((insn >> 5) & 0x7FFFF, 19) * 4;
        snprintf(buf, sizeof(buf), "B.%s 0x%llX", conds[cond],
                 (unsigned long long)(pc + off));
        return buf;
    }
    if ((insn & 0x7E000000) == 0x34000000) {
        bool is64 = (insn >> 31) & 1;
        bool isNZ = (insn >> 24) & 1;
        uint32_t rt = insn & 0x1F;
        int64_t off = signExtend((insn >> 5) & 0x7FFFF, 19) * 4;
        snprintf(buf, sizeof(buf), "%s %s, 0x%llX",
                 isNZ ? "CBNZ" : "CBZ", xreg(rt, is64),
                 (unsigned long long)(pc + off));
        return buf;
    }
    if ((insn & 0x7E000000) == 0x36000000) {
        bool isNZ = (insn >> 24) & 1;
        uint32_t b5 = (insn >> 31) & 1;
        uint32_t b40 = (insn >> 19) & 0x1F;
        uint32_t bit = (b5 << 5) | b40;
        uint32_t rt = insn & 0x1F;
        int64_t off = signExtend((insn >> 5) & 0x3FFF, 14) * 4;
        snprintf(buf, sizeof(buf), "%s %s, #%u, 0x%llX",
                 isNZ ? "TBNZ" : "TBZ", xreg(rt, b5),
                 bit, (unsigned long long)(pc + off));
        return buf;
    }
    if ((insn & 0xFFE0001F) == 0xD4000001) {
        uint32_t imm = (insn >> 5) & 0xFFFF;
        snprintf(buf, sizeof(buf), "SVC #0x%X", imm);
        return buf;
    }
    if ((insn & 0x1F800000) == 0x12800000) {
        bool is64 = (insn >> 31) & 1;
        uint32_t opc = (insn >> 29) & 0x3;
        uint32_t hw = (insn >> 21) & 0x3;
        uint32_t imm16 = (insn >> 5) & 0xFFFF;
        uint32_t rd = insn & 0x1F;
        const char *op = (opc == 0) ? "MOVN" : (opc == 2) ? "MOVZ" : "MOVK";
        if (hw == 0 && opc == 2) {
            snprintf(buf, sizeof(buf), "MOV %s, #0x%X", xreg(rd, is64), imm16);
        } else {
            snprintf(buf, sizeof(buf), "%s %s, #0x%X, LSL #%u",
                     op, xreg(rd, is64), imm16, hw * 16);
        }
        return buf;
    }
    if ((insn & 0x9F000000) == 0x90000000) {
        uint32_t rd = insn & 0x1F;
        uint32_t immlo = (insn >> 29) & 0x3;
        uint32_t immhi = (insn >> 5) & 0x7FFFF;
        int64_t imm = signExtend(((uint64_t)immhi << 2) | immlo, 21) << 12;
        uint64_t target = (pc & ~0xFFFULL) + imm;
        snprintf(buf, sizeof(buf), "ADRP %s, 0x%llX", xreg(rd, true),
                 (unsigned long long)target);
        return buf;
    }
    if ((insn & 0x9F000000) == 0x10000000) {
        uint32_t rd = insn & 0x1F;
        uint32_t immlo = (insn >> 29) & 0x3;
        uint32_t immhi = (insn >> 5) & 0x7FFFF;
        int64_t imm = signExtend(((uint64_t)immhi << 2) | immlo, 21);
        snprintf(buf, sizeof(buf), "ADR %s, 0x%llX", xreg(rd, true),
                 (unsigned long long)(pc + imm));
        return buf;
    }
    if ((insn & 0x1F000000) == 0x11000000) {
        bool is64 = (insn >> 31) & 1;
        bool isSub = (insn >> 30) & 1;
        bool setFlags = (insn >> 29) & 1;
        uint32_t sh = (insn >> 22) & 1;
        uint32_t imm12 = (insn >> 10) & 0xFFF;
        uint32_t rn = (insn >> 5) & 0x1F;
        uint32_t rd = insn & 0x1F;
        const char *op;
        if (setFlags && isSub && rd == 31) op = "CMP";
        else if (setFlags && !isSub && rd == 31) op = "CMN";
        else op = isSub ? (setFlags ? "SUBS" : "SUB") : (setFlags ? "ADDS" : "ADD");

        if ((rd == 31 && setFlags) || (rn == 31 && !setFlags)) {
            if (setFlags) {
                snprintf(buf, sizeof(buf), "%s %s, #0x%X%s", op,
                         spreg(rn, is64), imm12, sh ? ", LSL #12" : "");
            } else {
                snprintf(buf, sizeof(buf), "%s %s, %s, #0x%X%s", op,
                         spreg(rd, is64), spreg(rn, is64), imm12,
                         sh ? ", LSL #12" : "");
            }
        } else {
            snprintf(buf, sizeof(buf), "%s %s, %s, #0x%X%s", op,
                     xreg(rd, is64), spreg(rn, is64), imm12,
                     sh ? ", LSL #12" : "");
        }
        return buf;
    }
    if ((insn & 0x3B200C00) == 0x39000000) {
        uint32_t size = (insn >> 30) & 0x3;
        bool isLoad = (insn >> 22) & 1;
        uint32_t imm12 = (insn >> 10) & 0xFFF;
        uint32_t rn = (insn >> 5) & 0x1F;
        uint32_t rt = insn & 0x1F;
        uint32_t scale = size;
        uint64_t offset = (uint64_t)imm12 << scale;

        const char *op;
        if (isLoad) {
            switch (size) {
                case 0: op = "LDRB"; break;
                case 1: op = "LDRH"; break;
                case 2: op = "LDR"; break;
                default: op = "LDR"; break;
            }
        } else {
            switch (size) {
                case 0: op = "STRB"; break;
                case 1: op = "STRH"; break;
                case 2: op = "STR"; break;
                default: op = "STR"; break;
            }
        }
        bool regIs64 = (size == 3);
        if (offset == 0) {
            snprintf(buf, sizeof(buf), "%s %s, [%s]", op,
                     xreg(rt, regIs64), spreg(rn, true));
        } else {
            snprintf(buf, sizeof(buf), "%s %s, [%s, #0x%llX]", op,
                     xreg(rt, regIs64), spreg(rn, true),
                     (unsigned long long)offset);
        }
        return buf;
    }
    if ((insn & 0x3E000000) == 0x28000000 ||
        (insn & 0x3E000000) == 0x2C000000) {
        bool is64 = (insn >> 31) & 1;
        bool isLoad = (insn >> 22) & 1;
        int32_t imm7 = (int32_t)signExtend((insn >> 15) & 0x7F, 7);
        uint32_t rt2 = (insn >> 10) & 0x1F;
        uint32_t rn = (insn >> 5) & 0x1F;
        uint32_t rt = insn & 0x1F;
        int32_t offset = imm7 * (is64 ? 8 : 4);
        const char *op = isLoad ? "LDP" : "STP";

        if (offset == 0) {
            snprintf(buf, sizeof(buf), "%s %s, %s, [%s]", op,
                     xreg(rt, is64), xreg(rt2, is64), spreg(rn, true));
        } else {
            snprintf(buf, sizeof(buf), "%s %s, %s, [%s, #%d]", op,
                     xreg(rt, is64), xreg(rt2, is64), spreg(rn, true), offset);
        }
        return buf;
    }
    if ((insn & 0x1F000000) == 0x0A000000) {
        bool is64 = (insn >> 31) & 1;
        uint32_t opc = (insn >> 29) & 0x3;
        bool N = (insn >> 21) & 1;
        uint32_t shift = (insn >> 22) & 0x3;
        uint32_t rm = (insn >> 16) & 0x1F;
        uint32_t imm6 = (insn >> 10) & 0x3F;
        uint32_t rn = (insn >> 5) & 0x1F;
        uint32_t rd = insn & 0x1F;
        const char *op;
        if (opc == 0 && !N) op = "AND";
        else if (opc == 0 && N) op = "BIC";
        else if (opc == 1 && !N) op = "ORR";
        else if (opc == 1 && N) op = "ORN";
        else if (opc == 2 && !N) op = "EOR";
        else if (opc == 2 && N) op = "EON";
        else if (opc == 3 && !N) op = "ANDS";
        else op = "BICS";
        if (opc == 1 && !N && rn == 31 && imm6 == 0) {
            snprintf(buf, sizeof(buf), "MOV %s, %s", xreg(rd, is64), xreg(rm, is64));
            return buf;
        }
        if (imm6 == 0) {
            snprintf(buf, sizeof(buf), "%s %s, %s, %s", op,
                     xreg(rd, is64), xreg(rn, is64), xreg(rm, is64));
        } else {
            static const char *shifts[] = {"LSL","LSR","ASR","ROR"};
            snprintf(buf, sizeof(buf), "%s %s, %s, %s, %s #%u", op,
                     xreg(rd, is64), xreg(rn, is64), xreg(rm, is64),
                     shifts[shift], imm6);
        }
        return buf;
    }
    if ((insn & 0x1F200000) == 0x0B000000) {
        bool is64 = (insn >> 31) & 1;
        bool isSub = (insn >> 30) & 1;
        bool setFlags = (insn >> 29) & 1;
        uint32_t rm = (insn >> 16) & 0x1F;
        uint32_t imm6 = (insn >> 10) & 0x3F;
        uint32_t rn = (insn >> 5) & 0x1F;
        uint32_t rd = insn & 0x1F;
        const char *op;
        if (setFlags && isSub && rd == 31) op = "CMP";
        else if (setFlags && !isSub) op = "ADDS";
        else if (isSub && setFlags) op = "SUBS";
        else op = isSub ? "SUB" : "ADD";

        if (rd == 31 && setFlags) {
            if (imm6 == 0) {
                snprintf(buf, sizeof(buf), "%s %s, %s", op,
                         xreg(rn, is64), xreg(rm, is64));
            } else {
                static const char *shifts[] = {"LSL","LSR","ASR","?"};
                snprintf(buf, sizeof(buf), "%s %s, %s, %s #%u", op,
                         xreg(rn, is64), xreg(rm, is64), shifts[0], imm6);
            }
        } else if (imm6 == 0) {
            snprintf(buf, sizeof(buf), "%s %s, %s, %s", op,
                     xreg(rd, is64), xreg(rn, is64), xreg(rm, is64));
        } else {
            static const char *shifts[] = {"LSL","LSR","ASR","?"};
            snprintf(buf, sizeof(buf), "%s %s, %s, %s, %s #%u", op,
                     xreg(rd, is64), xreg(rn, is64), xreg(rm, is64),
                     shifts[0], imm6);
        }
        return buf;
    }
    if ((insn & 0xFFF00000) == 0xD5300000) {
        uint32_t rt = insn & 0x1F;
        snprintf(buf, sizeof(buf), "MRS %s, S%u_%u_C%u_C%u_%u", xreg(rt, true),
                 (insn >> 19) & 1, (insn >> 16) & 7,
                 (insn >> 12) & 0xF, (insn >> 8) & 0xF, (insn >> 5) & 7);
        return buf;
    }
    if ((insn & 0xFFF00000) == 0xD5100000) {
        uint32_t rt = insn & 0x1F;
        snprintf(buf, sizeof(buf), "MSR S%u_%u_C%u_C%u_%u, %s",
                 (insn >> 19) & 1, (insn >> 16) & 7,
                 (insn >> 12) & 0xF, (insn >> 8) & 0xF, (insn >> 5) & 7,
                 xreg(rt, true));
        return buf;
    }
    if ((insn & 0x1FE00000) == 0x1A800000) {
        bool is64 = (insn >> 31) & 1;
        uint32_t op2 = (insn >> 10) & 1;
        uint32_t o2 = (insn >> 30) & 1;
        uint32_t rm = (insn >> 16) & 0x1F;
        uint32_t cond = (insn >> 12) & 0xF;
        uint32_t rn = (insn >> 5) & 0x1F;
        uint32_t rd = insn & 0x1F;
        static const char *conds[] = {
            "EQ","NE","CS","CC","MI","PL","VS","VC",
            "HI","LS","GE","LT","GT","LE","AL","NV"
        };
        const char *op;
        if (!o2 && !op2) op = "CSEL";
        else if (!o2 && op2) op = "CSINC";
        else if (o2 && !op2) op = "CSINV";
        else op = "CSNEG";
        snprintf(buf, sizeof(buf), "%s %s, %s, %s, %s", op,
                 xreg(rd, is64), xreg(rn, is64), xreg(rm, is64), conds[cond]);
        return buf;
    }
    if ((insn & 0x1FE08000) == 0x1B000000) {
        bool is64 = (insn >> 31) & 1;
        bool isSub = (insn >> 15) & 1;
        uint32_t rm = (insn >> 16) & 0x1F;
        uint32_t ra = (insn >> 10) & 0x1F;
        uint32_t rn = (insn >> 5) & 0x1F;
        uint32_t rd = insn & 0x1F;
        if (ra == 31 && !isSub) {
            snprintf(buf, sizeof(buf), "MUL %s, %s, %s",
                     xreg(rd, is64), xreg(rn, is64), xreg(rm, is64));
        } else {
            snprintf(buf, sizeof(buf), "%s %s, %s, %s, %s",
                     isSub ? "MSUB" : "MADD",
                     xreg(rd, is64), xreg(rn, is64), xreg(rm, is64), xreg(ra, is64));
        }
        return buf;
    }

    snprintf(buf, sizeof(buf), ".inst 0x%08X", insn);
    return buf;
}

// =====================================================================
// Capstone 引擎（主路径）
// =====================================================================

static csh g_csHandle = 0;
static bool g_csTried = false;
static std::mutex g_csMutex;

static bool csReady() {
    if (g_csTried) return g_csHandle != 0;
    g_csTried = true;
    if (cs_open(CS_ARCH_ARM64, CS_MODE_ARM, &g_csHandle) != CS_ERR_OK) {
        g_csHandle = 0;
        return false;
    }
    return true;
}

// 反汇编一段连续代码，结果按地址存入 map；失败时 map 为空，调用方走兜底。
static void csDisasmRange(uint64_t startAddr, const uint8_t *buf, size_t len,
                          std::unordered_map<uint64_t, std::string> &out) {
    if (buf == nullptr || len == 0) return;
    std::lock_guard<std::mutex> lock(g_csMutex);
    if (!csReady()) return;

    cs_insn *insns = nullptr;
    size_t count = cs_disasm(g_csHandle, buf, len, startAddr, 0, &insns);
    if (count == 0 || insns == nullptr) return;

    for (size_t i = 0; i < count; i++) {
        const cs_insn &in = insns[i];
        std::string s;
        if (in.mnemonic[0]) s = in.mnemonic;
        if (in.op_str[0]) {
            if (!s.empty()) s += " ";
            s += in.op_str;
        }
        if (!s.empty()) out[in.address] = s;
    }
    cs_free(insns, count);
}

static uint32_t rd32LE(const uint8_t *b) {
    return (uint32_t)b[0] |
           ((uint32_t)b[1] << 8) |
           ((uint32_t)b[2] << 16) |
           ((uint32_t)b[3] << 24);
}

static std::string fillHex(uint32_t opcode) {
    char hex[12];
    snprintf(hex, sizeof(hex), "%02X%02X%02X%02X",
             opcode & 0xFF, (opcode >> 8) & 0xFF,
             (opcode >> 16) & 0xFF, (opcode >> 24) & 0xFF);
    return std::string(hex);
}

// ARM64 指令固定 4 字节对齐；入口地址先向下对齐到 0/4/8/C。
static inline uint64_t alignInsn(uint64_t addr) { return addr & ~3ULL; }

std::vector<DisasmLine> disassemble(uint64_t addr, uint32_t countBefore,
                                     uint32_t countAfter, uint64_t imageBase) {
    std::vector<DisasmLine> lines;

    uint64_t aligned = alignInsn(addr);
    uint64_t startAddr = aligned >= (uint64_t)countBefore * 4
                             ? aligned - (uint64_t)countBefore * 4
                             : aligned;
    uint32_t totalCount = countBefore + 1 + countAfter;
    size_t byteLen = (size_t)totalCount * 4;

    std::vector<uint8_t> buf(byteLen, 0);
    bool readOk = MemEngine::inst().readMem(startAddr, buf.data(), byteLen);

    std::unordered_map<uint64_t, std::string> csMap;
    if (readOk) csDisasmRange(startAddr, buf.data(), byteLen, csMap);

    for (uint32_t i = 0; i < totalCount; i++) {
        uint64_t curAddr = startAddr + (uint64_t)i * 4;
        DisasmLine line{};
        line.address = curAddr;
        line.offset = (imageBase != 0) ? (curAddr - imageBase) : curAddr;
        line.isPC = (curAddr == aligned);

        if (readOk) {
            uint32_t opcode = rd32LE(buf.data() + i * 4);
            line.opcode = opcode;
            line.hexStr = fillHex(opcode);

            auto it = csMap.find(curAddr);
            if (it != csMap.end()) {
                line.mnemonic = it->second;
            } else {
                line.mnemonic = disasmOne(opcode, curAddr);
            }
        } else {
            line.opcode = 0;
            line.hexStr = "????????";
            line.mnemonic = "???";
        }
        lines.push_back(line);
    }
    return lines;
}

// ── Prologue / Epilogue detection ──

static bool isARM64Prologue(uint32_t insn) {
    if ((insn & 0xFFE07FFF) == 0xA9807BFD) return true;
    if ((insn & 0xFFC07FFF) == 0xA9007BFD) return true;
    if ((insn & 0xFF0003FF) == 0xD10003FF) return true;
    if (insn == 0xD503237F) return true; // PACIBSP
    return false;
}

static bool isARM64Epilogue(uint32_t insn) {
    if ((insn & 0xFFFFFC1F) == 0xD65F0000) return true;
    if (insn == 0xD65F0FFF || insn == 0xD65F0BFF) return true;
    return false;
}

std::vector<DisasmLine> disassembleFunction(uint64_t pc, uint64_t imageBase) {
    static const uint32_t MAX_SCAN = 256;
    static const uint32_t BULK_READ = 256;

    uint64_t funcStart = alignInsn(pc);

    // --- Scan backward for prologue ---
    {
        uint32_t scanned = 0;
        uint64_t scanAddr = funcStart;
        bool found = false;
        while (scanned < MAX_SCAN) {
            uint32_t chunk = std::min(BULK_READ, MAX_SCAN - scanned);
            uint64_t readStart = scanAddr >= (uint64_t)chunk * 4
                                     ? scanAddr - (uint64_t)chunk * 4
                                     : 0;

            uint32_t buf[BULK_READ];
            bool ok = MemEngine::inst().readMem(readStart, buf, chunk * 4);
            if (!ok) break;

            for (int32_t i = (int32_t)chunk - 1; i >= 0; i--) {
                if (isARM64Prologue(buf[i])) {
                    funcStart = readStart + (uint64_t)i * 4;
                    found = true;
                    break;
                }
            }
            if (found) break;
            scanned += chunk;
            scanAddr = readStart;
        }
        if (!found) {
            funcStart = pc >= 64 * 4 ? pc - 64 * 4 : pc;
            funcStart = alignInsn(funcStart);
        }
    }

    // --- Scan forward for epilogue ---
    uint64_t funcEnd = alignInsn(pc);
    {
        uint32_t scanned = 0;
        uint64_t scanAddr = funcEnd;
        bool found = false;
        while (scanned < MAX_SCAN) {
            uint32_t chunk = std::min(BULK_READ, MAX_SCAN - scanned);

            uint32_t buf[BULK_READ];
            bool ok = MemEngine::inst().readMem(scanAddr, buf, chunk * 4);
            if (!ok) break;

            for (uint32_t i = 0; i < chunk; i++) {
                if (isARM64Epilogue(buf[i])) {
                    funcEnd = scanAddr + (uint64_t)i * 4;
                    found = true;
                    break;
                }
            }
            if (found) break;
            scanned += chunk;
            scanAddr += (uint64_t)chunk * 4;
        }
        if (!found) funcEnd = pc + 64 * 4;
    }

    // --- Bulk read & disassemble ---
    uint32_t totalInsns = (uint32_t)((funcEnd - funcStart) / 4) + 1;
    if (totalInsns > 1024) totalInsns = 1024;

    std::vector<DisasmLine> lines;
    lines.reserve(totalInsns);

    size_t byteLen = (size_t)totalInsns * 4;
    std::vector<uint8_t> codeBuf(byteLen, 0);
    bool readOk = MemEngine::inst().readMem(funcStart, codeBuf.data(), byteLen);

    std::unordered_map<uint64_t, std::string> csMap;
    if (readOk) csDisasmRange(funcStart, codeBuf.data(), byteLen, csMap);

    for (uint32_t i = 0; i < totalInsns; i++) {
        uint64_t curAddr = funcStart + (uint64_t)i * 4;
        DisasmLine line{};
        line.address = curAddr;
        line.offset = (imageBase != 0) ? (curAddr - imageBase) : curAddr;
        line.isPC = (curAddr == alignInsn(pc));

        if (readOk) {
            uint32_t opcode = rd32LE(codeBuf.data() + i * 4);
            line.opcode = opcode;
            line.hexStr = fillHex(opcode);

            auto it = csMap.find(curAddr);
            if (it != csMap.end()) {
                line.mnemonic = it->second;
            } else {
                line.mnemonic = disasmOne(opcode, curAddr);
            }
        } else {
            line.opcode = 0;
            line.hexStr = "????????";
            line.mnemonic = "???";
        }
        lines.push_back(line);
    }
    return lines;
}

} // namespace vcore
