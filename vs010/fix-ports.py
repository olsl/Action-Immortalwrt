#!/usr/bin/env python3
"""CUCC VS010 (AP-MP02.1) 网口映射修正。

原厂/Quens 树的映射（错位一格，且多一个无插座的 lan4）：
    gmac0 (IPQ5018 GE PHY) -> wan       实际面板 LAN3
    qca8337 port1          -> lan4      插座，多余
    qca8337 port2          -> lan1      实际面板 WAN
    qca8337 port3          -> lan2      实际面板 LAN1
    qca8337 port4          -> lan3      实际面板 LAN2

修正后（与 olsl/openwrt-nss-edma 的 CMLYQ706X 完全一致，实机验证过）：
    gmac0 -> lan3   /   port2 -> wan   /   port3 -> lan1   /   port4 -> lan2
"""
import re
import sys
from pathlib import Path

DTS = Path(sys.argv[1] if len(sys.argv) > 1 else "target/linux/qualcommax/dts/ipq5018-cucc-vs010.dts")
NET = Path(sys.argv[2] if len(sys.argv) > 2 else
           "target/linux/qualcommax/ipq50xx/base-files/etc/board.d/02_network")

TARGET = {
    ("gmac0", None): "lan3",
    ("switch1", 2): "wan",
    ("switch1", 3): "lan1",
    ("switch1", 4): "lan2",
}


def fail(msg):
    print("::error::" + msg)
    sys.exit(1)


def block_range(lines, header):
    """返回 header 行到匹配 '};' 的行号区间 [start, end)。"""
    start = next((i for i, l in enumerate(lines) if l.strip() == header), None)
    if start is None:
        return None
    depth = 0
    for i in range(start, len(lines)):
        depth += lines[i].count("{") - lines[i].count("}")
        if depth == 0 and i > start:
            return start, i + 1
    return None


def set_label(lines, header, label, indent):
    rng = block_range(lines, header)
    if rng is None:
        fail(f"{DTS}: 找不到节 {header}")
    for i in range(*rng):
        if re.match(r'^\s*label\s*=\s*"', lines[i]):
            lines[i] = f'{indent}label = "{label}";\n'
            return True
    fail(f"{DTS}: {header} 里没有 label 行")


def main():
    dts = DTS.read_text()
    if 'model = "CUCC VS010";' not in dts:
        fail(f"{DTS}: 不是 CUCC VS010 的 dts")

    lines = dts.splitlines(keepends=True)

    # 1) 删掉 port@1（无物理插座的 lan4）
    rng = block_range(lines, "ethernet-port@1 {")
    if rng is None:
        fail(f"{DTS}: 找不到 ethernet-port@1，可能已被修改")
    del lines[rng[0]:rng[1] + 1]
    if any("lan4" in l for l in lines):
        fail(f"{DTS}: 删掉 port@1 后仍有 lan4 残留")

    # 2) 重新贴标签
    for (node, port), label in TARGET.items():
        header = "&gmac0 {" if node == "gmac0" else f"ethernet-port@{port} {{"
        indent = "\t" if node == "gmac0" else "\t\t\t\t"
        set_label(lines, header, label, indent)

    # 3) 校正注释，避免下一个人被误导
    out = "".join(lines).replace(
        "/* MAC0 -> IPQ5018 GE PHY (WAN) */",
        "/* MAC0 -> IPQ5018 GE PHY: 面板 LAN3 */",
    )
    out = out.replace(
        " * AP-MP02.1 like the H3C Magic NX30 and RC3000 v1: WAN is GMAC0's own GE\n"
        " * PHY, GMAC1 is the QCA8337 trunk. The stock kernel lists switch ports 1-4\n"
        " * as LAN (lan_bmp 0x1e) while the case has three LAN sockets, and which\n"
        " * socket goes where is not confirmed yet: all four switch ports are\n"
        " * declared, so a test shows the mapping.",
        " * AP-MP02.1: GMAC0 is the IPQ5018 GE PHY, GMAC1 is the QCA8337 trunk.\n"
        " * Panel order, verified on hardware (same as CMLYQ706X):\n"
        " *   LAN3 -> GMAC0, WAN -> switch port 2, LAN1 -> port 3, LAN2 -> port 4.\n"
        " * Switch port 1 has no socket on this case and is not declared.",
    )
    DTS.write_text(out)

    # 4) 02_network：cucc,vs010 从 lan1..lan4 组挪到 lan1..lan3 组
    net = NET.read_text()
    if "cucc,vs010" not in net:
        fail(f"{NET}: 没有 cucc,vs010 分支")
    if re.search(r"^\tcucc,vs010\|\\$", net, re.M):
        net = re.sub(r"^\tcucc,vs010\|\\\n", "", net, flags=re.M)
        net = net.replace("\th3c,magic-bx54-eu|\\\n", "\tcucc,vs010|\\\n\th3c,magic-bx54-eu|\\\n", 1)
        if net.count("cucc,vs010") != 1:
            fail(f"{NET}: cucc,vs010 改完后数量不是 1")
        NET.write_text(net)
    elif "cucc,vs010" in net and "\tcucc,vs010|\\\n\th3c,magic-bx54-eu" not in net:
        fail(f"{NET}: cucc,vs010 存在但位置不符合预期，请人工确认")

    print("== 修改后的网口段 ==")
    txt = DTS.read_text()
    for m in re.finditer(r"^\t\t\tethernet-port@\d+ \{.*?^\t\t\t\};", txt, re.M | re.S):
        print(m.group(0))
    print('gmac0 label: ' + re.search(r'&gmac0 \{.*?label = "(\w+)";', txt, re.S).group(1))
    print("== 02_network ==")
    for l in NET.read_text().splitlines()[:30]:
        if "cucc" in l or "set_interfaces" in l:
            print(l)


if __name__ == "__main__":
    main()