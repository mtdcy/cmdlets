#!/bin/bash

# shellcheck shell=bash
# shellcheck disable=SC2018
# shellcheck disable=SC2019
# shellcheck disable=SC2031
# shellcheck disable=SC2054
# shellcheck disable=SC2086
# shellcheck disable=SC2115
# shellcheck disable=SC2154

set -e -o pipefail

# bash 3.2
{
    export BASH_COMPAT=3.2  # bash 4.3+
    shopt -s compat32       # bash 5.0+
} 2> /dev/null || true

umask  0022
export LANG=C

# public options    =
      CMDLET_LOGGING=${CMDLET_LOGGING:-tty}     # tty,plain,silent
      CMDLET_MIRRORS=${CMDLET_MIRRORS:-}        # package mirrors, and go/cargo/etc
         CMDLET_REPO=${CMDLET_REPO:-}           # cmdlet pkgfiles repo

# build options     =
        CMDLET_NJOBS=${CMDLET_NJOBS:-1}         # no parallel build by default
     CMDLET_PKGFILES=${CMDLET_PKGFILES:-1}      # use pkgfiles as deps
        CMDLET_CHECK=${CMDLET_CHECK:-0}         # build/check rdepends
      CMDLET_VERBOSE=${CMDLET_VERBOSE:-0}       # build with verbose mode
          CMDLET_ZIG=${CMDLET_ZIG:-0}           # build with zig cc (experimental)

# toolchain prefix

# set private vairables
_LOGGING="${CMDLET_LOGGING:-plain}"

if [ "$_LOGGING" = "tty" ]; then
    test -t 1 && which tput &> /dev/null || _LOGGING=plain
fi

# target variables:
#
#   _TARGET         : target triplet
#
#   _TARGET_NAME    : target name like linux, darwin, windows
#   _TARGET_VARS    : target variables for is_xxx
#   _TARGET_REPO    : target pkgfiles repo
#
#   _TARGET_NAMES   : supported targets name

# user defined target
_TARGET="$CMDLET_TARGET"

# supported targets
_TARGET_NAMES=(linux darwin windows cygwin)

# pkgfiles repo
_TARGET_REPO="${CMDLET_REPO:-https://cmdlets.mtdcy.top/latest}"

# mirrors
_MIRRORS="${CMDLET_MIRRORS:-https://mirrors.mtdcy.top}"

curl -fsIL --connect-timeout 1 "$_MIRRORS" -o /dev/null || unset _MIRRORS

if test -n "$_MIRRORS"; then
    : "${_CARGO_REGISTRY:=$_MIRRORS/crates.io-index/}"
    : "${_GO_PROXY:=$_MIRRORS/gomods}"
fi

# build args
_NJOBS="${CMDLET_NJOBS:-1}"

# clear envs => setup by _init
unset _TOPDIR

is_true() {
    local opt="$1"
    case "$(tr A-z a-z <<< ${!opt})" in
        1 | y | yes) return 0          ;;
        0 | n | no)  return 1          ;;
        *)           test -n "${!opt}" ;;
    esac
}
is_false() { ! is_true "$1"; }

# escape arguments(single quoted) and reuse as shell input again
escape.args() {
    local x sep=""
    for x in "$@"; do
        "$PRINTF" "%s%q" "$sep" "$x"
        sep=" "
    done
    "$PRINTF" '\n'
}

# CRLF(windows) => LF(unix)
escape.crlf() {
    sed 's/\r//g'
}

# help functions
is_listed() {
    if [ $# -eq 2 ] && declare -p "$2" &> /dev/null; then
        # declare -n _lref="$2" #=> bash 4+
        local _lname="$2"
        eval "local _lref=( \"\${$_lname[@]}\" )"
        [[ " ${_lref[*]} " == *" $1 "* ]]
    else
        [[ " ${*:2} " == *" $1 "* ]]
    fi
}

# list element test
#   list_has LIST ELEM            # single match
#   list_has LIST "ELEM=.*"       # regex match
#   list_has LIST "ELEM1|ELEM2"   # OR match
#   list_has LIST ELEM1 ELEM2 ... # AND match
list_has() {
    #declare -n _lref="$1" # bash 4.3+
    local _lname="$1" e
    eval "local _lref=( \"\${$_lname[@]}\" )"

    for e in "${@:2}"; do
        # shellcheck disable=SC2027
        [[ " ${_lref[*]} " =~ " "$e" " ]] || return 1
    done
    return 0
}

_INTERESTED_MACROS_=(
    __linux__
    __APPLE__
    __WINNT__
    __clang__
    __GNUC__
    __WIN32__
    __WIN64__
    __CYGWIN__
    __MINGW32__
    __GLIBC__
)

# target tests:
is_darwin()         { list_has _TARGET_VARS     "__APPLE__";                }
is_linux()          { list_has _TARGET_VARS     "__linux__";                }
is_cygwin()         { list_has _TARGET_VARS     "__CYGWIN__";               } # !! cygwin is unix !! #
is_mingw()          { list_has _TARGET_VARS     "__MINGW32__";              }

# gcc/clang tests:
is_clang()          { list_has _TARGET_VARS     __clang__;                      }
is_gcc()            { list_has _TARGET_VARS     __GNUC__;                       }
is_glibc()          { list_has _TARGET_VARS     __GLIBC__;                      }
is_musl()           { list_has _TARGET_VARS     __linux__ musl;                 }
is_posix()          { list_has _TARGET_VARS     posix;                          }

# architecture tests:
is_amd64()          { list_has _TARGET_VARS     x86_64;                         }
is_arm64()          { list_has _TARGET_VARS     "arm64|aarch64";                }
is_intel()          { list_has _TARGET_VARS     "x86_64|x86";                   }

# windows(mingw) tests:
is_win64()          { list_has _TARGET_VARS     __WIN64__;                      }

# host tests:
host.is_glibc()     { list_has _HOST_VARS       GLIBC;                          }
host.is_linux()     { list_has _HOST_VARS       linux;                          }
host.is_darwin()    { list_has _HOST_VARS       "darwin.*";                     }

# cross building?
is_xbuild() { ! $CC -dumpmachine | grep -qi "$(uname -s)";    }

_EMOJI_ROSE="🌹"
_EMOJI_DIR="📂"
_EMOJI_ZIP="📁"
_EMOJI_FILE="📄"
_EMOJI_URL="💫"
_EMOJI_GIT="🐙"
_EMOJI_NOTE="📜"
_EMOJI_PKGFILE="📦"

_EMOJI_JOB="🚀"
_EMOJI_OK="✅"
_EMOJI_RUN="🟢"
_EMOJI_EXEC="⚡️"
_EMOJI_WARN="🟠"
_EMOJI_ERROR="❌"

_COLOR_RED='\033[0;31m'
_COLOR_GREEN='\033[0;32m'
_COLOR_YELLOW='\033[0;33m'
_COLOR_NC='\033[0m'

# slog [error|info|warn] [emoji] "message"
_slog() {
    local date="$(date '+%m-%d %H:%M:%S')"
    local message="${*:2}"

    # append stdin
    test -p /dev/stdin && message+=" $(cat)"

    # https://github.com/yonchu/shell-color-pallet/blob/master/color16
    case "$1" in
        error)
            message="[$date] $_COLOR_RED$message$_COLOR_NC"
            ;;
        warn)
            message="[$date] $_COLOR_YELLOW$message$_COLOR_NC"
            ;;
        info | *)
            message="[$date] $_COLOR_GREEN$message$_COLOR_NC"
            ;;
    esac
    echo -e "$message" >&2
}

