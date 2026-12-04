#!/bin/sh
# MuMiSQL build driver — POSIX sh only (dash / FreeBSD sh / busybox)
set -eu

FPC="${FPC:-fpc}"
MAIN="${MAIN:-cli/mumi_cli.lpr}"
cd "$(dirname "$0")"

TARGET=; ARCH=; FEAT=full; PROF=rel; CLEAN=0

usage() {
	cat <<'EOF'
usage: build.sh <target> [options]

targets: dos16 dos32 linux nt darwin bsd

  -32      i386
  -64      x86_64
  -arm64   aarch64
  -notcp   drop TCP, keep IPX
  -nonet   drop the network layer entirely
  -dbg     debug profile
  -clean   wipe the build dir first
  -h       this text
EOF
}

for a in "$@"; do
	case "$a" in
		-h|--help) usage; exit 0 ;;
		-32)    ARCH=i386 ;;
		-64)    ARCH=x86_64 ;;
		-arm64) ARCH=aarch64 ;;
		-notcp) FEAT=notcp ;;
		-nonet) FEAT=nonet ;;
		-dbg)   PROF=dbg ;;
		-rel)   PROF=rel ;;
		-clean) CLEAN=1 ;;
		-*)     echo "unknown option: $a" >&2; exit 2 ;;
		*)
			if [ -n "$TARGET" ]; then
				echo "only one target per run" >&2; exit 2
			fi
			TARGET=$a
			;;
	esac
done

if [ -z "$TARGET" ]; then usage; exit 2; fi

# 缺省架构
case "$TARGET" in
	dos16)  DEFAULT_ARCH=i8086 ;;
	dos32)  DEFAULT_ARCH=i386 ;;
	linux|nt|bsd) DEFAULT_ARCH=x86_64 ;;
	darwin)
		case "$(uname -m)" in
			arm64|aarch64) DEFAULT_ARCH=aarch64 ;;
			*)             DEFAULT_ARCH=x86_64 ;;
		esac ;;
	*) echo "unknown target: $TARGET" >&2; exit 2 ;;
esac
if [ -z "$ARCH" ]; then ARCH=$DEFAULT_ARCH; fi

# 合法性：不合法的组合直接拒绝，不静默降级
OK=1
case "$TARGET/$ARCH" in
	dos16/i8086|dos32/i386) ;;
	linux/i386|linux/x86_64|linux/aarch64) ;;
	nt/i386|nt/x86_64) ;;
	bsd/x86_64|bsd/aarch64) ;;
	darwin/x86_64|darwin/aarch64) ;;
	*) OK=0 ;;
esac
if [ "$OK" = 0 ]; then
	echo "invalid combination: $TARGET / $ARCH" >&2
	exit 2
fi

# feature set 会改变 .ppu，所以必须进 build key
KEY="$TARGET-$ARCH-$PROF-$FEAT"
DIR="build/$KEY"

if [ "$CLEAN" = 1 ]; then rm -rf "$DIR"; fi
mkdir -p "$DIR/units"

# common.cfg + 差异 cfg 拼一份，路径全部由这里算，不写进 cfg
cat "fpc/common.cfg" "fpc/$TARGET.cfg" > "$DIR/build.cfg"

case "$FEAT" in
	notcp) EXTRA="-dMUMI_NO_TCP" ;;
	nonet) EXTRA="-dMUMI_NO_NET" ;;
	*)     EXTRA="" ;;
esac

if [ "$PROF" = dbg ]; then
	EXTRA="$EXTRA -dMUMI_DEBUG -g -gl"
else
	EXTRA="$EXTRA -Xs"
fi

echo "==> $KEY"
"$FPC" -n "@$DIR/build.cfg" -FU"$DIR/units" -FE"$DIR" $EXTRA "$MAIN"
echo "    -> $DIR/"
