#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Thin wrapper: run Google's r8.jar as the `d8` dexer required by
# poc/snusnu-persist-app/build.sh (which resolves `d8` from PATH or $D8).
#
# Obtain r8.jar from Maven Central:
#   https://repo1.maven.org/maven2/com/android/tools/r8/<version>/r8-<version>.jar
#
# Usage: set R8_JAR to your r8.jar path, then point $D8 at this script:
#   R8_JAR=~/toolchains/android/r8.jar D8=$(pwd)/tools/d8-wrapper.sh \
#     ./poc/snusnu-persist-app/build.sh
set -eu
R8_JAR="${R8_JAR:-$HOME/toolchains/android/r8.jar}"
[ -f "$R8_JAR" ] || { echo "ERROR: r8.jar not found at $R8_JAR (set R8_JAR)" >&2; exit 2; }
exec java -cp "$R8_JAR" com.android.tools.r8.D8 "$@"
