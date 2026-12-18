#!/bin/bash

# Default IP
sed -i 's/192.168.1.1/192.168.50.2/g' package/base-files/files/bin/config_generate

# Add packages
git clone --depth=1 https://github.com/nikkinikki-org/OpenWrt-nikki package/luci-app-nikki

# Add luci-app-amlogic
rm -rf package/luci-app-amlogic
git clone -b main https://github.com/ophub/luci-app-amlogic.git package/luci-app-amlogic

# Add honk (daeuniverse)
# 版本锁定：openwrt-packages 的 commit 与 honk 的 tag 必须配套升级
set -e
HONK_PACKAGES_COMMIT="2feceaca37f9f54754a95a574a86220f508854ac"
HONK_TAG="v0.1.0-beta.7"

rm -rf package/daeuniverse
git clone https://github.com/daeuniverse/openwrt-packages.git package/daeuniverse
git -C package/daeuniverse checkout "$HONK_PACKAGES_COMMIT"

# 只保留 honk 相关包：
# - dae / luci-app-dae 与 ImmortalWrt 自带包重名，删掉避免覆盖
# - vmlinux-btf 是给官方内核的 BTF blob，自编译内核自带 BTF，用 vmlinux-btf-builtin 代替
rm -rf package/daeuniverse/dae \
       package/daeuniverse/luci-app-dae \
       package/daeuniverse/vmlinux-btf \
       package/daeuniverse/.github \
       package/daeuniverse/scripts \
       package/daeuniverse/src \
       package/daeuniverse/keys

# honk 包要求源码预先放在 honk/src
git clone --depth=1 --branch "$HONK_TAG" \
  https://github.com/daeuniverse/honk.git \
  package/daeuniverse/honk/src

# honk 编译宿主工具链：build.sh 要求 cargo/rustc/rustup 在 PATH 里，
# 且 honk 锁定的 stable + nightly 两套 Rust 工具链和 bpf-linker 已装好
sudo apt-get update
sudo apt-get install -y cmake clang llvm libclang-dev pkg-config

if ! command -v rustup >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
fi
export PATH="$HOME/.cargo/bin:$PATH"
# 让后续 make 步骤也能找到 cargo：写进 GITHUB_PATH，并链到 /usr/local/bin 兜底
[ -n "${GITHUB_PATH:-}" ] && echo "$HOME/.cargo/bin" >> "$GITHUB_PATH"
sudo ln -sf "$HOME/.cargo/bin/cargo" "$HOME/.cargo/bin/rustc" "$HOME/.cargo/bin/rustup" /usr/local/bin/

HONK_SRC="package/daeuniverse/honk/src"
STABLE_TC=$(grep -oP '^channel\s*=\s*"\K[^"]+' "$HONK_SRC/rust-toolchain.toml")
NIGHTLY_TC=$(grep -oP '^channel\s*=\s*"\K[^"]+' "$HONK_SRC/crates/honk-ebpf/rust-toolchain.toml")

rustup toolchain install "$STABLE_TC" --profile minimal
rustup target add aarch64-unknown-linux-musl --toolchain "$STABLE_TC"
rustup toolchain install "$NIGHTLY_TC" --profile minimal --component rust-src --component llvm-tools

# bpf-linker 版本由 honk 仓库锁定
# shellcheck disable=SC1091
. "$HONK_SRC/.github/ci/pins.env"
cargo install bpf-linker --version "$BPF_LINKER_VERSION" --locked
sudo ln -sf "$HOME/.cargo/bin/bpf-linker" /usr/local/bin/

# Clean packages
rm -rf clone
