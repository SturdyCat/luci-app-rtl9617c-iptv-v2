#!/bin/sh
# luci-app-rtl9617c-iptv-v2 一键安装脚本（覆盖系统旧版本）
#
# 适用：ImmortalWrt rtl9617c (PT1500-H01 等) apk 系统固件
# 用法：把本脚本与本 bundle 内 4 个 .apk 一起放到路由器上（如 /tmp），
#       然后执行：sh install.sh
#
# 说明：
# - 先卸载旧版本再安装，/etc/config/rtl9617c_iptv_v2 等 uci 配置在
#   卸载/覆盖时由 apk 保留
# - 包未签名，安装需 --allow-untrusted
set -e

# 卸载顺序 = 安装逆序考虑依赖：先删依赖者（i18n 依赖 luci-app，luci-app 依赖后两个）
PKGS="luci-i18n-rtl9617c-iptv-v2-zh-cn luci-app-rtl9617c-iptv-v2 rtl9617c-iptv-msd rtl9617c-iptv-m2u-joiner"

DIR="$(cd "$(dirname "$0")" && pwd)"

if [ "$(id -u)" != "0" ]; then
    echo "错误：请用 root 执行（ssh root@路由器 后运行 sh install.sh）"
    exit 1
fi

if ! command -v apk >/dev/null 2>&1; then
    echo "错误：未找到 apk 命令。本脚本适用于 apk 包管理的新版 ImmortalWrt rtl9617c 固件"
    exit 1
fi

echo "=== 待安装包 ==="
FILES=""
MISS=0
for p in $PKGS; do
    f=$(ls "$DIR"/"$p"-*.apk 2>/dev/null | head -n 1)
    if [ -z "$f" ]; then
        echo "错误：同目录下找不到 $p-*.apk"
        MISS=1
        continue
    fi
    FILES="$FILES $f"
    echo "  $(basename "$f")"
done
[ "$MISS" = "0" ] || exit 1

echo ""
echo "=== 卸载旧版本（uci 配置保留）==="
for p in $PKGS; do
    if apk del "$p" >/dev/null 2>&1; then
        echo "  已卸载: $p"
    else
        echo "  未安装: $p（跳过）"
    fi
done

echo ""
echo "=== 安装新版本 ==="
apk add --allow-untrusted $FILES

echo ""
echo "=== 校验 ==="
FAIL=0
for p in $PKGS; do
    if apk info -e "$p" >/dev/null 2>&1; then
        echo "  ok: $p"
    else
        echo "  失败: $p 未安装成功"
        FAIL=1
    fi
done
[ "$FAIL" = "0" ] || exit 1

echo ""
echo "安装完成。LuCI 菜单中即可使用；uci 配置 /etc/config/rtl9617c_iptv_v2 已保留。"
echo "如界面为英文，刷新 LuCI 页面，语言包已随附安装（简体中文）。"