slogi() { _slog info                "$@";             }
slogw() { _slog warn  $_EMOJI_WARN  "$@";             }
sloge() { _slog error $_EMOJI_ERROR "$@" && return 1; }

die()   {
    _capture_reset # in case Ctrl-C happens
    if test -z "$*"; then
        _slog error $_EMOJI_ERROR "die"
    else
        _slog error $_EMOJI_ERROR "$@"
    fi
    exit 1 # exit shell
}

_capture() {
    test -n "$_LOGFILE" || return 0
    case "$_LOGGING" in
        silent)
            cat >> "$_LOGFILE"
            ;;
        tty)
            local i=0
            tput dim                        # dim on
            tput rmam                       # line break off
            while read -r line; do
                i=$((i + 1))

                tput ed                     # clear to end of screen
                tput sc                     # save cursor position
                printf "#$i: %s" "$line"
                tput rc                     # restore cursor position
            done < <(tee -a "$_LOGFILE")
            _capture_reset
            ;;
        *)
            tee -a "$_LOGFILE"
            ;;
    esac
}

_capture_reset() {
    [ "$_LOGGING" = "tty" ] || return 0

    # bash 3.2: wait for all jobs
    wait

    tput ed         # clear to end of screen
    tput smam       # line break on
    tput sgr0       # reset colors
}

# capture stdin and output to stderr (if logging plain)
_capture_stderr() {
    test -n "$_LOGFILE" || return 0
    case "$_LOGGING" in
        plain)  tee -a "$_LOGFILE" ;;
        *)      cat >> "$_LOGFILE" ;;
    esac >&2
}

# why eval as string?
#  Pros:
#   slogcmd "$PATCH -p1 -N < $file"     # redirect evals well
#   pkgfile git bin/git bin/git-*       # glob works fine
#
#  Cons:
#   --prefix="'$PREFIX'"                # must be quoted twice [ FIXED ]
echocmd() {

    local quoted=() x k v
    for x in "$@"; do
        case "$x" in
            *=*)
                IFS='=' read -r k v <<< "$x"
                #1. historic: unquoted value first `CFLAGS="'$CFLAGS $CPPFLAGS'"
                #2. then quoted again
                quoted+=("$(printf '%s="%s"' "$k" "$(eval -- "echo $v")")")
                ;;
            \'*\') # already quoted like 'xxx'
                quoted+=("$(printf '"%s"' "$(eval -- "echo $x")")")
                ;;
            *) # escape chars
                quoted+=("$(printf '%q' "$x")")
                ;;
        esac
    done

    # stderr: grep won't filter out the command
    echo -e "✨ ${quoted[*]}" | _LOGGING="${_LOGGING:-silent}" _capture_stderr

    # capture both stdout and stderr
    #  => logging as plain by default so grep will works
    eval -- "${quoted[*]}" 2>&1 | _LOGGING=${_LOGGING:-plain} _capture
}

# slogcmd <command>
slogcmd() {
    slogi $_EMOJI_RUN "$@" >&2

    _LOGGING="${_LOGGING:-silent}" echocmd "$@"
}

