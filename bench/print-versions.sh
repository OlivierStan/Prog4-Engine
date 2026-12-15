#!/usr/bin/env bash
# Prints the tool versions of a Linux test environment (WSL2 or the container),
# so they can be compared and stored with the results.
echo "inside docker: $([ -f /.dockerenv ] && echo yes || echo no)   user: $(id -un) ($(id -u))"
grep PRETTY_NAME /etc/os-release
uname -r
clang++-20 --version | head -1
ld.lld-20 --version
llvm-ar-20 --version | grep -i version | head -1
cmake --version | head -1
echo "ninja $(ninja --version)"
hyperfine --version
echo "libstdc++ (gcc) $(gcc -dumpfullversion)"
echo "cpus: $(nproc)"
free -h | head -2
