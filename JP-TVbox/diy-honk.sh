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
sudo apt-get install -y cmake clang llvm libclang-dev pkg-config zstd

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

# bpf-linker 版本由 honk 仓库锁定；用官方预编译二进制，不要 cargo install 源码编译
# （源码编译依赖特定版本的系统 LLVM，runner 上很容易对不上而失败）
# shellcheck disable=SC1091
. "$HONK_SRC/.github/ci/pins.env"
curl -fsSL "https://github.com/aya-rs/bpf-linker/releases/download/v${BPF_LINKER_VERSION}/bpf-linker-x86_64-unknown-linux-musl.tar.zst" \
  -o /tmp/bpf-linker.tar.zst
mkdir -p /tmp/bpf-linker
tar -xpf /tmp/bpf-linker.tar.zst -C /tmp/bpf-linker
sudo install -m 0755 "$(find /tmp/bpf-linker -name bpf-linker -type f | head -n 1)" /usr/local/bin/bpf-linker
bpf-linker --version

# 自检：工具链或源码有问题就在 diy 这一步失败，不要等到编译步骤才发现
echo "honk stable toolchain: $STABLE_TC"
echo "honk nightly toolchain: $NIGHTLY_TC"
rustup run "$STABLE_TC" rustc --version
rustup run "$NIGHTLY_TC" rustc --version
test -f "$HONK_SRC/ci/fetch-doona.sh"
test -f package/daeuniverse/honk/Makefile
test -f package/daeuniverse/luci-app-honk/Makefile
test -f package/daeuniverse/vmlinux-btf-builtin/Makefile
echo "honk diy.sh self-check OK"

# AdGuardHome: 工作目录改到持久 overlay，重启不丢查询日志/统计/过滤器
# 核心包默认 work_dir 是 /var/lib/adguardhome，/var -> /tmp 在内存里，重启即清空
# 注意包内默认配置文件叫 adguardhome.conf（不是 .config），默认值也可能写在 init 脚本里，两个都改
ADG_DIR="feeds/packages/net/adguardhome/files"
if [ ! -d "$ADG_DIR" ]; then
  echo "ERROR: $ADG_DIR not found"
  ls feeds/packages/net/ | grep -i adguard || true
  exit 1
fi
for f in "$ADG_DIR/adguardhome.conf" "$ADG_DIR/adguardhome.init"; do
  [ -f "$f" ] && sed -i "s|/var/lib/adguardhome|/etc/adguardhome/work|g; s|/var/adguardhome|/etc/adguardhome/work|g" "$f"
done
# 自检：没改中就立刻失败，并把包内文件列表打出来方便排查
if ! grep -rq "/etc/adguardhome/work" "$ADG_DIR"; then
  echo "ERROR: adguardhome work_dir patch did not apply"
  ls -la "$ADG_DIR"
  exit 1
fi
grep -rn "adguardhome/work" "$ADG_DIR"
echo "adguardhome work_dir patch OK"

# Clean packages
rm -rf clone
