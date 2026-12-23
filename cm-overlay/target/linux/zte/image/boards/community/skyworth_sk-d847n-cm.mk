# SPDX-License-Identifier: GPL-2.0-only
#
# Skyworth SK-D847N CM (China Mobile GPON/XG-PON ONU + MT7916AN Wi-Fi 6, vid=2):
# ZX279133, 512 MiB DDR, 256 MiB SPI-NAND.
#
# 单槽（single-slot）+ 196M 跨段 concat 布局，套用上游 stock-zxboot 的
# shared-UBI 设备族 `Device/zte-xgpon-onu-zxboot-ubi`：
#   - kernel 槽 = 原厂 kernel1（32M @ 0x2200000）。构建时内核会被
#     `zte-onu-kernel-slot 0x2000000` 封成 0x99999999 头的 pure-FIT 槽包
#     （rootfs_size=0），这正是 stock zxboot 唯一认的格式。
#   - 系统盘 = 196M 跨段 UBI（reg <0x0 0xc400000>），由内核 mtd-concat 驱动
#     （CONFIG_MTD_OF_CONCAT，patches-7.3/264-mtd-of-concat-driver.patch）
#     把两块不连续的区域拼起来：
#       ubiconcat0 32M  @0x00200000（回收原厂 kernel0）
#       ubiconcat1 164M @0x05c00000（phoneapp0/1 + osgi0/1 + plugin_data + awifi）
#     上面动态建 ubi0:rootfs(SquashFS) + ubi0:rootfs_data(UBIFS)。
#   - 夹在两段之间的 kernel1 / others / parameter tags / usercfg / middleware /
#     wlan 全部 read-only 原位保留：ubiformat 只碰 ubi，碰不到它们；
#     "wlan" 是本机无线校准来源。
#   - 代价：kernel0 报命槽不再存在，回原厂只能靠备份的 kernel0 + others 0x2c=0
#     从 U-Boot 用 TFTP 回灌。刷机前必须先备份 kernel0。
#   - 引导选择靠 others 的 0x2c 单字节：'1'→kernel1（本固件），'0'→kernel0（原厂）。
#     首次刷入由 PC 端脚本置 '1'，之后 sysupgrade 一直沿用。
#
# Wi-Fi：MTK 闭源 mtwifi（kmod-zte-mt7916-mtwifi，由 workflow 从历史提交恢复）。
# 校准走 zte-mtwifi-support 的 preinit，本仓库 files/lib/preinit 里有一份覆盖版：
# 优先从只读 "wlan" 分区抽本机 4 KiB 校准，抽不到用内置默认校准兜底。
# 1x 2.5G RTL8221B/RTL8226 (@ MDIO1 PHY5) + 3x 1G + dual USB + GN28L95 BOSA.

define Device/skyworth_sk-d847n-cm
  $(Device/zte-xgpon-onu-zxboot-ubi)
  DEVICE_VENDOR := Skyworth
  DEVICE_MODEL := SK-D847N CM
  DEVICE_DTS := zx279133-skyworth-d847n-cm
  # stock zxboot 按 #conf@133 取 FIT 配置（与 SK-D840N 同款），不设它 zxboot 找不到配置
  DEVICE_DTS_CONFIG := conf@133
  # sysupgrade tar 目录名必须等于运行时 board_name("skyworth,sk-d849n" 逗号换下划线)，
  # 否则 nand_do_platform_check 报 invalid sysupgrade file
  BOARD_NAME := skyworth_sk-d847n
  DEVICE_PACKAGES += \
	wpad-openssl iwinfo wireless-tools luci-mod-network \
	kmod-nft-tproxy kmod-nft-socket kmod-inet-diag kmod-nf-conntrack-netlink \
	kmod-tcp-bbr \
	kmod-fs-ext4 kmod-fs-vfat kmod-fs-exfat kmod-fs-ntfs3 \
	kmod-nls-utf8 kmod-nls-cp437 kmod-nls-iso8859-1 \
	kmod-usb-net-rndis kmod-usb-net-cdc-ncm kmod-usb-net-cdc-ether
  # 同时接受 CM 新名与本机实测的 board_name，方便从现有 ZWRT 直接 sysupgrade
  # 兼容项：847 上现在跑的就是 849 CM 固件（board_name=skyworth,sk-d849n），
  # 不列这一项的话，从现状 sysupgrade 过来会被判 invalid sysupgrade file。
  SUPPORTED_DEVICES += skyworth,sk-d847n-cm skyworth,sk-d847n skyworth,sk-d849n
  # 内存引导包（首次安装/救砖）：initramfs FIT 也封 0x99999999 槽头，可直接写 kernel1。
  # 关键：它的 DTS 与正式固件完全一致（196M 跨段分区），所以引导起来就能直接
  # ubiformat/sysupgrade 建盘，不会出现「引导内核与系统内核分区表不一致」。
  KERNEL_INITRAMFS = kernel-bin | gzip | fit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb with-initrd | zte-onu-kernel-slot 0x2000000

endef
TARGET_DEVICES += skyworth_sk-d847n-cm