_init_host() {
    test -z "$_TOPDIR" || return 0

    _TOPDIR="$(pwd -P)"

    # _TARGET: toolchain prefix
    if test -z "$_TARGET"; then
        # run with builder docker image
        case "$BUILDER_NAME" in
            linux/*)    _TARGET="$(uname -m)-linux-musl"    ;;
            mingw/*)    _TARGET="$(uname -m)-w64-mingw32"   ;; # for windows bootstrap files only
            cygwin/*)   _TARGET="$(uname -m)-pc-cygwin"     ;; # preferred windows target
        esac
    fi

    if test -z "$_TARGET"; then
        # run with host machine
        case "$OSTYPE" in
            linux-*)    _TARGET="$(uname -m)-linux-gnu"     ;;
            darwin*)    _TARGET="$(uname -m)-apple-darwin"  ;;
            *)          _TARGET="$(uname -m)-$OSTYPE"       ;;
        esac
    fi

    local host_tools=(
        "HOSTCC:gcc,cc"
        "MAKE:gmake,make"
        "CMAKE:cmake"
        "MESON:meson"
        "NINJA:ninja"
        "PATCH:patch"
        "INSTALL:install"
        "TAR:gtar,tar"
        "FILE:file"
        "PRINTF:printf" # supersedes shell's printf
        "PKG_CONFIG:pkg-config"
    )

    is_arm64 || host_tools+=(
        NASM:nasm
        YASM:yasm
    )

    _init_host_tools() {
        local k v x y p
        for x in "$@"; do
            IFS=':' read -r k v <<< "$x"

            for y in ${v//,/ }; do
                p="$(which "$y" 2> /dev/null)" && break
            done

            test -n "$p" && export "$k=$p" || slogw "missing host tool $v"
        done
    }

    _init_host_tools "${host_tools[@]}"

    # autotools envs
    export CC_FOR_BUILD="$HOSTCC"

    # for host checks (not --host for configure)
    IFS=' :()' read -r -a _HOST_VARS < <({
        echo "${OSTYPE//-/ }"
        "$HOSTCC" --version 2>&1 | grep -oE "gcc|clang"         # cc type
        which ldd &> /dev/null && ldd --version 2>&1 | head -n1 # libc type
    } | xargs)
    IFS=' ' read -r -a _HOST_VARS < <( printf '%s\n' "${_HOST_VARS[@]}" | sort -u | xargs)

    export _HOST_VARS
}

_init_target() {
    test -z "$CC" || return 0

    test -n "$_TARGET" || die "missing _TARGET"

    case "$_TARGET" in
        *-cygwin*)      _TARGET_NAME=cygwin     ;;
        *-windows-*)    _TARGET_NAME=windows    ;;
        *-w64-*)        _TARGET_NAME=windows    ;;
        *-darwin*)      _TARGET_NAME=darwin     ;;
        *)              _TARGET_NAME=linux      ;;
    esac

    # prepare target variables and resources
    PREFIX="$_TOPDIR/prebuilts/$_TARGET"
    mkdir -p "$PREFIX"/{bin,include,lib{,/pkgconfig}}

    _TARGET_REPO="$_TARGET_REPO/$_TARGET"
    _TARGET_WORKDIR="$_TOPDIR/out/$_TARGET"
    _TARGET_PACKAGES="$_TOPDIR/packages"
    _TARGET_LOGFILES="$_TOPDIR/logs/$_TARGET"
    _TARGET_TOOLCHAIN="$_TOPDIR/toolchain"

    mkdir -p "$_TARGET_WORKDIR" "$_TARGET_PACKAGES" "$_TARGET_LOGFILES"

    # PREFIX is a well known env
    export PREFIX "${!_TARGET@}"

    # update PATH
    # tools like glib-compile-resources needs seat in PATH
    export PATH="$PREFIX/bin:$PATH"

    # build with zig cc (experimental)
    if is_true CMDLET_ZIG; then
        case "$_TARGET" in
            *-linux-*)  _ZIG_TARGET="$_TARGET"  ;;
            *-darwin*)  unset _ZIG_TARGET       ;; # no zig cc for macOS
        esac
        export _ZIG_TARGET

        # zig cache system
        export ZIG_GLOBAL_CACHE_DIR="$_TOPDIR/.zig"
        export ZIG_LOCAL_CACHE_DIR="$_TARGET_WORKDIR/.zig"
    fi

    # init _LOGFILE for toolchain.sh
    export _LOGFILE="$_TOPDIR/init.log"
    {
        echo "---"
        env
        echo "---"
    } > "$_LOGFILE"

    # NEVER append our toolchain wrappers into PATH, OR
    # env like CC_FOR_BUILD will fails
    # ALWAYS use absolute paths for toochain envs
    export CC="$_TARGET_TOOLCHAIN/gcc"
    export CXX="$_TARGET_TOOLCHAIN/g++"

    # test gcc
    "$CC" --version &> /dev/null || die "$CC IS NOT RECOGNIZED"

    # binutils envs
    local binutils=(
        AR:ar
        AS:as
        LD:ld
        NM:nm
        STRIP:strip
        OBJCOPY:objcopy
        OBJDUMP:objdump
        RANLIB:ranlib
        READELF:readelf
        HOSTCC:hostcc
    )

    # target specific toolchain utils
    case "$_TARGET_NAME" in
        windows | cygwin)
            binutils+=(
                WINDRES:windres
                DLLTOOL:dlltool
            )
            _BINEXT=".exe"
            ;;
        *)
            unset _BINEXT
            ;;
    esac

    # setup target pkg-config
    # => PKG_CONFIG_PATH and PKG_CONFIG_LIBDIR are set in wrapper, but libraries like ncurses still need this
    export PKG_CONFIG="$_TARGET_TOOLCHAIN/pkg-config"
    export PKG_CONFIG_LIBDIR="$PREFIX/lib"
    export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"

    # set binutils envs
    for x in "${binutils[@]}"; do
        IFS=':' read -r k v <<< "$x"
        export $k="$_TARGET_TOOLCHAIN/$v"
    done

    # for target checks
    IFS=' :-()' read -r -a _TARGET_VARS < <({
        "$CC" -v 2>&1 | grep -E "Target:|Thread model:" | cut -d':' -f2

        echo "#include <stdio.h>" > $TEMPDIR/features.c
        "$CC" -dM -E $TEMPDIR/features.c | grep -oE "$(
            IFS='|'
            echo "${_INTERESTED_MACROS_[*]}"
        )" || true
    } | xargs)
    IFS=' ' read -r -a _TARGET_VARS < <( printf '%s\n' "${_TARGET_VARS[@]}" | sort -u | xargs)

    export ${!_TARGET@}

    if is_gcc; then
        # vfork: Resource temporarily unavailable
        if echo "int main(){}" | $CC -fno-vfork -x c - -o /dev/null > /dev/null 2>&1; then
            # 用更稳定的标准 fork 系统调用代替 vfork
            export GCC_COMPILER_FLAGS="-fno-vfork"
        else
            # 使用全局环境变量，极大减少 vfork 派生子进程时的开销
            export CC1="$($CC -print-prog-name=cc1 | xargs realpath)"
        fi
    fi

    # common flags for c/c++
    local cflags=(
        -g -Os -DNDEBUG     # defaults
        -fPIC -DPIC         # PIC
        -Wno-error          # no warnings as errors
    )
    _target_cflags() {
        local out="$TEMPDIR/cflags"
        if echo "int main() { return 0; }" | "$CC" -Werror "$@" -x c - -c -o "$out" > /dev/null 2>&1; then
            cflags+=("$@")
        fi
        rm -f "$out"
    }

    # ldflags:
    local ldflags=(-L"$PREFIX/lib")
    _target_ldflags() {
        local out="$TEMPDIR/ldflags"
        if echo "int main() { return 0; }" | "$CC" "$@" -x c - -o "$out" > /dev/null 2>&1; then
            ldflags+=("$@")
        fi
        rm -f "$out"
    }

    if is_clang; then
        # error: expansion of date or time macro is not reproducible [-Werror,-Wdate-time]
        _target_cflags -Wno-error=date-time
    else
        # tell compiler to place each function and data into its own section
        _target_cflags -ffunction-sections -fdata-sections
        # remove unused sections
        _target_ldflags -Wl,-gc-sections
    fi

    # only linking needed libraries
    _target_ldflags -Wl,--as-needed
    # only linking static libstdc++ and libgcc
    _target_ldflags -static-libstdc++
    _target_ldflags -static-libgcc
    # Security: FULL RELRO
    _target_ldflags -Wl,-z,relro,-z,now

    # FIXME: _target_cflags 不能正确检测到 warning, 导致 gcc 测试时误报
    # warning: argument unused during compilation: 'xxx'
    #_target_cflags -Wno-unused-command-line-argument

    # target flags
    case "$_TARGET" in
        *-darwin*)
            export MACOSX_DEPLOYMENT_TARGET=11.0
            # check: otool -l <path_to_binary> | grep minos

            _target_cflags -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET
            # only work for macOS clang, why?
            _target_ldflags -Wl,-dead_strip

            # macOS does not support statically linked binaries
            ;;
        *-linux-musl)
            # musl-gcc : always static
            _target_ldflags -static
            _target_ldflags -Wl,-Bstatic
            ;;
        *-pc-cygwin | *-windows-*)
            # 解决静态库与 DLL 符号错配的问题 (windows)
            _target_ldflags -Wl,--enable-auto-import
            # POSIX is preferred
            is_posix && _target_cflags -D_POSIX
            ;;
    esac

    case "$CMDLET_VERBOSE" in
        1)
            _target_ldflags -Wl,--trace
            ;;
        2)
            _target_cflags -v
            _target_ldflags -Wl,--verbose
            ;;
    esac

    CPP="$CC -E"
    CFLAGS="${cflags[*]}"
    CXXFLAGS="${cflags[*]}"
    CPPFLAGS="-I$PREFIX/include"
    LDFLAGS="${ldflags[*]}"
    OBJC="$CC"
    OBJCFLAGS="${cflags[*]}"

    export CPP CFLAGS CXXFLAGS CPPFLAGS LDFLAGS OBJC OBJCFLAGS

    # v3/manifest => _init_pkgfile
    export _TARGET_MANIFEST="$PREFIX/cmdlets.manifest"

    # linux + wine
    if test -n "$WINEPREFIX"; then
        WINE="$(which wine 2> /dev/null)" || true

        # no wine debug infomations
        WINEDEBUG=-all

        is_cygwin && cp win32/cygwin1.dll "$WINEPREFIX/drive_c/windows/system32/"

        # wine: '/wine' is not owned by you
        #  : workflows start with --entrypoint=''
        [ "$(stat -c %u "$WINEPREFIX")" -eq $(id -u) ] ||
            sudo chown -R $(id -u) "$WINEPREFIX"

        # enable binfmt support
        if ! test -e /proc/sys/fs/binfmt_misc; then
            # enable binfmt support
            sudo mount -t binfmt_misc none /proc/sys/fs/binfmt_misc

            if ! test -e /proc/sys/fs/binfmt_misc/wine; then
                sudo update-binfmts --import wine
                sudo update-binfmts --enable wine &> /dev/null
            fi

            slogi "Wine binfmt status:"
            echo -e "binfmt: $(cat /proc/sys/fs/binfmt_misc/status)" >&2
            echo -e "wine: \n$(cat /proc/sys/fs/binfmt_misc/wine | sed 's/^/  /g')" >&2
        fi

        XDG_RUNTIME_DIR=/run/user/$(id -u)

        export WINE WINEDEBUG XDG_RUNTIME_DIR

        # start wineserver if not exists
        # pgrep wineserver &>/dev/null || wineserver -p

        # FIXME: libarchive hanges up at: config.status: executing mkdirs commands
        pgrep wineserver &> /dev/null && wineserver -k || true
    fi
}

# curl url
#  input: url zip
#  env: CURL_TIMEOUT=3
_curl_timeout() {
    local source="$1"

    local opts=(-fsSL --connect-timeout "${CURL_TIMEOUT:-3}")

    if test -n "$2"; then
        # show errors
        curl "${opts[@]}" "${@:3}" "$source" -o "$2" | _capture
        return ${PIPESTATUS[0]}  # return curl exit code
    else
        # silent curl output for stdout
        curl "${opts[@]}" "${@:3}" "$source" 2> >(_capture_stderr)
    fi
}

# fetch zip from cache...mirror...urls
#  input: zip urls...
#  env: _MIRRORS
_curl_urls() {
    local zip="$1"

    mkdir -p "${zip%/*}"

    # first: local file cache
    local urls=("$zip")

    # second: mirror
    if test -n "$_MIRRORS"; then
        urls+=("$_MIRRORS/packages/$libs_name/${zip##*/}")
    fi

    # final: urls
    urls+=(CURL_TIMEOUT=30 "${@:2}")

    local timeout=3 url
    for url in "${urls[@]}"; do
        case "$url" in
            CURL_TIMEOUT=*)
                timeout="${url#*=}"
                ;;
            http*)
                slogi $_EMOJI_URL "Fetch < $_COLOR_NC$url => ${zip#"$_TOPDIR/"}"
                CURL_TIMEOUT="$timeout" _curl_timeout "$url" "$zip" && break
                ;;
            *)
                test -f "$url" && break
                ;;
        esac
    done

    test -f "$zip" || sloge "$2 curl failed."
}

