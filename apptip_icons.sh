#!/system/bin/sh
# 速览「应用建议」快应用卡片（com.oppoopen.apptipcard）长按菜单「不再推荐」图标替换
#
# 背景：这个“圆圈减号”图标不是速览的原生 drawable 资源，也不在 RRO 能覆盖的
#       com.coloros.assistantscreen 资源表里。它是快应用卡片 index.js 里内嵌的
#       base64 PNG（由卡片 JS 的 closeIcon 按主题/系统版本选择），通过
#       CUSTOM_LONG_PRESS_POPUP 事件连同标题一起传给速览宿主，宿主
#       CardIconLongPressManager 解码 base64 后用 BitmapDrawable 显示。
#       因此只能用本脚本原地替换卡片 JS 里的两段 base64（黑色/白色圆圈减号），
#       换成模块自带的 Forbidden (2) 图标（黑色/白色，72x72 透明 PNG），并清掉
#       QuickJS 字节码缓存让它重新编译。
#
# 数据文件 apptip_icons.b64（每行一段，Base64 字符集不含 |、\、&）：
#   1) 旧黑色圆圈减号  2) 新黑色 Forbidden(2)  3) 旧白色圆圈减号  4) 新白色 Forbidden(2)
#
# 用法：sh apptip_icons.sh              应用补丁
#       sh apptip_icons.sh --check      只检查是否还需要打补丁（需要则退出 1）
#       sh apptip_icons.sh --uninstall  还原补丁（新->旧）
#
# 说明：
#   * 用 “sed 写临时文件 + cat 覆盖原文件” 原地写入，保持 index.js 的 inode/属主/
#     SELinux 标签不变（直接 cp 可能改变标签）。
#   * 只改 app_card 下的解包文件，不动 app_archive 里的原始 .rpk；速览在线更新卡片后
#     app_card 会被覆盖，由 service.sh 的每 5 分钟看门狗重新打补丁。
#   * 如果卡片版本更新后这两段旧 base64 不再存在，脚本会自动跳过，不会破坏卡片。
MODDIR=${0%/*}
DATA="$MODDIR/apptip_icons.b64"
LOG=/data/local/tmp/pui_theme.log
TMP=/data/local/tmp/pui_apptip_patch.tmp
MODE=apply
case "$1" in
    --check) MODE=check ;;
    --uninstall) MODE=uninstall ;;
esac

[ -f "$DATA" ] || exit 0
OLD_BLK=$(sed -n '1p' "$DATA")
NEW_BLK=$(sed -n '2p' "$DATA")
OLD_WHT=$(sed -n '3p' "$DATA")
NEW_WHT=$(sed -n '4p' "$DATA")
[ -n "$OLD_BLK" ] && [ -n "$NEW_BLK" ] && [ -n "$OLD_WHT" ] && [ -n "$NEW_WHT" ] || exit 0

if [ "$MODE" = "uninstall" ]; then
    SRC_BLK=$NEW_BLK; DST_BLK=$OLD_BLK
    SRC_WHT=$NEW_WHT; DST_WHT=$OLD_WHT
else
    SRC_BLK=$OLD_BLK; DST_BLK=$NEW_BLK
    SRC_WHT=$OLD_WHT; DST_WHT=$NEW_WHT
fi

need=0
changed=0
found=0
supported=0

for D in /data/user/[0-9]*/com.coloros.assistantscreen; do
    [ -d "$D/app_card/com.oppoopen.apptipcard" ] || continue
    for F in $(find "$D/app_card/com.oppoopen.apptipcard" -type f -name index.js 2>/dev/null); do
        [ -f "$F" ] || continue
        found=$((found + 1))

        has_src=0
        grep -qF "$SRC_BLK" "$F" 2>/dev/null && has_src=1
        grep -qF "$SRC_WHT" "$F" 2>/dev/null && has_src=1
        if [ "$has_src" = "0" ]; then
            # 已经是我们替换后的版本（或卡片版本不匹配）
            if grep -qF "$DST_BLK" "$F" 2>/dev/null || grep -qF "$DST_WHT" "$F" 2>/dev/null; then
                supported=$((supported + 1))
            fi
            continue
        fi

        need=1
        [ "$MODE" = "check" ] && continue

        # 走到这里：apply 或 uninstall。两段 base64 各自替换，缺一段也能工作。
        if sed -e "s|$SRC_BLK|$DST_BLK|g" -e "s|$SRC_WHT|$DST_WHT|g" "$F" > "$TMP" 2>/dev/null && [ -s "$TMP" ]; then
            # 原地覆盖：保留 index.js 的 inode、属主/属组和 SELinux 标签
            if cat "$TMP" > "$F" 2>/dev/null; then
                changed=$((changed + 1))
                # 清掉这一用户速览的 QuickJS 字节码缓存，卡片下次加载会重新编译
                find "$D/cache" -type f -path '*com.oppoopen.apptipcard*' -name '*.jsc' -exec rm -f {} \; 2>/dev/null
            fi
        fi
        rm -f "$TMP"
    done
done

if [ "$MODE" = "check" ]; then
    [ "$need" = "1" ] && exit 1
    exit 0
fi

if [ "$MODE" = "uninstall" ]; then
    [ "$changed" -gt 0 ] && echo "apptipcard: 已还原「不再推荐」图标 ($changed 个 index.js)" >> "$LOG"
    exit 0
fi

if [ "$changed" -gt 0 ]; then
    echo "apptipcard: 已替换「不再推荐」图标 ($changed 个 index.js)" >> "$LOG"
elif [ "$found" -gt 0 ] && [ "$supported" = "0" ]; then
    echo "apptipcard: 未找到原始的圆圈减号图标数据（卡片版本可能更新），跳过" >> "$LOG"
fi
exit 0
