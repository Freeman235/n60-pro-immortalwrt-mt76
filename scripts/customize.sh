#!/usr/bin/env bash
set -euo pipefail

# Run from inside the cloned immortalwrt source tree.
# Expects REPO_DIR pointing to this configuration repository.
REPO_DIR="${REPO_DIR:?REPO_DIR must be set}"

echo "=== 1. Verify CONFIG_MTD_NAND_MTK_BMT=y in filogic/config-6.6 ==="
grep -q '^CONFIG_MTD_NAND_MTK_BMT=y$' target/linux/mediatek/filogic/config-6.6 \
  || { echo "ERROR: CONFIG_MTD_NAND_MTK_BMT=y not enabled!"; exit 1; }

echo "=== 2. Patch Netcore N60 Pro for existing PadavanOnly NMBM + sysupgrade.bin U-Boot ==="
python3 - <<'PY'
import pathlib, re

# 2a. DTS: restore mediatek,nmbm + 0x7280000 ubi partition, remove root=/dev/fit0
dts_path = pathlib.Path("target/linux/mediatek/dts/mt7986a-netcore-n60-pro.dts")
dts = dts_path.read_text(encoding="utf-8")

chosen_old = (
    '\tchosen {\n'
    '\t\tbootargs = "root=/dev/fit0 rootwait";\n'
    '\t\trootdisk = <&ubi_rootdisk>;\n'
    '\t\tstdout-path = "serial0:115200n8";\n'
    '\t};'
)
chosen_new = (
    '\tchosen {\n'
    '\t\tstdout-path = "serial0:115200n8";\n'
    '\t};'
)
assert dts.count(chosen_old) == 1, "DTS chosen block mismatch"
dts = dts.replace(chosen_old, chosen_new, 1)

spi_old = (
    '\t\tspi-tx-bus-width = <4>;\n'
    '\t\tspi-rx-bus-width = <4>;\n'
)
spi_new = (
    '\t\tspi-tx-bus-width = <4>;\n'
    '\t\tspi-rx-bus-width = <4>;\n\n'
    '\t\tmediatek,nmbm;\n'
    '\t\tmediatek,bmt-max-ratio = <1>;\n'
    '\t\tmediatek,bmt-max-reserved-blocks = <64>;\n'
)
assert dts.count(spi_old) == 1, "DTS spi block mismatch"
dts = dts.replace(spi_old, spi_new, 1)

ubi_old = (
    '\t\t\tpartition@580000 {\n'
    '\t\t\t\tlabel = "ubi";\n'
    '\t\t\t\treg = <0x0580000 0x7a80000>;\n'
    '\t\t\t\tcompatible = "linux,ubi";\n\n'
    '\t\t\t\tvolumes {\n'
    '\t\t\t\t\tubi_rootdisk: ubi-volume-fit {\n'
    '\t\t\t\t\t\tvolname = "fit";\n'
    '\t\t\t\t\t};\n'
    '\t\t\t\t};\n'
    '\t\t\t};'
)
ubi_new = (
    '\t\t\tpartition@580000 {\n'
    '\t\t\t\tlabel = "ubi";\n'
    '\t\t\t\treg = <0x0580000 0x7280000>;\n'
    '\t\t\t};'
)
assert dts.count(ubi_old) == 1, "DTS ubi block mismatch"
dts = dts.replace(ubi_old, ubi_new, 1)
dts_path.write_text(dts, encoding="utf-8", newline="\n")
print("[OK] Patched mt7986a-netcore-n60-pro.dts")

# 2b. filogic.mk: emit sysupgrade.bin (sysupgrade-tar) with open-source mt76 packages
mk_path = pathlib.Path("target/linux/mediatek/image/filogic.mk")
mk = mk_path.read_text(encoding="utf-8")
pattern = re.compile(r"define Device/netcore_n60-pro\n.*?endef", re.DOTALL)
matches = pattern.findall(mk)
assert len(matches) == 1, f"Expected 1 Device/netcore_n60-pro block, found {len(matches)}"
mk_new = (
    "define Device/netcore_n60-pro\n"
    "  DEVICE_VENDOR := Netcore\n"
    "  DEVICE_MODEL := N60 Pro\n"
    "  DEVICE_DTS := mt7986a-netcore-n60-pro\n"
    "  DEVICE_DTS_DIR := ../dts\n"
    "  BLOCKSIZE := 128k\n"
    "  PAGESIZE := 2048\n"
    "  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata\n"
    "  DEVICE_PACKAGES := kmod-mt7915e kmod-mt7986-firmware mt7986-wo-firmware kmod-usb3 automount kmod-usb-ledtrig-usbport\n"
    "endef"
)
mk = pattern.sub(mk_new, mk, count=1)
mk_path.write_text(mk, encoding="utf-8", newline="\n")
print("[OK] Patched filogic.mk")

# 2c. platform.sh: move netcore,n60-pro from fit_do_upgrade to nand_do_upgrade
plat_path = pathlib.Path("target/linux/mediatek/filogic/base-files/lib/upgrade/platform.sh")
plat = plat_path.read_text(encoding="utf-8")
assert plat.count("\tnetcore,n60-pro|\\\n") == 1, "platform.sh netcore,n60-pro entry mismatch"
plat = plat.replace("\tnetcore,n60-pro|\\\n", "", 1)

