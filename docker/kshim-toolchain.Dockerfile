# kShimC 交叉编译工具链（CI 用）。
#
# 上游参考实现把镜像 id 钉在 inputs/toolchain.json 里，且假定镜像已 docker load。
# CI 上没有那个本地归档，所以这里按同样的基础镜像 + 同样的编译器版本现建一份，
# 由 scripts/prod/build_kshim.sh 用 `docker image inspect` 拿到新 id 覆盖进去。
#
# 上游锁定的版本：aarch64-linux-gnu-gcc 13.3.0 / GNU ld 2.42 / cmake 3.28.3 / qemu 8.2.2。
# 必须装「无版本号」的 gcc-aarch64-linux-gnu 与 g++-aarch64-linux-gnu：kshim 的 CMake
# 只找 aarch64-linux-gnu-gcc / aarch64-linux-gnu-g++，只装 gcc-13-aarch64-linux-gnu
# 会缺这两个名字，configure-kshim 阶段直接红。
#
# 注意：这是「版本等价」，不是「字节等价」。上游的 reference_runtime_sha256 比对，
# 在 CI 里可能因为工具链微差而 passed=false —— 那是预期行为，判据看
# result.json 里的 runtime_slot_bytes 与硬件字段，不要拿仓库锁值当红线。
ARG BASE=ubuntu@sha256:008173c23f95b170204355c12626cb5a965d779a7e1283b09e9cffbb1bf33ca3
FROM ${BASE}

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential \
        cmake \
        ninja-build \
        pkg-config \
        gcc-13-aarch64-linux-gnu \
        g++-13-aarch64-linux-gnu \
        gcc-aarch64-linux-gnu \
        g++-aarch64-linux-gnu \
        binutils-aarch64-linux-gnu \
        qemu-user-static \
        device-tree-compiler \
        bc \
        bison \
        flex \
        libssl-dev \
        libelf-dev \
        cpio \
        rsync \
        xxd \
        gperf \
        python3 \
        python3-dev \
        python3-pip \
        ca-certificates \
        git \
        unzip \
        file \
    && rm -rf /var/lib/apt/lists/*

# 上游 configure 阶段用到 kconfiglib（源码在 boot/vendor/kconfiglib，由仓库挂载），
# 这里只保证 python3 可用，不额外装包，避免和挂载进来的 PYTHONPATH 打架。
WORKDIR /work
