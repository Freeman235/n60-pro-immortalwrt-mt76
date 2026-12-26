#!/usr/bin/env python3
"""Apply user's 3 custom DNS optimizations to latest Passwall (idempotent, fail-fast)."""

import pathlib
import sys


def replace_once(text: str, old: str, new: str, label: str) -> str:
    count = text.count(old)
    if count != 1:
        raise RuntimeError(f"[{label}] expected 1 match for anchor, found {count}:\n{old}")
    return text.replace(old, new, 1)


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit(f"Usage: {sys.argv[0]} <passwall_share_dir>")

    pw_dir = pathlib.Path(sys.argv[1])
    if not pw_dir.is_dir():
        raise SystemExit(f"Directory not found: {pw_dir}")

    # 1. app.sh: disable ChinaDNS-NG IPv6 loopback listen
    app_sh = pw_dir / "app.sh"
    src = app_sh.read_text(encoding="utf-8")
    target = '\t\tchina_ng_listen="${china_ng_listen},::1#${china_ng_listen_port}"'
    patched = '\t\t# china_ng_listen="${china_ng_listen},::1#${china_ng_listen_port}"'
    if patched not in src:
        src = replace_once(src, target, patched, "app.sh:china_ng_listen")
        app_sh.write_text(src, encoding="utf-8", newline="\n")
        print("[OK] Patched app.sh")
    else:
        print("[SKIP] app.sh already patched")

    # 2. helper_chinadns_add.lua: dual trust DNS + no-ipv6 ip:non_china + cache tuning + verdict-cache 8192
    ch_lua = pw_dir / "helper_chinadns_add.lua"
    src = ch_lua.read_text(encoding="utf-8")

    trust_anchor = 'local DNS_TRUST = var["-DNS_TRUST"]\n'
    trust_add = (
        'local DNS_TRUST = var["-DNS_TRUST"]\n'
        'if DNS_TRUST == "tcp://1.1.1.1#53" then\n'
        '\tDNS_TRUST = "tcp://1.1.1.1#53,tcp://8.8.8.8#53"\n'
        'end\n'
    )
    if 'tcp://1.1.1.1#53,tcp://8.8.8.8#53' not in src:
        src = replace_once(src, trust_anchor, trust_add, "helper_chinadns_add.lua:DNS_TRUST")

    cache_anchor = 'if DEFAULT_TAG == "none" then\n\ttable.insert(config_lines, "verdict-cache 5000")\nend'
    cache_add = (
        'if NO_IPV6_TRUST == "1" and CHNLIST == "direct" then\n'
        '\ttable.insert(config_lines, "no-ipv6 ip:non_china")\n'
        'end\n\n'
        'table.insert(config_lines, "cache 8192")\n'
        'table.insert(config_lines, "cache-stale 86400")\n'
        'table.insert(config_lines, "cache-refresh 20")\n'
        'table.insert(config_lines, "cache-min-ttl 60")\n'
        'table.insert(config_lines, "cache-max-ttl 3600")\n'
        'table.insert(config_lines, "cache-nodata-ttl 300")\n'
        'table.insert(config_lines, "timeout-sec 3")\n\n'
        'if DEFAULT_TAG == "none" then\n'
        '\ttable.insert(config_lines, "verdict-cache 8192")\n'
        'end'
    )
    if 'verdict-cache 8192' not in src:
        src = replace_once(src, cache_anchor, cache_add, "helper_chinadns_add.lua:cache")

    ch_lua.write_text(src, encoding="utf-8", newline="\n")
    print("[OK] Patched helper_chinadns_add.lua")

    # 3. helper_dnsmasq.lua: force cache-size=0 and skip all-servers when USE_CHINADNS_NG == "1"
    dm_lua = pw_dir / "helper_dnsmasq.lua"
    src = dm_lua.read_text(encoding="utf-8")

    copy_anchor = (
        '\t\t\tconf_lines = copy_instance({["-LISTEN_PORT"] = LISTEN_PORT, '
        '["-TMP_DNSMASQ_PATH"] = TMP_DNSMASQ_PATH, ["-return"] = "1"})'
    )
    copy_add = (
        copy_anchor + '\n'
        '\t\t\tif USE_CHINADNS_NG == "1" then\n'
        '\t\t\t\tlocal filtered = {}\n'
        '\t\t\t\tfor _, line in ipairs(conf_lines) do\n'
        '\t\t\t\t\tif line:find("cache-size=", 1, true) ~= 1 then\n'
        '\t\t\t\t\t\ttable.insert(filtered, line)\n'
        '\t\t\t\t\tend\n'
        '\t\t\t\tend\n'
        '\t\t\t\tconf_lines = filtered\n'
        '\t\t\t\ttable.insert(conf_lines, "cache-size=0")\n'
        '\t\t\tend'
    )
    if 'table.insert(conf_lines, "cache-size=0")' not in src:
        src = replace_once(src, copy_anchor, copy_add, "helper_dnsmasq.lua:cache-size")

    all_anchor = '\t\t\ttinsert(conf_lines, "all-servers")'
    all_add = (
        '\t\t\tif USE_CHINADNS_NG ~= "1" then\n'
        '\t\t\t\ttinsert(conf_lines, "all-servers")\n'
        '\t\t\tend'
    )
    if 'if USE_CHINADNS_NG ~= "1" then' not in src:
        src = replace_once(src, all_anchor, all_add, "helper_dnsmasq.lua:all-servers")

    dm_lua.write_text(src, encoding="utf-8", newline="\n")
    print("[OK] Patched helper_dnsmasq.lua")


if __name__ == "__main__":
    main()
