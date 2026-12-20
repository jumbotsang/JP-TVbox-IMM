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
ADG_CONFIG="feeds/packages/net/adguardhome/files/adguardhome.config"
if [ ! -f "$ADG_CONFIG" ]; then
  echo "ERROR: $ADG_CONFIG not found, adguardhome package path changed?"
  exit 1
fi
sed -i "s|/var/lib/adguardhome|/etc/adguardhome/work|g" "$ADG_CONFIG"
# 自检：没改中就立刻失败，不要编完刷机才发现日志还是丢
if ! grep -q "/etc/adguardhome/work" "$ADG_CONFIG"; then
  echo "ERROR: adguardhome work_dir patch did not apply, check $ADG_CONFIG"
  exit 1
fi
grep -n "work" "$ADG_CONFIG"
echo "adguardhome work_dir patch OK"

# Clean packages
rm -rf clone
