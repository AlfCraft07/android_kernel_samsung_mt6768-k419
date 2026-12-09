#!/bin/bash

export TC=/home/vigus/zyc-clang

export CROSS_COMPILE=$TC/bin/aarch64-linux-gnu-
export LD=$TC/bin/ld.lld
export OBJCOPY=$TC/bin/llvm-objcopy
export AS=$TC/bin/llvm-as
export NM=$TC/bin/llvm-nm
export STRIP=$TC/bin/llvm-strip
export OBJDUMP=$TC/bin/llvm-objdump
export READELF=$TC/bin/llvm-readelf
export CC=$TC/bin/clang
export CLANG_TRIPLE=aarch64-linux-gnu-
export ARCH=arm64

export KCFLAGS=-w
export CONFIG_SECTION_MISMATCH_WARN_ONLY=y

make -C $(pwd) O=$(pwd)/out LLVM=1 clean && make -C $(pwd) O=$(pwd)/out LLVM=1 mrproper
clear

read -p "`echo -e 'supported devices: a13ve, a32, a22, f22, m22, m32\nChoose a device:  '`" choice
case "$choice" in 
  a13ve|A13VE ) export DEVICE="a13ve";;
  a32|A32 ) export DEVICE="a32";;
  a22|A22 ) export DEVICE="a22";;
  f22|F22 ) export DEVICE="f22";;
  m22|M22 ) export DEVICE="m22";;
  m32|M32 ) export DEVICE="m32";;
  * ) echo "wrong selection: $choice" && exit;;
esac

make -s -C $(pwd) O=$(pwd)/out KCFLAGS=-w CONFIG_SECTION_MISMATCH_WARN_ONLY=y LLVM=1 mt6768-unifiedk419_defconfig
if [ -f "arch/arm64/configs/${DEVICE}.config" ]; then
    scripts/kconfig/merge_config.sh -m -O out out/.config "arch/arm64/configs/${DEVICE}.config"
    make -s -C $(pwd) O=$(pwd)/out KCFLAGS=-w CONFIG_SECTION_MISMATCH_WARN_ONLY=y LLVM=1 olddefconfig
fi
make -s -C $(pwd) O=$(pwd)/out KCFLAGS=-w CONFIG_SECTION_MISMATCH_WARN_ONLY=y LLVM=1 -j$(nproc) Image.gz
make -s -C $(pwd) O=$(pwd)/out KCFLAGS=-w CONFIG_SECTION_MISMATCH_WARN_ONLY=y LLVM=1 dtbs

# ---------------------------------------------------------------------------
# Build the per-device device-tree overlay(s) and, when fdtoverlay is
# available, combined dtbs (4.19 base dtb + device overlay) and kernel+dtb
# images for each board revision.
# ---------------------------------------------------------------------------
OUT_DIR=$(pwd)/out/artifacts/$DEVICE
mkdir -p "$OUT_DIR"

DTS_DIR=arch/arm64/boot/dts/mediatek
BASE_DTB=$(pwd)/out/arch/arm64/boot/dts/mediatek/mt6768.dtb

cp -f out/arch/arm64/boot/Image.gz "$OUT_DIR/Image.gz"
cp -f "$BASE_DTB" "$OUT_DIR/mt6768.dtb"
cp -f out/.config "$OUT_DIR/kernel.config"

case "$DEVICE" in
    a13ve) DTS_NODE="a13ve_eur_open_w00_r"; DTS_REVS="00" ;;
    a32) DTS_NODE="a32_eur_open_w00_r"; DTS_REVS="00 02 04" ;;
    a22) DTS_NODE="a22_eur_open_w00_r"; DTS_REVS="00 01 02" ;;
    f22) DTS_NODE="f22_swa_ins_w00_r"; DTS_REVS="00 02" ;;
    m22) DTS_NODE="m22_mea_jv_w00_r"; DTS_REVS="00 02" ;;
    m32) DTS_NODE="m32_eur_open_w00_r"; DTS_REVS="01 02" ;;
    *)   DTS_NODE="" ;;
esac

if [ -n "$DTS_NODE" ]; then
    DEV_DTS_DIR="$DTS_DIR/$DEVICE"
    LAST_DTBO=""

    for REV in $DTS_REVS; do
        TMP_DTS="/tmp/${DEVICE}_${DTS_NODE}${REV}.dts.tmp"
        TMP_DTBO="/tmp/${DEVICE}_${DTS_NODE}${REV}.dtbo"

        cpp -nostdinc \
            -I arch/arm64/boot/dts \
            -I arch/arm64/boot/dts/include \
            -I out/include \
            -I include \
            -I arch/arm64/include \
            -I "$DTS_DIR" \
            -undef -D__DTS__ \
            -x assembler-with-cpp -o "$TMP_DTS" \
            "$DEV_DTS_DIR/${DTS_NODE}${REV}.dts"

        out/scripts/dtc/dtc -@ -O dtb -o "$TMP_DTBO" -b 0 \
            -i "$DEV_DTS_DIR" -i scripts/dtc/include-prefixes \
            "$TMP_DTS"

        cp -f "$TMP_DTBO" "$OUT_DIR/${DTS_NODE}${REV}.dtbo"

        if command -v fdtoverlay >/dev/null 2>&1; then
            fdtoverlay -i "$BASE_DTB" -o "$OUT_DIR/${DEVICE}_full_r${REV}.dtb" "$TMP_DTBO"
            cat "$OUT_DIR/Image.gz" "$OUT_DIR/${DEVICE}_full_r${REV}.dtb" \
                > "$OUT_DIR/Image.gz-dtb-r${REV}"
        fi

        LAST_DTBO="$TMP_DTBO"
    done

    if [ "$DEVICE" = "a32" ]; then
        python3 scripts/mk_a32_dtbo.py \
            /tmp/a32_a32_eur_open_w00_r00.dtbo \
            /tmp/a32_a32_eur_open_w00_r02.dtbo \
            /tmp/a32_a32_eur_open_w00_r04.dtbo \
            "$OUT_DIR/a32_dtbo.img" 2
    fi

    if command -v fdtoverlay >/dev/null 2>&1; then
        fdtoverlay -i "$BASE_DTB" -o "$OUT_DIR/${DEVICE}_full.dtb" "$LAST_DTBO"
        cat "$OUT_DIR/Image.gz" "$OUT_DIR/${DEVICE}_full.dtb" > "$OUT_DIR/Image.gz-dtb"
    fi
fi

