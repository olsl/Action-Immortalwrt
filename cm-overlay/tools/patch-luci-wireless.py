#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SK-D849N：给 luci-mod-network 的 network/wireless.js 打补丁（源码版，未压缩）。

背景（实测）：
  1) 本机 libiwinfo 对 mtwifi 不支持 freqlist，LuCI 走硬编码回退列表
     （5G = 36..165 全列），与所选频宽无关：选 160MHz 也能挑 149 这种塞不下的信道，
     驱动会静默降到 80MHz（实测 ch149/157 只能 573/1201，160M 需要 5170-5330）。
  2) LuCI 的 setValues() 只按“索引”恢复选中项（sel.vals.selected = sel.selectedIndex），
     列表被重建后索引指向的信道就变了；改 Mode/Width 时信道下拉会被重建，
     出现“选了 44 保存成 36 / 不生效”。

补丁做两件事：
  A. 新增 _wifiChannels(band, htmode)：5G 按频宽过滤信道
       - 160MHz：只留 36..64
       - 80MHz ：留 36..64 / 100..144 / 149..161（165 只能 20MHz）
       - 20/40 ：全部保留
     2.4G 不过滤（实测本机 40MHz 正常，573Mbps）。
  B. toggleWifiHTMode / toggleWifiChannel 按“值”保留原选择，并在切频宽后联动刷新信道下拉。

用法：python3 patch-luci-wireless.py <path/to/wireless.js>
任何一处匹配失败都非零退出，避免把坏文件带进固件。
"""

import re
import sys

# ---- A: 5G 按频宽过滤 ------------------------------------------------------
SET_BWDT = re.compile(r"this\.setValues\(bwdt,\s*this\.htmodes\[mode\.value\]\);")
NEW_BWDT = (
    "const _wprev = bwdt.value;\n"
    "\t\tthis.setValues(bwdt, this.htmodes[mode.value]);\n"
    "\t\tif (_wprev && Array.prototype.some.call(bwdt.options, o => o.value === _wprev))\n"
    "\t\t\tbwdt.value = _wprev;\n"
    "\t\tthis.toggleWifiChannel(elem);"
)

SET_CHAN = re.compile(r"this\.setValues\(chan,\s*this\.channels\[band\.value\]\);")
NEW_CHAN = (
    "const _cw = elem.querySelector('.htmode');\n"
    "\t\tconst _cprev = chan.value;\n"
    "\t\tthis.setValues(chan, this._wifiChannels(band.value, _cw ? _cw.value : ''));\n"
    "\t\tif (_cprev && Array.prototype.some.call(chan.options, o => o.value === _cprev))\n"
    "\t\t\tchan.value = _cprev;"
)

ANCHOR = re.compile(r"\n(\t)checkWifiChannelRestriction: function\(elem\) \{")

HELPERS = (
    "\n\t// SK-D849N: 5G 信道按频宽过滤（160M 只有 5170-5330 能起，80M 不支持 165）\n"
    "\t_wifiChannels: function(band, htmode) {\n"
    "\t\tconst src = this.channels[band] || [];\n"
    "\t\tconst w = String(htmode || '');\n"
    "\t\tconst want160 = /160$/.test(w);\n"
    "\t\tconst want80 = /160$|80$/.test(w);\n"
    "\t\tconst out = [];\n"
    "\n"
    "\t\tfor (let i = 0; i < src.length; i += 3) {\n"
    "\t\t\tconst v = String(src[i]);\n"
    "\t\t\tconst n = Number(v);\n"
    "\n"
    "\t\t\tif (band != '5g' || v == 'auto' || v == '' || (!want160 && !want80)) {\n"
    "\t\t\t\tout.push(src[i], src[i+1], src[i+2]);\n"
    "\t\t\t\tcontinue;\n"
    "\t\t\t}\n"
    "\n"
    "\t\t\tif (want160) {\n"
    "\t\t\t\tif (n >= 36 && n <= 64)\n"
    "\t\t\t\t\tout.push(src[i], src[i+1], src[i+2]);\n"
    "\t\t\t\tcontinue;\n"
    "\t\t\t}\n"
    "\n"
    "\t\t\tif ((n >= 36 && n <= 64) || (n >= 100 && n <= 144) || (n >= 149 && n <= 161))\n"
    "\t\t\t\tout.push(src[i], src[i+1], src[i+2]);\n"
    "\t\t}\n"
    "\n"
    "\t\treturn out;\n"
    "\t},\n"
)


def fail(msg):
    sys.stderr.write("PATCH-FAILED: %s\n" % msg)
    sys.exit(2)


def balance(text):
    stack = []
    pairs = {')': '(', ']': '[', '}': '{'}
    in_str = None
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if in_str:
            if c == '\\':
                i += 2
                continue
            if c == in_str:
                in_str = None
            i += 1
            continue
        if c in ('"', "'", '`'):
            in_str = c
            i += 1
            continue
        if c in '([{':
            stack.append(c)
        elif c in ')]}':
            if not stack or stack[-1] != pairs[c]:
                return False
            stack.pop()
        i += 1
    return not stack


def main():
    if len(sys.argv) != 2:
        fail("usage: patch-luci-wireless.py <wireless.js>")
    path = sys.argv[1]
    with open(path, 'r', encoding='utf-8') as f:
        src = f.read()

    if '_wifiChannels: function' in src:
        print('already patched, skip: %s' % path)
        return 0

    src, n1 = SET_BWDT.subn(NEW_BWDT, src)
    if n1 != 1:
        fail("toggleWifiHTMode setValues(bwdt): expect 1, got %d" % n1)

    src, n2 = SET_CHAN.subn(NEW_CHAN, src)
    if n2 != 1:
        fail("toggleWifiChannel setValues(chan): expect 1, got %d" % n2)

    src, n3 = ANCHOR.subn(lambda m: HELPERS + "\n" + m.group(1) + "checkWifiChannelRestriction: function(elem) {", src)
    if n3 != 1:
        fail("anchor checkWifiChannelRestriction: expect 1, got %d" % n3)

    if not balance(src):
        fail("bracket balance broken after patch")

    with open(path, 'w', encoding='utf-8') as f:
        f.write(src)

    print('patched ok: %s (%d bytes)' % (path, len(src)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
