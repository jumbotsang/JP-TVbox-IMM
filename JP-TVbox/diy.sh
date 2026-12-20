#!/bin/bash

# Default IP
sed -i 's/192.168.1.1/192.168.50.2/g' package/base-files/files/bin/config_generate

# Add packages
git clone --depth=1 https://github.com/nikkinikki-org/OpenWrt-nikki package/luci-app-nikki

# Add luci-app-amlogic
rm -rf package/luci-app-amlogic
git clone -b main https://github.com/ophub/luci-app-amlogic.git package/luci-app-amlogic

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
