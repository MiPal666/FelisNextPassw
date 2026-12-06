#include "../passwordgenerator.h"
#include <cassert>
#include <iostream>
// Same C ABI as libsodium. Production uses its bundled header and static library.
extern "C" int sodium_init(void);
extern "C" uint32_t randombytes_uniform(uint32_t upper_bound);
extern "C" void sodium_memzero(void *pnt, size_t len);
int main() {
    using namespace FnpGenerator;
    assert(sodium_init() >= 0);
    Buffer out{};
    unsigned cases = 0;
    for (unsigned mask = 1; mask <= 15; ++mask) {
        for (int length : {8, 24, 128}) {
            for (bool exclude : {false,true}) {
                for (int repetition=0; repetition<32; ++repetition) {
                    assert(generate(length, mask, exclude, randombytes_uniform, out));
                    unsigned seen=0;
                    for (int i=0;i<length;++i) {
                        bool found=false;
                        for (unsigned bit=1;bit<=8;bit<<=1) {
                            if (alphabet(bit, exclude).find(out[i]) != std::string::npos) {
                                assert(mask & bit); seen|=bit; found=true; break;
                            }
                        }
                        assert(found);
                        if (exclude) assert(std::string("Il1O0o").find(out[i])==std::string::npos);
                    }
                    assert(seen==mask);
                    for (int i=length;i<MaxLength;++i) assert(out[i]==0);
                    sodium_memzero(out.data(),out.size());
                    ++cases;
                }
            }
        }
    }
    for (auto bad : {0u,16u,255u}) { assert(!generate(24,bad,true,randombytes_uniform,out)); ++cases; }
    for (int bad : {-1,0,7,129}) { assert(!generate(bad,15,true,randombytes_uniform,out)); ++cases; }
    assert(!generate(8,15,true,[](uint32_t){return 0u;},out)); ++cases;
    assert(!generate(8,15,true,[](uint32_t n){return n;},out)); ++cases;
    for(char c:out) assert(c==0);
    std::cout << "PASSWORD_GENERATOR_OK " << cases << '/' << cases << '\n';
}
