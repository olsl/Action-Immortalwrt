# SPDX-License-Identifier: GPL-2.0-only
#
# Skyworth SK-D849N CM (China Mobile GPON/XG-PON ONU + MT7916AN Wi-Fi 6, vid=2):
# ZX279133, 512 MiB DDR, 256 MiB SPI-NAND.
#
# 无损双系统布局：原厂 u-boot / kernel0 / others / parameter tags / usercfg /
# middleware / wlan / phoneapp0-1 / osgi0-1 / awifi 全部 read-only 保留，
# 只占用原厂空闲的 kernel1 (32M @ 0x2200000) 与 plugin_data UBI (96M @ 0x9c00000)。
# 刷坏时在 U-Boot 里把 bootcmd 切回原厂即可，原厂数据分区一个字节都不会被动。
#
# Wi-Fi：next 分支内核内的主线 mt7915e (mt76) + 板级 hotplug 从只读 "wlan"
# 分区提取本机 4 KiB 射频校准；取不到时回落到 base-files 内置的
# mt7916_eeprom_default.bin（本机原厂校准已损毁的机器靠这个兜底）。
# 1x 2.5G RTL8221B/RTL8226 (@ MDIO1 PHY5) + 3x 1G + dual USB + GN28L95 BOSA。

define Device/skyworth_sk-d849n-cm
  $(Device/zte-xgpon-onu-nand-ubi)
  DEVICE_VENDOR := Skyworth
  DEVICE_MODEL := SK-D849N CM
  DEVICE_DTS := zx279133-skyworth-d849n-cm
  KERNEL_SIZE := 32768k
  DEVICE_PACKAGES += \
	wpad-openssl iw wifi-scripts wireless-regdb \
	kmod-mt7915e \
	kmod-nft-tproxy kmod-nft-socket kmod-inet-diag kmod-nf-conntrack-netlink \
	kmod-tcp-bbr \
	kmod-fs-ext4 kmod-fs-vfat kmod-fs-exfat kmod-fs-ntfs3 \
	kmod-nls-utf8 kmod-nls-cp437 kmod-nls-iso8859-1 \
	kmod-usb-net-rndis kmod-usb-net-cdc-ncm kmod-usb-net-cdc-ether
  # 同时接受 CM 新名与本机实测的 board_name，方便从现有 ZWRT 直接 sysupgrade
  SUPPORTED_DEVICES += skyworth,sk-d849n-cm skyworth,sk-d849n
endef
TARGET_DEVICES += skyworth_sk-d849n-cm
