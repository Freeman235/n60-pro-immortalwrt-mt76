# Netcore N60 Pro — Open-Source mt76 ImmortalWrt 24.10 Build
# Built via GitHub Actions for zero-bootloader-risk upgrade from PadavanOnly NMBM layout.
# Contains NO credentials, passwords, tokens, or proxy node keys.

- **Target**: `mediatek/filogic` — `netcore,n60-pro`
- **Base**: Official `immortalwrt/immortalwrt` (`openwrt-24.10`, kernel 6.6)
- **Wi-Fi Driver**: Open-source `mt76` (`kmod-mt7915e` + `mt7986` + WO firmware) — eliminates closed-source `mt_wifi` vulnerabilities (e.g. SAEnguine)
- **Hardware Offload**: PPE v2 (`flow_offloading_hw=1`) + WED v2 (`options mt7915e wed_enable=Y`) + FullCone NAT (`firewall4`) + BBR
- **NMBM Compatibility**: Preserves existing PadavanOnly NMBM `ubi` (`0x7280000`) & `sysupgrade.bin` (`nand_do_upgrade`) layout — no bootloader flash required
- **Included Apps**: Passwall (latest, with `hysteria`, `xray-core`, `geoview`, `sing-box`, `chinadns-ng`, `ss-rust`, `v2ray-geodata`), DDNS (Oray/DuckDNS/Cloudflare/Aliyun/DNSPod), VLMCSD, wrtbwmon, ttyd, MaoFan (theme + app + data + stun), eqos (disabled by default)
- **Baked Customizations**:
  - `etc/modules.conf`: `options mt7915e wed_enable=Y`
  - `etc/sysctl.d/99-hysteria2-perf.conf`: BBR + Hysteria2 buffer tuning
  - `etc/sysupgrade.conf`: preserves `/etc/modules.conf`, sysctl, `/etc/maofan/`, `direct_host` across future upgrades
  - `scripts/patch_passwall.py`: re-applies ChinaDNS-NG & dnsmasq custom DNS optimizations on top of latest Passwall
