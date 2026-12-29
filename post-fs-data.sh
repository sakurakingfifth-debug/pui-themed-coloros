#!/system/bin/sh
# PUI Theme For ColorOS 17
# 1) 替换系统动态壁纸：壁纸先复制到 /data/adb/pui_theme 再从那里 bind。
#    直接从模块目录（/data/adb/modules/xxx）bind 会把模块目录“钉住”，
#    导致 KernelSU 在应用模块更新时 rename/删除模块目录报 EBUSY，
#    软重启时模块会直接消失（handle updated modules failed: os error 16）。
# 2) 写入萌娘 AI 图标（moe_icons.sh）。注意 com.oplus.uxdesign 之后可能把
#    rec_* 系列重绘回原图标，所以 service.sh 里还有一个补写看门狗。
MODDIR=${0%/*}
LOG=/data/local/tmp/pui_theme.log

echo "boot+$(cut -d' ' -f1 /proc/uptime)s ---- " >> "$LOG"

do_wallpaper() {
    STORE=/data/adb/pui_theme
    NAME=ColorOS1506.mp4
    SRC="$MODDIR/my_product/decouping_wallpaper/common/wallpaper_group/00_ColorOS15/$NAME"
    COPY="$STORE/$NAME"
    DST="/my_product/decouping_wallpaper/common/wallpaper_group/00_ColorOS15/$NAME"

    # 清理历史版本留下的、指向模块目录的旧挂载
    if grep -q "modules/PUIThemeCustomized.*$NAME" /proc/mounts 2>/dev/null && [ -f "$DST" ]; then
        umount "$DST" 2>/dev/null && echo "已清理指向模块目录的旧挂载" >> "$LOG"
    fi

    [ -f "$DST" ] || { echo "目标不存在，ColorOS 版本路径可能已变: $DST" >> "$LOG"; return; }

    mkdir -p "$STORE" 2>/dev/null
    if [ ! -f "$COPY" ] || [ "$(stat -c %s "$COPY" 2>/dev/null)" != "$(stat -c %s "$SRC" 2>/dev/null)" ]; then
        cp -f "$SRC" "$COPY" 2>/dev/null
    fi

    [ -s "$COPY" ] || { echo "壁纸复制失败（不回落模块目录，避免 EBUSY）" >> "$LOG"; return; }

    # /data 下的文件默认是 adb_data_file 上下文，系统壁纸服务读不到，必须改 system_file
    chcon u:object_r:system_file:s0 "$COPY" 2>/dev/null
    chmod 0644 "$COPY"

    SRC_ID=$(stat -c %d:%i "$COPY" 2>/dev/null)
    DST_ID=$(stat -c %d:%i "$DST" 2>/dev/null)
    if [ -n "$SRC_ID" ] && [ "$SRC_ID" = "$DST_ID" ]; then
        echo "已由管理器挂载，跳过 bind" >> "$LOG"
        return
    fi

    # Hybrid Mount 会把模块 my_product 目录叠加到 /my_product，并记录自己持有的挂载。
    # 如果这里再对叠加层里的壁纸文件做 bind，就会形成 Hybrid Mount 的 foreign descendant：
    # 软重启时它无法清理并重建 /my_product 的叠加层（新模块文件不会生效）。
    # 所以只要系统可见壁纸内容已经与源文件一致，就说明管理器已经提供了壁纸，不再 bind。
    if [ -f "$DST" ]; then
        SAME=0
        if command -v cmp >/dev/null 2>&1; then
            cmp -s "$COPY" "$DST" 2>/dev/null && SAME=1
        else
            H1=$(sha256sum "$COPY" 2>/dev/null | cut -d' ' -f1)
            H2=$(sha256sum "$DST" 2>/dev/null | cut -d' ' -f1)
            [ -n "$H1" ] && [ "$H1" = "$H2" ] && SAME=1
        fi
        if [ "$SAME" = "1" ]; then
            echo "管理器叠加层已提供相同壁纸，跳过 bind" >> "$LOG"
            return
        fi
    fi

    if mount --bind "$COPY" "$DST"; then
        echo "挂载成功: $DST (源 $COPY)" >> "$LOG"
    else
        echo "挂载失败: $DST" >> "$LOG"
    fi
}

do_wallpaper

# 萌娘 AI 图标：本阶段先写一遍，开机完成后由 service.sh 兜底补写
sh "$MODDIR/moe_icons.sh"