# unzip file to workdir
# _unzip zipfile
#  input: zipfile
#  env: ZIP_SKIP=1
_unzip() {
    slogi $_EMOJI_DIR "Extract $_COLOR_NC${1#"$_TOPDIR/"} => ${PWD#"$_TOPDIR/"}"

    [ -r "$1" ] || die "unzip $1 failed, permission denied?"

    # XXX: bsdtar --strip-components fails with some files like *.tar.xz
    #  ==> install gnu-tar with brew on macOS

    # match extensions
    case "$1" in
        *.tar)                  cmd=("$TAR" -xv)            ;;
        *.tar.gz | *.tgz)       cmd=("$TAR" -xv -z)         ;;
        *.tar.bz2 | *.tbz2)     cmd=("$TAR" -xv -j)         ;;
        *.tar.xz)               cmd=("$TAR" -xv -J)         ;;
        *.tar.lz)               cmd=("$TAR" -xv --lzip)     ;;
        *.tar.zst)              cmd=("$TAR" -xv --zstd)     ;;
        *.rar)                  cmd=(unrar x)               ;;
        *.zip)                  cmd=(unzip -o)              ;;
        *.7z)                   cmd=(7z x)                  ;;
        *.gz)                   cmd=(gunzip)                ;;
        *.bz2)                  cmd=(bunzip)                ;;
        *.Z)                    cmd=(uncompress)            ;;
        *)                      false                       ;;
    esac

    case "${cmd[0]}" in
        "$TAR")
            # strip leading pathes
            # counting leading directories
            #local skip="${2:-$(tar -tf "$1" | grep -E '^[^/]+/?$' | head -n 1 | tr -cd "/" | wc -c)}"
            local skip="${2:-$("$TAR" -tf "$1" | grep -o '^[^/]*' | sort -u | wc -l)}"
            [ "$skip" -eq 1 ] || skip=0

            if "$TAR" --version | grep -qFw "bsdtar"; then
                cmd+=(--strip-components "$skip")
            else
                cmd+=(--strip-components="$skip")
            fi

            cmd+=(-f)
            ;;
    esac

    # silent this cmd to speed up build procedure
    _LOGGING=silent echocmd "${cmd[@]}" "$1"

    # post strip
    case "${cmd[0]}" in
        unzip)
            # if only one leading dir
            local leadings="${2:-$(unzip -l "$1" | awk '/\/$/ { print $NF }' | grep -o '^[^/]*' | sort -u)}"
            if [ "$(echo "$leadings" | wc -l)" -eq 1 ]; then
                # 'Directory not empty' reports if using mv
                cp -fr "$leadings"/* ./
                rm -fr "$leadings"/*
            fi
            ;;
    esac
}

# url to packages file
#  input: url
_url_file() {
    local tar="${1##*/}"

    # https://github.com/ntop/ntopng/commit/a195be91f7685fcc627e9ec88031bcfa00993750.patch?full_index=1
    tar="${tar%\?*}"

    # https://github.com/webmproject/libwebp/archive/refs/tags/v1.6.0.tar.gz
    [[ "${1##*/}" =~ ^[vr]?[0-9.]{2} ]] && tar="$libs_name-$tar"

    # full path
    echo "$_TARGET_PACKAGES/$libs_name/$tar"
}

