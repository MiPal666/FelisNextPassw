#pragma once
#include <array>
#include <cstdint>
#include <string>

namespace FnpGenerator {
constexpr int MinLength = 8, MaxLength = 128;
constexpr unsigned AllClasses = 15;
using Buffer = std::array<char, MaxLength>;
inline bool valid(int length, unsigned mask) {
    return length >= MinLength && length <= MaxLength && mask > 0 && mask <= AllClasses;
}
inline std::string alphabet(unsigned bit, bool excludeAmbiguous) {
    const char *groups[] = {"abcdefghijklmnopqrstuvwxyz", "ABCDEFGHIJKLMNOPQRSTUVWXYZ", "0123456789", "!@#$%^&*()-_=+[]{}:;,.?"};
    unsigned index = bit == 1 ? 0 : bit == 2 ? 1 : bit == 4 ? 2 : 3;
    std::string out;
    for (const char *p = groups[index]; *p; ++p)
        if (!excludeAmbiguous || std::string("Il1O0o").find(*p) == std::string::npos) out += *p;
    return out;
}
// Uniform independent draws followed by rejection of strings missing a selected class.
// This samples uniformly from valid strings, unlike inserting mandatory characters.
// The production caller supplies libsodium randombytes_uniform and wipes the buffer.
template<class Uniform>
bool generate(int length, unsigned mask, bool excludeAmbiguous, Uniform uniform, Buffer &out) {
    out.fill(0);
    if (!valid(length, mask)) return false;
    std::string pool;
    std::array<unsigned, 128> membership{};
    for (unsigned bit = 1; bit <= 8; bit <<= 1) {
        if (!(mask & bit)) continue;
        for (char c : alphabet(bit, excludeAmbiguous)) {
            pool += c;
            membership[static_cast<unsigned char>(c)] = bit;
        }
    }
    for (unsigned attempt = 0; attempt < 4096; ++attempt) {
        unsigned seen = 0;
        for (int i = 0; i < length; ++i) {
            const auto idx = uniform(static_cast<uint32_t>(pool.size()));
            if (idx >= pool.size()) { out.fill(0); return false; }
            out[i] = pool[idx];
            seen |= membership[static_cast<unsigned char>(out[i])];
        }
        if (seen == mask) return true;
    }
    out.fill(0);
    return false;
}
}
