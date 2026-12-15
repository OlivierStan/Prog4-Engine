#!/usr/bin/env bash
# Installs the build tools for the Linux tests.
# Used in two places, so both get exactly the same package list:
#   - WSL2 Ubuntu 24.04 (test C):   bash /mnt/c/GradWork/bench/linux-packages.sh
#   - the Docker image (tests B, D): run from the Dockerfile
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

SUDO=""
if [ "$(id -u)" -ne 0 ]; then SUDO="sudo"; fi

$SUDO apt-get update
$SUDO apt-get upgrade -y

$SUDO apt-get install -y --no-install-recommends \
  ca-certificates git build-essential pkg-config \
  clang-20 lld-20 llvm-20 cmake ninja-build hyperfine \
  libx11-dev libxext-dev libxcursor-dev libxi-dev libxrandr-dev libxss-dev libxtst-dev libxfixes-dev \
  libxkbcommon-dev libwayland-dev wayland-protocols \
  libegl1-mesa-dev libgl1-mesa-dev libgles2-mesa-dev libdrm-dev libgbm-dev \
  libasound2-dev libpulse-dev libudev-dev libdbus-1-dev \
  libfreetype-dev libharfbuzz-dev