# unzip url to workdir or die
#  input: sha urls...
_fetch_url() {
    local sha="$1"

    if [[ "${2%#*}" =~ \.git$ ]]; then
        # e.g: libs_url="https://github.com/docker/cli.git#v$libs_ver"
        # limit: no urls for git
        local url hash
        IFS='#' read -r url hash <<< "$2"
        test -n "$hash" || hash="$libs_ver"

        slogi $_EMOJI_GIT "Clone $_COLOR_NC$url#$hash"

        test -d .git || # reuse sources
            git clone --recurse-submodules "$url" . || die "git clone $1 failed."

        git checkout "$hash" --recurse-submodules
    else
        # assemble zip name from url
        local zip="$(_url_file "$2")"

        # download zip file
        _curl_urls "$zip" "${@:2}" || die

        if test -n "$sha"; then
            IFS=' *' read -r _sha _ <<< "$(sha256sum "$zip")"
            if [ "$sha" != "$_sha" ]; then
                # warning only for now
                slogw "$_sha vs $sha (expected)"
            fi
        else
            sha256sum "$zip" | slogi $_EMOJI_ZIP
        fi

        case "$("$FILE" -b "$zip")" in
            *"compressed data"*)    _unzip "$zip" "${ZIP_SKIP:-}"   ;;
            *"archive data"*)       _unzip "$zip" "${ZIP_SKIP:-}"   ;;
            *)                      cp -f "$zip" .                  ;; # copy to workdir
        esac || die "unzip $zip failed."
    fi
}

# curl and unzip pkgfile to PREFIX
#  input: pkgfile [zipfile]
_curl_pkgfile() {
    local url="$_TARGET_REPO/$1"
    local zip="$2"

    test -n "$zip" || zip="$TEMPDIR/${1##*/}"

    mkdir -p "${zip%/*}"

    rm -f "$zip"
    _MIRRORS="" _curl_urls "$zip" "$url" || return 1

    if [[ "$zip" =~ \.tar\..*$ ]]; then
        tar -C "$PREFIX" -xvf "$zip"
        echo ""
    fi
}

# init manifest files and etc.
_init_pkgfile() {
    test -f "$_TARGET_MANIFEST" && return 0

    true > "$_TARGET_MANIFEST"

    if ! _curl_pkgfile cmdlets.manifest "$_TARGET_MANIFEST"; then
        true # ignore error for empty cmdlet repo
        slogw "no v3/manifest."
        true > "$_TARGET_MANIFEST"
    fi
}

# fetch pkgfile by pkgname and pkgvern(optional)
_fetch_pkgfile() {
    local pkgname pkgvern pkginfo pkgfiles

    # priority: v2 > v3, no v1 package

    slogi $_EMOJI_PKGFILE "Fetch pkgfile $1"

    # zlib@1.3.1
    IFS='@' read -r pkgname pkgvern <<< "$1"

    # v2: latest version
    : "${pkgvern:=latest}"

    pkginfo="$pkgname/pkginfo@$pkgvern"

    # prefer v2 pkginfo than v3 manifest for developers
    if _curl_pkgfile "$pkginfo"; then
        # v2: 98945d2bc86df9be328fc134e4b8bc2254aeacf1d5050fc7b3e11942b1d00671 zlib/libz@1.3.1.tar.gz
        IFS=' ' read -r -a pkgfiles < <( grep -oE " $pkgname/.*@[0-9.]+\.tar\.gz" "$TEMPDIR/pkginfo@$pkgvern" | xargs)
    else
        # v3: libz zlib/libz@1.3.1.tar.gz 7de3e57ccdef64333719f70e6523154cfe17a3618d382c386fe630bac3801bed build=1
        _init_pkgfile

        # v3: no pkgvern => find out latest version
        if test -z "$pkgvern" || [ "$pkgvern" = "latest" ]; then
            IFS='/@' read -r  _ _ pkgvern _ < <( grep -oE " $pkgname/.*@[0-9.]+" "$_TARGET_MANIFEST" | sort -n | tail -n1 | sed 's/\.$//')
            test -n "$pkgvern" && slogi $_EMOJI_NOTE "found pkgfile $pkgname@$pkgvern" || {
                slogw "no package found"
                return 1
            }
        fi

        # find all pkgfiles
        IFS=' ' read -r -a pkgfiles < <( grep -oE " $pkgname/.*@$pkgvern\.tar\.gz " "$_TARGET_MANIFEST" | xargs)
    fi

    test -n "${pkgfiles[*]}" || slogw "no pkgfile found"

    local x
    for x in "${pkgfiles[@]}"; do
        echo ""
        _curl_pkgfile "$x" || slogw "fetch $x failed"
    done

    touch "$PREFIX/.$pkgname.d" # mark as ready
}

# is pkgfile compile from last commit
# input: <lib name>
# output: return 0 if pkfile was built from last commit, otherwise return 1
_pkgfile_ready() {
    _load "$1"

    _init_pkgfile

    local hash0 hash1

    hash0="$(_git_ls_hash)"
    hash1=$(grep " $libs_name/.*@$libs_ver" "$_TARGET_MANIFEST" | tail -n1 | grep -oE "commit_hash=[0-9a-fA-F]+")

    [[ "$hash1" =~ "=$hash0"$ ]] && return 0 || return 1
}

# filter libs_tar
_supported_targets() {
    if test -z "$*"; then
        echo "${_TARGET_NAMES[@]}"
    elif [ "$1" != "!" ]; then
        echo "$@"
    else
        local list=("${_TARGET_NAMES[@]}")   x
        for x in "${@:2}"; do
            list=("${list[@]/$x/}")
        done
        echo "${list[@]}"
    fi
}

# _load library
# input: <cmdlet name>
# e.g:
#   _load zlib
#   _load ffmpeg/ffmpeg4.s  # archived cmdlets
_load() {
    local name="${1##*/}"

    _init_target

    # load libs helpers
    . helpers.sh

    unset "${!libs_@}"

    _LOAD_FILE="$_TOPDIR/libs/$1.rules"

    if test -f "$_LOAD_FILE"; then
        _LOAD_MODE=plain
    else
        _LOAD_FILE="$_TOPDIR/libs/$1/RULES"
        _LOAD_MODE=complex
    fi

    test -f "$_LOAD_FILE" || die "$1 rules file not found"

    # sed: delete all lines after __END__
    sed '/^__END__/Q' "$_LOAD_FILE" > "$TEMPDIR/$name"

    . "$TEMPDIR/$name" || return $?

    # default values:
    test -n "$libs_name" || libs_name="$name"

    # update libs_dep to libs_deps, make old build compatible
    test -n "$libs_deps" || libs_deps=("${libs_dep[@]}")

    # compat layer dependencies
    local compat=()
    if is_musl; then
        compat+=(libargp musl-obstack musl-fts)
    fi

    # append compat layer libraries
    test -z "${compat[*]}" || is_listed "$libs_name" "${compat[@]}" || libs_deps+=("${compat[@]}")

    # dedup
    IFS=' ' read -r -a libs_deps < <(printf "%s\n" "${libs_deps[@]}" | sort -u | xargs)

    # supported targets
    IFS=' ' read -r -a libs_targets < <( _supported_targets "${libs_targets[@]}")

    sed '1,/^__END__/d' "$_LOAD_FILE" > "$TEMPDIR/$libs_name.patch"

    # prepare logfile
    mkdir -p "$_TARGET_LOGFILES"
    _LOGFILE="$_TARGET_LOGFILES/$libs_name.log"
}

# load libs_deps
_load_deps()    { (_load "$1" > /dev/null && echo "${libs_deps[@]}" ); }

