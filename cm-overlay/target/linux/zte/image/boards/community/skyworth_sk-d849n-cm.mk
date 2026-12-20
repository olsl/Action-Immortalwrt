# SPDX-License-Identifier: GPL-2.0-only
#
# Skyworth SK-D849N CM (China Mobile GPON/XG-PON ONU + MT7916AN Wi-Fi 6, vid=2):
# ZX279133, 512 MiB DDR, 256 MiB SPI-NAND.
#
# 单槽（single-slot）布局，套用上游 stock-zxboot 的 shared-UBI 设备族
# `Device/zte-xgpon-onu-zxboot-ubi`：
#   - kernel 槽 = 原厂 kernel1（32M @ 0x2200000）。构建时内核会被
#     `zte-onu-kernel-slot 0x2000000` 封成 0x99999999 头的 pure-FIT 槽包
#     （rootfs_size=0），这正是 stock zxboot 唯一认的格式。
#   - 系统盘 = osgi0(30M@0x6000000) + osgi1(30M@0x7e00000) +
#     plugin_data(96M@0x9c00000) 三块物理连续区域合并成一个
#     `compatible = "linux,ubi"` 分区，共 156M（0x6000000..0xfc00000），
#     上面动态建 ubi0:rootfs(SquashFS) + ubi0:rootfs_data(UBIFS)。
#   - 原厂 u-boot / kernel0 / others / parameter tags / usercfg / middleware /
#     wlan / phoneapp0-1 / awifi 全部 read-only 保留：kernel0 是回原厂的兜底，
#     "wlan" 是本机无线校准来源。
#   - 引导选择靠 others 的 0x2c 单字节：'1'→kernel1（本固件），'0'→kernel0（原厂）。
#     首次刷入由 PC 端脚本置 '1'，之后 sysupgrade 一直沿用。
#
# Wi-Fi：MTK 闭源 mtwifi（kmod-zte-mt7916-mtwifi，由 workflow 从历史提交恢复）。
# 校准走 zte-mtwifi-support 的 preinit，本仓库 files/lib/preinit 里有一份覆盖版：
# 优先从只读 "wlan" 分区抽本机 4 KiB 校准，抽不到用内置默认校准兜底。
# 1x 2.5G RTL8221B/RTL8226 (@ MDIO1 PHY5) + 3x 1G + dual USB + GN28L95 BOSA.

define Device/skyworth_sk-d849n-cm
  $(Device/zte-xgpon-onu-zxboot-ubi)
  DEVICE_VENDOR := Skyworth
  DEVICE_MODEL := SK-D849N CM
  DEVICE_DTS := zx279133-skyworth-d849n-cm
  # stock zxboot 按 #conf@133 取 FIT 配置（与 SK-D840N 同款），不设它 zxboot 找不到配置
  DEVICE_DTS_CONFIG := conf@133
  # sysupgrade tar 目录名必须等于运行时 board_name("skyworth,sk-d849n" 逗号换下划线)，
  # 否则 nand_do_platform_check 报 invalid sysupgrade file
  BOARD_NAME := skyworth_sk-d849n
  DEVICE_PACKAGES += \
	wpad-openssl iwinfo wireless-tools luci-mod-network \
	kmod-nft-tproxy kmod-nft-socket kmod-inet-diag kmod-nf-conntrack-netlink \
	kmod-tcp-bbr \
	kmod-fs-ext4 kmod-fs-vfat kmod-fs-exfat kmod-fs-ntfs3 \
	kmod-nls-utf8 kmod-nls-cp437 kmod-nls-iso8859-1 \
	kmod-usb-net-rndis kmod-usb-net-cdc-ncm kmod-usb-net-cdc-ether
  # 同时接受 CM 新名与本机实测的 board_name，方便从现有 ZWRT 直接 sysupgrade
  SUPPORTED_DEVICES += skyworth,sk-d849n-cm skyworth,sk-d849n
  # 内存引导包（首次安装/救砖）：initramfs FIT 也封 0x99999999 槽头，可直接写 kernel1。
  # 关键：它的 DTS 与正式固件完全一致（156M 合并分区），所以引导起来就能直接
  # ubiformat/sysupgrade 建盘，不会出现「引导内核与系统内核分区表不一致」。
  KERNEL_INITRAMFS = kernel-bin | gzip | fit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb with-initrd | zte-onu-kernel-slot 0x2000000

  # 额外产出一个「整块 UBI 镜像」：原厂系统里没有 ubiformat/ubimkvol/ubiupdatevol，
  # 只有 nandwrite。有了这个包，在原厂 shell 里一条命令就能写好系统盘：
  #   nandwrite -p /dev/mtd<ubi 分区> <img>-rootfs.ubi
  IMAGES += rootfs.ubi
endef
TARGET_DEVICES += skyworth_sk-d849n-cm

# 整块 UBI 镜像：rootfs(30M, squashfs) + rootfs_data(空, 首挂自动格式化)
# 参数与 DTS 里的合并分区严格一致：0x6000000..0xfc00000 = 0x9c00000，PEB 128KiB，页 2KiB
define Build/d849n-whole-ubi
	sh $(TOPDIR)/target/linux/zte/scripts/d849n-mkubi.sh $(STAGING_DIR_HOST) "$(IMAGE_ROOTFS)" "$@" 0x9c00000 0x20000 2048 || { \
		echo "WARN: 整块 UBI 镜像生成失败（不影响 sysupgrade 主产物）"; \
		rm -f "$@"; }
endef
IMAGE/rootfs.ubi := d849n-whole-ubi