# Insert right before the fallback case inside platform_do_upgrade
target_case = '\t*)\n\t\tnand_do_upgrade "$1"\n\t\t;;'
insert_case = (
    '\tnetcore,n60-pro)\n'
    '\t\tCI_UBIPART="ubi"\n'
    '\t\tCI_KERNPART="kernel"\n'
    '\t\tCI_ROOTPART="rootfs"\n'
    '\t\tnand_do_upgrade "$1"\n'
    '\t\t;;\n'
    '\t*)\n'
    '\t\tnand_do_upgrade "$1"\n'
    '\t\t;;'
)
assert plat.count(target_case) == 1, "platform.sh fallback case mismatch"
plat = plat.replace(target_case, insert_case, 1)
plat_path.write_text(plat, encoding="utf-8", newline="\n")
print("[OK] Patched platform.sh")
PY

echo "=== 3. Add Passwall feeds ==="
{
  echo "src-git passwall_packages https://github.com/Openwrt-Passwall/openwrt-passwall-packages.git;main"
  echo "src-git passwall_luci https://github.com/Openwrt-Passwall/openwrt-passwall.git;main"
} >> feeds.conf.default

./scripts/feeds update -a

echo "=== 3b. Upgrade Go toolchain feed to 1.27 (required by geoview/hysteria/xray/sing-box) ==="
rm -rf feeds/packages/lang/golang
git clone --depth=1 -b 27.x https://github.com/sbwml/packages_lang_golang feeds/packages/lang/golang
grep -E '^(GO_VERSION_MAJOR_MINOR|GO_VERSION_PATCH):=' feeds/packages/lang/golang/golang/Makefile
./scripts/feeds update -i

echo "=== 4. Remove duplicate older proxy packages from feeds/packages so passwall_packages wins ==="
for pkg in chinadns-ng dns2socks geoview hysteria ipt2socks microsocks naiveproxy shadow-tls shadowsocks-rust shadowsocksr-libev simple-obfs sing-box tcping v2ray-geodata v2ray-plugin xray-core xray-plugin; do
  rm -rf "feeds/packages/net/$pkg" "feeds/packages/utils/$pkg"
done
rm -rf feeds/luci/applications/luci-app-passwall

./scripts/feeds install -a
./scripts/feeds install -a -f -p passwall_packages
./scripts/feeds install -a -f -p passwall_luci

echo "=== 5. Clone MaoFan (v1.3.4+) and wrtbwmon packages ==="
mkdir -p package/custom
git clone --depth=1 https://github.com/huladabang/luci-theme-maofan.git /tmp/maofan
cp -r /tmp/maofan/packages/* package/custom/
rm -rf /tmp/maofan

git clone --depth=1 https://github.com/brvphoenix/wrtbwmon.git /tmp/wrtbwmon
cp -r /tmp/wrtbwmon/wrtbwmon package/custom/
rm -rf /tmp/wrtbwmon

git clone --depth=1 https://github.com/brvphoenix/luci-app-wrtbwmon.git /tmp/luci-app-wrtbwmon
cp -r /tmp/luci-app-wrtbwmon/luci-app-wrtbwmon package/custom/
rm -rf /tmp/luci-app-wrtbwmon

echo "=== 6. Apply custom Passwall DNS optimizations ==="
python3 "$REPO_DIR/scripts/patch_passwall.py" "feeds/passwall_luci/luci-app-passwall/root/usr/share/passwall"

echo "=== 7. Copy non-secret static files/ overlay ==="
rm -rf files
cp -r "$REPO_DIR/files" ./files
chmod 0755 files/etc/uci-defaults/99-n60pro-mt76-defaults

echo "=== 8. Embed official prebuilt shadowsocks-rust static musl binaries (avoids LLVM/Rust compile) ==="
SS_RUST_VER="v$(sed -n 's/^PKG_VERSION:=//p' feeds/passwall_packages/shadowsocks-rust/Makefile | head -n 1)"
if [ "$SS_RUST_VER" = "v" ] || [ -z "$SS_RUST_VER" ]; then
  SS_RUST_VER="v1.25.0"
fi
echo "Using shadowsocks-rust version: ${SS_RUST_VER}"
SS_TAR="shadowsocks-${SS_RUST_VER}.aarch64-unknown-linux-musl.tar.xz"
SS_BASE="https://github.com/shadowsocks/shadowsocks-rust/releases/download/${SS_RUST_VER}"
mkdir -p /tmp/ss-rust files/usr/bin
curl -fsSL -o "/tmp/ss-rust/${SS_TAR}" "${SS_BASE}/${SS_TAR}"
curl -fsSL -o "/tmp/ss-rust/${SS_TAR}.sha256" "${SS_BASE}/${SS_TAR}.sha256"
EXPECTED_SHA="$(awk '{print $1}' "/tmp/ss-rust/${SS_TAR}.sha256" | head -n 1)"
echo "${EXPECTED_SHA}  /tmp/ss-rust/${SS_TAR}" | sha256sum -c -
tar -xJf "/tmp/ss-rust/${SS_TAR}" -C /tmp/ss-rust sslocal ssserver
cp /tmp/ss-rust/sslocal /tmp/ss-rust/ssserver files/usr/bin/
chmod 0755 files/usr/bin/sslocal files/usr/bin/ssserver
rm -rf /tmp/ss-rust
ls -lh files/usr/bin/sslocal files/usr/bin/ssserver
file files/usr/bin/sslocal files/usr/bin/ssserver

echo "=== Customize done ==="