# load libs_targets
_load_targets() { (_load "$1" > /dev/null && echo "${libs_targets[@]}"  ); }

_smart_patch() {
    local num
    for num in 0 1 2; do
        _LOGGING=silent echocmd "$PATCH" -p$num --dry-run --batch -i "$1" 2>&1 && break
    done

    slogcmd "$PATCH" -Nb -p$num -i "$1"
}

# prepare source code or die
#  input: <libs name>
_prepare() {
    slogi $_EMOJI_FILE "Prepare ${_COLOR_NC}$1"

    # prepare workdir and enter it
    local workdir="$_TARGET_WORKDIR/$libs_name-$libs_ver"

    mkdir -p "$PREFIX"
    mkdir -p "$workdir"

    case "$_LOAD_MODE" in
        complex)
            # copy libs files
            cp -rf "libs/$1"/* "$workdir"
            ;;
    esac

    cd "$workdir"

    slogi $_EMOJI_DIR "Workdir $_COLOR_NC${PWD#"$_TOPDIR/"}"

    # libs_url: fetch and unzip into workdir, support mirrors
    test -z "$libs_url" || _fetch_url "$libs_sha" "${libs_url[@]}"

    local x patch

    # load/complex: apply patches
    if test -f PATCHES; then
        while read -r patch; do
            _smart_patch "$patch" || die "patch < $patch failed"
        done < PATCHES
    fi

    # libs_resources: fetch and unzip to workdir, no mirrors
    if test -n "${libs_resources[*]}"; then
        local url sha
        for x in "${libs_resources[@]}"; do
            IFS=';|' read -r url sha <<< "$x"
            # never strip component of resources zip
            ZIP_SKIP=0 _fetch_url "$sha" "$url"
        done
    fi

    # libs_patches: fetch and patch, web ready
    #  XXX: if you want to patch manually or reverse patch, use libs_resources
    for patch in "${libs_patches[@]}"; do
        case "$patch" in
            http://* | https://*)
                local file="$(_url_file "$patch")"
                test -f "$file" || _curl_timeout "$patch" "$file"
                _smart_patch "$file" || die "patch < $file failed."
                ;;
            *)
                _smart_patch "$patch" || die "patch < $patch failed."
                ;;
        esac
    done

    # inline patch:
    if test -s "$TEMPDIR/$libs_name.patch"; then
        _smart_patch $TEMPDIR/$libs_name.patch || die "patch inlined failed."
    fi
}

# compile target
_compile() {
    _init_target

    # always start subshell
    (   
        trap _capture_reset EXIT
        trap 'exit 1'       INT     # ctrl-c

        set -eo pipefail

        _load "$1" || die "load $1 failed."

        test -s "$_LOGFILE" && cp -f "$_LOGFILE" "$_LOGFILE.old" || true
        true > "$_LOGFILE"

        # prepare source codes
        _prepare "$1" || return $?

        declare -F libs_build > /dev/null || {
            sloge "Missing libs_build routine"
            return 127
        }

        # clear and log all environments
        {
            echo -e "\n**** start build $libs_name ****\n$(date)\n"
            echo -e "PATH: $PATH\n"
            echo -e "----\n"
            env
            echo -e "----\n"
        } >> "$_LOGFILE"

        # read pkgbuild before clear
        _LIBS_PKGBUILD=$(grep " $libs_name/.*@$libs_ver" "$_TARGET_MANIFEST" | tail -n1 | grep -oE "build=[0-9]+")
        test -n "$_LIBS_PKGBUILD" || _LIBS_PKGBUILD="build=0"

        # find latest commit hash
        _LIBS_COMMIT_HASH="$(_git_ls_hash)"

        # v2: clear pkgfiles
        rm -rf "$PREFIX/$libs_name"

        # v3: clear manifest
        sed -i "\#\ $libs_name/.*@$libs_ver#d" "$_TARGET_MANIFEST"

        # build library
        ( libs_build ) || {
            sloge "build $libs_name@$libs_ver failed"

            mv "$_LOGFILE" "$_LOGFILE.fail"
            tail -v "$_LOGFILE.fail"
            exit 127
        }

        # update tracking file
        touch "$PREFIX/.$libs_name.d"

        slogi $_EMOJI_OK "$libs_name@$libs_ver"
    )
}

# generate or update dependencies map
_deps_init() {
    test -z "$_DEPS_READY" || return 0

    _init_target

    # envs
    _DEPS_FILE="$_TARGET_WORKDIR/.deps"
    _DEPS_STATUS_MISSING="$_TARGET_WORKDIR/.deps_missed"

    test -f "$_DEPS_FILE" || true > "$_DEPS_FILE"

    local libs
    if test -s "$_DEPS_FILE"; then
        # update dependencies
        while IFS='/' read -r _ libs _; do
            libs=${libs%.rules} # remove rules suffix

            sed -i "/^$libs:/d" "$_DEPS_FILE"
            echo "$libs: $(_load_deps "$libs")" >> "$_DEPS_FILE"
        done < <(
            find libs -maxdepth 1 -type f -newer "$_DEPS_FILE" -name "*.rules"
            find libs -maxdepth 2 -type f -newer "$_DEPS_FILE" -name "RULES"
        )
    else
        # write dependencies
        while IFS='/' read -r _ libs _; do
            libs=${libs%.rules} # remove rules suffix
            echo "$libs: $(_load_deps "$libs")" >> "$_DEPS_FILE"
        done < <(
            find libs -maxdepth 1 -type f -name "*.rules"
            find libs -maxdepth 2 -type f -name "RULES"
        )
    fi

    _DEPS_READY=1
}

depends() {
    test -n "$*" || set -- $(_git_ls_changed)

    _deps_init

    local list=() libs deps x

    # handle archived cmdlets
    for libs in "$@"; do
        if ! grep -q "^$libs" "$_DEPS_FILE"; then
            echo "$libs: $(_load_deps "$libs")" >> "$_DEPS_FILE"
        fi
    done

    while IFS=': ' read -r libs deps; do
        test -n "$deps" || continue
        #is_listed "$libs" "$@" || continue

        for x in $(depends $deps) $deps; do
            is_listed "$x" "$@" && continue
            is_listed "$x" "${list[@]}" || list+=("$x")
        done
    done < <(
        IFS='|'
        grep -E "^($*):" "$_DEPS_FILE"
    )

    echo "${list[@]}"
}

# dependence (reverse dependencies)
rdepends() {
    test -n "$*" || set -- $(_git_ls_changed)

    _deps_init

    local list=() libs x
    while IFS=': ' read -r libs _; do
        is_listed "$libs" "$@" && continue

        for x in "$libs" $(rdepends "$libs"); do
            is_listed "$x" "${list[@]}" || list+=("$x")
        done
    done < <(
        IFS='|'
        grep -E " ($*)" "$_DEPS_FILE"
    )

    echo "${list[@]}"
}

_deps_sort() {
    _deps_init

    local head tail libs x
    for libs in "$@"; do
        # have dependencies => tail
        for x in $(depends "$libs"); do
            is_listed "$x" "$@" && tail+=("$libs")   && break
        done

        # OR append to head
        is_listed "$libs" "${tail[@]}" || head+=("$libs")
    done

    # sort tail again: be careful with circular dependencies
    if [ -n "${head[*]}" ] && [ "${#tail[@]}" -gt 1 ]; then
        IFS=' ' read -r -a tail < <( _deps_sort "${tail[@]}")
    fi

    echo "${head[@]}" "${tail[@]}"
}

_deps_status() {
    _deps_init

    local deps
    IFS=' ' read -r -a deps < <(depends "$@")

    true > "$_DEPS_STATUS_MISSING"

    local missing=() sep="\\033[39m" x ret=0
    for x in "${deps[@]}"; do
        if test -f "$PREFIX/.$x.d"; then
            printf "%s%s\\033[32m✔\\033[39m" "$sep" "$x"
        else
            printf "%s%s\\033[31m✗\\033[39m" "$sep" "$x"
            missing+=("$x")
            ret=1
        fi
        sep=", "
    done

    test -z "${missing[*]}" || echo "${missing[@]}" > "$_DEPS_STATUS_MISSING"

    return $ret
}

#
_deps_fetch() {
    _deps_init

    # no pkgfiles
    is_true CMDLET_PKGFILES || return 0

    local deps
    IFS=' ' read -r -a deps < <(depends "$@")

    local pkgfiles=() x

    # check dependencies: libraries updated or not ready
    for x in "${deps[@]}"; do
        # deps missing => fetch
        test -e "$PREFIX/.$x.d" || pkgfiles+=("$x")

        # deps updated => force rebuild
        [ "$_LOAD_FILE" -nt "$PREFIX/.$x.d" ] && rm -f "$PREFIX/.$x.d" || true
    done

    test -z "${pkgfiles[*]}" || pkgfiles "${pkgfiles[@]}" || true # ignore errors
}

_deps_missing() {
    _deps_init

    local deps x list=()
    IFS=' ' read -r -a deps < <(depends "$@")
    for x in "${deps[@]}"; do
        test -e "$PREFIX/.$x.d" || list+=("$x")
    done

    # ready to compile => always sort here
    _deps_sort "${list[@]}"
}

# build targets and its dependencies
# build <lib list>
build() {
    test -n "$*" || set -- $(_git_ls_changed)

    if test -z "$*"; then
        slogw "*** no cmdlets to build ***"
        return
    fi

    _init_target
    _init_pkgfile

    # print host and target informations
    cat << EOF

$_EMOJI_ROSE Build for $_TARGET ($_TARGET_NAME) $_EMOJI_ROSE

   host vars = ${_HOST_VARS[*]}
 target vars = ${_TARGET_VARS[*]}

      CFLAGS = $CPPFLAGS $CFLAGS
     LDFLAGS = $LDFLAGS

EOF

    # fetch dependencies
    _deps_fetch "$@"

    slogi $_EMOJI_JOB "Targets $_COLOR_NC$*"

    local libs=() x

    # check dependencies: rebuild libs
    IFS=' ' read -r -a libs  < <( _deps_missing "$@")

    # missing dependencies
    if test -n "${libs[*]}"; then
        slogi $_EMOJI_PKGFILE "Missing $_COLOR_NC${libs[*]}"
    fi

    # sort and append requested libs
    libs+=("$@")

    IFS=' ' read -r -a libs < <( _deps_sort "${libs[@]}")

    # continue on error
    _build_targets() {
        local libs=("$@") fails=() i
        for i in "${!libs[@]}"; do
            local name="${libs[i]}"

            echo '' # new line
            slogi $_EMOJI_NOTE "Compile $_COLOR_NC$name -- #$((i + 1))/${#libs[@]}"

            # check for supported targets
            local supported
            IFS=' ' read -r -a supported < <( _load_targets "$name")  || die "Load targets failed."
            list_has supported "$_TARGET_NAME" || {
                slogw "$name: no support for $_TARGET_NAME"
                continue
            }

            # show dependencies status
            slogi $_EMOJI_NOTE "Depends $_COLOR_NC$(_deps_status "$name")" || true

            if test -s "$_DEPS_STATUS_MISSING"; then
                sloge "$name: missing dependencies: $(cat "$_DEPS_STATUS_MISSING")"
                fails+=("$name")
                continue
            fi

            time _compile "$name" || fails+=("$name")
        done

        test -z "${fails[*]}" || {
            slogw "failed build: ${fails[*]}"
            return ${#fails[@]}
        }
    }

    _build_targets "${libs[@]}" || {
        sloge "build failed #$?."
        return 127
    }

    # build rdepends
    is_true CMDLET_CHECK || return 0

    # reverse dependencies
    IFS=' ' read -r -a libs < <( rdepends "$@")

    IFS=' ' read -r -a libs < <( _deps_sort "${libs[@]}")

    slogi $_EMOJI_JOB "Check $_COLOR_NC${libs[*]}"

    # always use pkgfiles for rdepends
    CMDLET_PKGFILES=1 _deps_fetch "${libs[@]}"

    _build_targets "${libs[@]}" || sloge "build rdepends failed #$?."
}

pkgfiles() {
    _init_target

    slogi "☁️  Fetch pkgfiles $*"

    local ret=0 x
    for x in "$@"; do
        _fetch_pkgfile "$x" || ret=$?
    done

    return $?
}

# print info of a library
info() {
    _load "$1"

    if test -z "$libs_desc"; then
        libs_desc="$(grep "^#" "$_LOAD_FILE" | grep -vE "vim:|#!" | head -n1 | sed 's/[# ]*//')"
    fi

    slogi "$libs_name: $libs_desc"
    slogi "  libs_lic: ${libs_lic:-Unknown}"
    slogi "  libs_ver: $libs_ver"
    slogi "  libs_url: $libs_url"
    slogi "    Dependencies : $(depends "$1")"
    slogi "    Dependences  : $(rdepends "$1")"
}

