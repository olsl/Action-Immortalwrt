#!/bin/bash
#
# diy-part1 for 360T7 5.4-v2 build (padavanonly immortalwrt-mt798x-24.10, branch 2410)
# Derived from diy-part1-5.4-v2.sh: the KST WF3000A DTS/IMAGE_SIZE patch part is
# dropped. 360T7 (mt7981-360-t7-108M) is a native target of this source tree and
# needs no partition patch; running that part here would abort on `set -e`.
#
# mac80211 fix: backports-6.12.6 unconditionally includes <linux/args.h>,
# which only exists since kernel 6.4 -> fatal on kernel 5.4
# (backport-include/linux/string.h:4). Backports tarball ships no args.h.
# Fix: add a patch providing backport-include/linux/args.h with the
# upstream v6.6 header content. New-file patch -> always applies cleanly.
#
set -e

echo "==> Adding args.h backport stub patch for backports-6.12.6 on kernel 5.4"
mkdir -p package/kernel/mac80211/patches/build
cat > package/kernel/mac80211/patches/build/013-add-args-h-backport.patch <<'PATCH'
--- /dev/null
+++ b/backport-include/linux/args.h
@@ -0,0 +1,26 @@
+/* SPDX-License-Identifier: GPL-2.0 */
+
+#ifndef _LINUX_ARGS_H
+#define _LINUX_ARGS_H
+
+/*
+ * How do these macros work?
+ *
+ * In __COUNT_ARGS() _0 to _12 are just placeholders from the start
+ * in order to make sure _n is positioned over the correct number
+ * from 12 to 0 (depending on X, which is a variadic argument list).
+ * They serve no purpose other than occupying a position. Since each
+ * macro parameter must have a distinct identifier, those identifiers
+ * are as good as any.
+ *
+ * In COUNT_ARGS() we use actual integers, so __COUNT_ARGS() returns
+ * that as _n.
+ */
+
+/* This counts to 12. Any more, it will return 13th argument. */
+#define __COUNT_ARGS(_0, _1, _2, _3, _4, _5, _6, _7, _8, _9, _10, _11, _12, _n, X...) _n
+#define COUNT_ARGS(X...) __COUNT_ARGS(, ##X, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0)
+
+/* Concatenate two parameters, but allow them to be expanded beforehand. */
+#define __CONCAT(a, b) a ## b
+#define CONCATENATE(a, b) __CONCAT(a, b)
+
+#endif	/* _LINUX_ARGS_H */
PATCH
echo "==> args.h stub patch written:"
head -4 package/kernel/mac80211/patches/build/013-add-args-h-backport.patch
