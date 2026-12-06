#include "../security/pincrypto.h"
#include <iostream>
#include <chrono>
#include <cstdlib>
using namespace FnpPin;
static void check(bool ok, const char *name) { std::cout << (ok ? "PASS " : "FAIL ") << name << std::endl; if (!ok) std::exit(1); }
int main() {
    Pepper pepper{}, other{};
    Bytes token{'t','e','s','t','-','o','n','l','y'}, enc, enc2, dec;
    check(newPepper(pepper) && newPepper(other) && pepper != other, "random device secrets");
    check(validPin("012345") && !validPin("12345") && !validPin("1234567") && !validPin("12a456"), "PIN validation");
    check(seal("012345", pepper, token, enc), "encrypt");
    auto start = std::chrono::steady_clock::now();
    check(open("012345", pepper, enc, dec) && dec == token, "correct PIN");
    std::cout << "UNLOCK_MS " << std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now()-start).count() << std::endl;
    check(!open("012346", pepper, enc, dec) && dec.empty(), "wrong PIN");
    check(!open("012345", other, enc, dec) && dec.empty(), "wrong device secret");
    enc2 = enc; enc2.back() ^= 1;
    check(!open("012345", pepper, enc2, dec) && dec.empty(), "modified ciphertext");
    enc2 = enc; enc2[8] ^= 1;
    check(!open("012345", pepper, enc2, dec) && dec.empty(), "modified salt");
    enc2 = enc; enc2[7] ^= 1;
    check(!open("012345", pepper, enc2, dec) && dec.empty(), "unknown format");
    enc2 = enc; enc2.resize(12);
    check(!open("012345", pepper, enc2, dec) && dec.empty(), "truncated envelope");
    check(seal("012345", pepper, token, enc2) && enc2 != enc && open("012345", pepper, enc2, dec) && dec == token, "fresh encryption randomness");
    check(!seal("12345", pepper, token, enc2) && enc2.empty(), "invalid PIN cannot encrypt");
    wipe(pepper); wipe(other); wipe(dec); wipe(token);
    std::cout << "PIN_CRYPTO_OK 12/12" << std::endl;
}
