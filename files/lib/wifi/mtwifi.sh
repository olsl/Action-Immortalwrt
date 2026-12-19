#!/bin/sh
#
# Copyright (C) 2023, hanwckf <hanwckf@vip.qq.com>
#

append DRIVERS "mtwifi"

detect_mtwifi() {
	local ifname band hwmode htmode htbsscoex ssid dbdc_main channel
	config_load wireless
	[ -d "/sys/module/mt_wifi" ] || return
	for dev in $(l1util list); do
		ifname="$(l1util get ${dev} main_ifname)"
		[ -n "$ifname" ] || continue
		# 已有任意 wifi-device 绑定该 phy：保留用户/出厂配置，绝不覆盖
		uci -q show wireless | grep -qE "^wireless\.[^=]*\.(phy|device)='${ifname}'$" && continue
		# SK-D849N (MT7916 DBDC): ra0 = 5GHz, rax0 = 2.4GHz; token1 = rax0 = dbdc_main
		if [ "$ifname" = "ra0" ]; then
			band="5g"; hwmode="11a"; htmode="HE80"; htbsscoex="0"; ssid="ImmortalWrt-5G"; dbdc_main="0"; channel="153"
		else
			band="2g"; hwmode="11g"; htmode="HE20"; htbsscoex="1"; ssid="ImmortalWrt-2.4G"; dbdc_main="1"; channel="6"
		fi
		uci -q batch <<-EOF
			set wireless.${dev}=wifi-device
			set wireless.${dev}.type=mtwifi
			set wireless.${dev}.phy=${ifname}
			set wireless.${dev}.hwmode=${hwmode}
			set wireless.${dev}.band=${band}
			set wireless.${dev}.dbdc_main=${dbdc_main}
			set wireless.${dev}.channel=${channel}
			set wireless.${dev}.txpower=100
			set wireless.${dev}.htmode=${htmode}
			set wireless.${dev}.country=CN
			set wireless.${dev}.mu_beamformer=1
			set wireless.${dev}.noscan=${htbsscoex}
			set wireless.${dev}.serialize=1

			set wireless.default_${dev}=wifi-iface
			set wireless.default_${dev}.device=${dev}
			set wireless.default_${dev}.network=lan
			set wireless.default_${dev}.mode=ap
			set wireless.default_${dev}.ssid=${ssid}
			set wireless.default_${dev}.encryption=none
		EOF
		uci -q commit wireless
	done
}
