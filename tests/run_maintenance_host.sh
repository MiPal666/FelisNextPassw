#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT HUP INT TERM
python3 tests/test_pin_attempt_wiring.py
python3 tests/test_maintenance_wiring.py
pkg-config --exists Qt5Core Qt5Network || { echo 'Qt 5 Core/Network development packages are required'; exit 2; }
for test in boundedreply networkpolicy; do
    ${CXX:-c++} -std=c++11 -O2 -Wall -Wextra -fPIC -no-pie $(pkg-config --cflags Qt5Core Qt5Network) "tests/test_$test.cpp" $(pkg-config --libs Qt5Core Qt5Network) -o "$build/test_$test"
done
"$build/test_boundedreply"
python3 tests/run_network_fixture.py "$build/test_networkpolicy"