search() {
    _init_target

    slogi "Search $PREFIX"
    local x
    for x in "$@"; do
        # binaries ?
        slogi "Search binaries ..."
        find "$PREFIX/bin" -name "$x*" 2> /dev/null | sed "s%^$_TOPDIR/%%"

        # libraries?
        slogi "Search libraries ..."
        find "$PREFIX/lib" -name "$x*" -o -name "lib$x*" 2> /dev/null | sed "s%^$_TOPDIR/%%"

        # headers?
        slogi "Search headers ..."
        find "$PREFIX/include" -name "$x*" -o -name "lib$x*" 2> /dev/null | sed "s%^$_TOPDIR/%%"

        # pkg-config?
        slogi "Search pkgconfig for $x ..."
        if $PKG_CONFIG --exists --print-errors --short-errors "$x"; then
            slogi ".Found $x @ $($PKG_CONFIG --modversion "$x")"
            echo "PREFIX  : $($PKG_CONFIG --variable=prefix "$x")"
            echo "CFLAGS  : $($PKG_CONFIG --cflags "$x")"
            echo "LDFLAGS : $($PKG_CONFIG --static --libs "$x")"
        elif [[ ! "$x" =~ ^lib ]] && $PKG_CONFIG --exists --print-errors --short-errors "lib$x"; then
            slogi ".Found lib$x @ $($PKG_CONFIG --modversion "lib$x")"
            echo "PREFIX  : $($PKG_CONFIG --variable=prefix "lib$x")"
            echo "CFLAGS  : $($PKG_CONFIG --cflags "lib$x")"
            echo "LDFLAGS : $($PKG_CONFIG --static --libs "lib$x")"
        fi
    done
}

