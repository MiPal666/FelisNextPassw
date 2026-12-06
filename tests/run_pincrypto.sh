#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
sodium=third_party/libsodium-src/src/libsodium
mkdir -p tests/build
${CXX:-g++} -std=c++11 -O2 -Wall -Wextra -I"$sodium/include" security/pincrypto.cpp tests/test_pincrypto.cpp "$sodium/.libs/libsodium.a" -pthread -o tests/build/test_pincrypto
./tests/build/test_pincrypto
