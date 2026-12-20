#!/bin/sh
# luci-app-rtl9617c-iptv-v2 一键远程更新脚本（在本机运行，非路由器上运行）
#
# 流程：本地校验 → scp 自动传输到路由器 /tmp → 远程自动执行安装（先卸旧版本，
#       uci 配置保留）→ 成功后自动清理路由器临时文件
#
# 用法：
#   sh update.sh [路由器IP] [端口]
#   例：sh update.sh 192.168.99.1
#       sh update.sh 192.168.99.1 2222
#
# 说明：
# - 新版 OpenSSH scp 默认走 SFTP 协议，OpenWrt/Dropbear 不支持 SFTP 子系统，
#   必须加 -O 回退传统 SCP 协议才能传输成功；脚本自动探测并回退
# - 包未签名，安装使用 --allow-untrusted
# - 需要本机可 ssh root@路由器 免密（或已配置密钥/已输过密码缓存）
set -eu

HOST="${1:-192.168.99.1}"
PORT="${2:-22}"
USER="root"

DIR="$(cd "$(dirname "$0")" && pwd)"

# ---------- 1. 定位安装包：优先同目录 apk，其次同目录 bundle tar.gz ----------
APKDIR="$DIR"
TMP_LOCAL=""
cleanup_local() { [ -n "$TMP_LOCAL" ] && rm -rf "$TMP_LOCAL"; }
trap cleanup_local EXIT INT TERM

if ! ls "$APKDIR"/*rtl9617c*.apk >/dev/null 2>&1; then
    # 同目录没有 apk，尝试解包同目录的 bundle tar.gz
    TARGZ=$(ls "$DIR"/rtl9617c-iptv-v2-*.tar.gz 2>/dev/null | head -n 1 || true)
    if [ -z "$TARGZ" ]; then
        echo "错误：$DIR 下找不到 rtl9617c 相关 .apk，也没有 rtl9617c-iptv-v2-*.tar.gz"
        echo "      请把本脚本与 bundle（解压后的 apk 或 tar.gz）放在同一目录运行"
        exit 1
    fi
    echo "=== 解包 bundle: $(basename "$TARGZ") ==="
    TMP_LOCAL=$(mktemp -d)
    tar -xzf "$TARGZ" -C "$TMP_LOCAL"
    # bundle 内可能是 bundle/ 目录或直接平铺
    if ls "$TMP_LOCAL"/bundle/*.apk >/dev/null 2>&1; then
        APKDIR="$TMP_LOCAL/bundle"
    else
        APKDIR="$TMP_LOCAL"
    fi
fi

# ---------- 2. 本地完整性校验 ----------
if [ -f "$APKDIR/SHA256SUMS" ]; then
    echo "=== 本地 SHA256 校验 ==="
    (cd "$APKDIR" && sha256sum -c SHA256SUMS) || { echo "错误：本地校验失败，安装包可能损坏"; exit 1; }
fi

APKS=$(ls "$APKDIR"/*rtl9617c*.apk)
echo "=== 待安装 ==="
echo "$APKS" | sed 's/^/  /'

# ---------- 3. 传输到路由器 /tmp（独立临时目录便于清理）----------
# 新版 OpenSSH(>=9.0) 默认走 SFTP，OpenWrt/Dropbear 只支持传统 SCP 协议，
# 需要 -O 回退；本机 scp 过老不认识 -O 时自动去掉重试。
RDIR="/tmp/rtl9617c-update-$$"
REMOTE_TARGET="${USER}@${HOST}"
echo ""
echo "=== 传输到 ${REMOTE_TARGET}:${RDIR} ==="
ssh -p "$PORT" "$REMOTE_TARGET" "mkdir -p $RDIR"

SCP_FLAGS="-O -P $PORT"
if ! scp $SCP_FLAGS "$APKDIR"/*.apk "$APKDIR"/install.sh "$REMOTE_TARGET":"$RDIR/" 2>/tmp/scp-err.$$; then
    if grep -qiE "unknown|illegal|invalid option" /tmp/scp-err.$$; then
        echo "本机 scp 不支持 -O，改用默认模式重试..."
        SCP_FLAGS="-P $PORT"
        scp $SCP_FLAGS "$APKDIR"/*.apk "$APKDIR"/install.sh "$REMOTE_TARGET":"$RDIR/"
    else
        cat /tmp/scp-err.$$
        ssh -p "$PORT" "$REMOTE_TARGET" "rm -rf $RDIR" 2>/dev/null || true
        rm -f /tmp/scp-err.$$
        echo "错误：scp 传输失败"
        exit 1
    fi
fi
rm -f /tmp/scp-err.$$

# ---------- 4. 远程执行安装（install.sh：卸旧装新 + 校验，uci 配置保留）----------
echo ""
echo "=== 远程安装 ==="
if ssh -p "$PORT" "$REMOTE_TARGET" "sh $RDIR/install.sh"; then
    echo ""
    echo "=== 安装成功，清理路由器临时文件 ==="
    ssh -p "$PORT" "$REMOTE_TARGET" "rm -rf $RDIR"
    echo "完成。刷新 LuCI 页面即可使用新版本。"
else
    RC=$?
    echo ""
    echo "错误：远程安装失败（exit $RC）。"
    echo "路由器上的文件保留在 $RDIR 以便排查，可手动：ssh -p $PORT ${REMOTE_TARGET} 'sh $RDIR/install.sh'"
    echo "排查完成后删除：ssh -p $PORT ${REMOTE_TARGET} 'rm -rf $RDIR'"
    exit 1
fi