# fetch libname
fetch() {
    test -n "$*" || set -- $(_git_ls_changed)

    slogi "fetch packages $*"
    local libs x
    for libs in "$@"; do
        _load "$libs"

        test -n "$libs_url" || continue

        _curl_urls "$(_url_file "$libs_url")" "${libs_url[@]}"

        # libs_patches & libs_resources: no mirrors
        local url sha
        for x in "${libs_patches[@]}" "${libs_resources[@]}"; do
            test -n "$x" || continue
            IFS=';|' read -r url sha <<< "$x"
            case "$url" in
                http://* | https://*)
                    _curl_urls "$(_url_file "$url")" "$url"
                    ;;
            esac
        done
    done
}

# prepare libraries source codes
prepare() {
    test -n "$*" || set -- $(_git_ls_changed)

    _init_target

    _deps_fetch "$@"

    for x in "$@"; do
        ( _load "$x" && _prepare "$x"  )
    done
}

target() {
    _init_target && echo "$_TARGET"
}

# print remote branch hash
# return 0 if remote exists
_git_ls_remote() {
    local HEAD="${1:-$(git branch --show-current)}"

    git ls-remote --exit-code origin "$HEAD" | awk '{print $1}'
}

# print local changes
# return 0 if change exists
_git_ls_local() {
    local HEAD="${1:-$(git branch --show-current)}"

    # 1. check unstaged changes
    # 2. check unpushed changes
    # no origin/HEAD in workflows, why?
    ! git diff --name-only --exit-code . ||
        ! git diff --name-only --exit-code "$HEAD" "$(git rev-parse --abbrev-ref --symbolic-full-name @{u})"
}

# print the last short commit hash of rules file
# notes: MUST _load before _git_ls_hash
_git_ls_hash() {
    git log -1 --format="%h" -- "$_LOAD_FILE"
}

# list changed cmdlets for target
# input: [target name]
_git_ls_changed() {
    local TAG="${1:-$(target)}" list=() libs

    : "${OLDHEAD:="$(git tag -l "$TAG")"}"
    : "${OLDHEAD:="HEAD~1"}"

    OLDHEAD="$(git rev-parse "$OLDHEAD")"

    # is tag point at HEAD?
    [ "$OLDHEAD" = "$(git rev-parse HEAD)" ] && OLDHEAD="HEAD~1" || true

    while IFS='/' read -r _ libs _; do
        libs="${libs%.rules}"

        [ "$libs" = archived ] && continue
        list+=("$libs")
    done < <( git diff --name-only --diff-filter=AMR -M "$OLDHEAD" HEAD | grep -E "^libs/")
    # --diff-filter=AM : filter only added or modified

    # dedup
    printf '%s\n' "${list[@]}" | sort -u | xargs
}

# make target tag on given commit or HEAD
#  inputs: <target name> [commit id]
maketag() {
    local TAG="${1:-$(target)}"
    local COMMIT="${2:-HEAD}"

    # tag if remote branch exists
    if ! _git_ls_remote > /dev/null; then
        slogw "NO tag on local only branch."
        return 0 # no error code
    elif _git_ls_local > /dev/null; then
        slogw "NO tag with unstaged changes."
        return 0 # no error code
    fi

    slogi "$_EMOJI_GIT" "make tag $TAG => $COMMIT"

    git tag -a "$TAG" -m "$TAG" --force "$COMMIT"

    slogi "$_EMOJI_GIT" "push tag $TAG => origin"
    git push origin "$TAG" --force
}

env() {
    /usr/bin/env | grep -v "^PROMPT"
}

clean() {
    _init_target

    rm -rf "$_TARGET_WORKDIR"
    rm -rf "$_TARGET_LOGFILES"
    rm -f  "$_TARGET_MANIFEST"  # force fetch manifest again

    exit 0 # always exit here
}

distclean() {
    _init_target

    rm -rf "$PREFIX" && clean || true
}

# update libs to new version or die
#  input: name version
update() {
    _load "$1"

    slogi "$_EMOJI_RUN" ">>>>> update $1 $libs_ver-${libs_rev:-1} => $2 <<<<<"

    sed -i "$_LOAD_FILE" \
        -e "/libs_ver=/,/libs_build/s/$libs_ver/$2/g" \
        -e "/libs_sha=/s/=.*$/=/" || die "update $1 failed."

    # load again
    _load "$1"

    # load again and fetch
    _curl_urls "$(_url_file "$libs_url")" "${libs_url[@]}" || die "No update found"

    IFS=' ' read -r sha _ < <(sha256sum "$(_url_file "$libs_url")")
    sed "s/libs_sha=.*$/libs_sha=$sha/" -i "$_LOAD_FILE"

    # set libs_rev - cmdlet revision (packaging number)
    #  - _LIBS_PKGBUILD : real packaging number
    sed -i "$_LOAD_FILE" \
        -e '/^libs_rev=.*$/d' \
        -e '/^libs_ver=/a libs_rev=1'

    slogi "$_EMOJI_OK" "<<<<< updated $libs_name => $libs_ver >>>>>"
}

# print defined macros
# input: <include headers>
macros() {
    _init_target

    printf "#include <%s>\n" "$@" | "$CC" "$CPPFLAGS" -dM -E -v -
}

# create an entry for target
#  input: <target> <entry name>
#
#  note:
#   e.g: make_entry path/to/target path/to/entry
#    entry must inside target or its parent dir
make_entry() {
    local dir="${2%/*}" # destination directory
    local target="${1#"$dir/"}" # relative path

    slogi "$_EMOJI_RUN" "new entry ${2##*/} => $target"

    _init_target

    case "$_TARGET_NAME" in
        windows | cygwin)
            "$CC" $CFLAGS $LDFLAGS -DTARGET="\"$target\"" "$_TOPDIR/win32/entry.c" -o "$2"
            ;;
        *)
            ln -sfv "$target" "$2"
            ;;
    esac
}

_on_exit() {
    wait

    rm -rf "$TEMPDIR"
}

TEMPDIR="$(mktemp -d)"

trap _on_exit EXIT
trap 'exit 1' INT   # ctrl-c

_init_host || exit 110

case "$0" in
    *libs.sh)   "$@"        ;;
    *)
        func="${0##*/}"
        declare -F $func &> /dev/null || return 0
        "$func" "$@"
        ;;
esac
exit $?

# vim:ft=sh:ff=unix:fenc=utf-8:et:ts=4:sw=4:sts=4
