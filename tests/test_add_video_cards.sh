#!/bin/bash
# usage: tests/test_add_video_cards.sh   (no root, no dialog needed)
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "${TMP}"' EXIT
FAILS=0

for _FUNC in video_cards_script add_video_cards sync_nvidia_drivers handle_nvidia_drivers; do
	eval "$(sed -n "/^${_FUNC}() {/,/^}/p" "${ROOT}/share/pentoo-installer/copy_distro")"
	type "${_FUNC}" >/dev/null || { echo "${_FUNC} not found"; exit 1; }
done

DIALOG_ANSWER=0
NVIDIA_WORD=none
HAS_NVIDIA=0
HAS_NVIDIA_581=1
LIVE_VER=
DEST_VER=
QUICKPKG_RC=0
EMERGE_RC=0
show_dialog() { return "${DIALOG_ANSWER}"; }
portageq() {
	case "${1}" in
		has_version)
			[ "${2}" = "${DESTDIR}" ] || return 1
			case "${3}" in
				'>=x11-drivers/nvidia-drivers-581') return "${HAS_NVIDIA_581}" ;;
				x11-drivers/nvidia-drivers) return "${HAS_NVIDIA}" ;;
			esac
			return 1 ;;
		best_version)
			if [ "${2}" = / ]; then
				echo "${LIVE_VER}"
			elif [ "${2}" = "${DESTDIR}" ]; then
				echo "${DEST_VER}"
			fi ;;
	esac
}
quickpkg() { echo "quickpkg PKGDIR=${PKGDIR} $*" >>"${TMP}/pkg.log"; return "${QUICKPKG_RC}"; }
emerge() { echo "emerge PKGDIR=${PKGDIR} $*" >>"${TMP}/pkg.log"; return "${EMERGE_RC}"; }
chroot() { echo "$*" >>"${TMP}/chroot.log"; }

SCRIPT="${TMP}/bin/pentoo-video-cards"
PATH="${TMP}/bin:${PATH}"

new_script() {
	cat >"${SCRIPT}" <<'EOS'
#!/bin/bash
ROOT_DIR=
WRITE=0
NVIDIA=0
while [ $# -gt 0 ]; do
	case "$1" in
		--root) ROOT_DIR="$2"; shift ;;
		--write) WRITE=1 ;;
		--nvidia) NVIDIA=1 ;;
	esac
	shift
done
if [ "${NVIDIA}" = 1 ]; then
	cat "$(dirname "$0")/nvidia_word"
elif [ "${WRITE}" = 1 ]; then
	printf '\n# written\nVIDEO_CARDS="intel"\n' >>"${ROOT_DIR}/etc/portage/make.conf"
else
	echo "# test"
	echo 'VIDEO_CARDS="intel"'
fi
EOS
	chmod +x "${SCRIPT}"
}

old_script() {
	printf '#!/bin/sh\necho "# test"\necho "VIDEO_CARDS=\\"intel\\""\n' >"${SCRIPT}"
	chmod +x "${SCRIPT}"
}

setup() {
	rm -rf "${TMP:?}/bin" "${TMP}/dest" "${TMP}/chroot.log" "${TMP}/pkg.log"
	mkdir -p "${TMP}/bin" "${TMP}/dest/etc/portage" "${TMP}/dest/var/tmp"
	hash -r
	printf 'CFLAGS="-O2"\n' >"${TMP}/dest/etc/portage/make.conf"
	new_script
	echo "${NVIDIA_WORD}" >"${TMP}/bin/nvidia_word"
	: >"${TMP}/log"
	export DESTDIR="${TMP}/dest"
	export LOG="${TMP}/log"
	DIALOG_ANSWER=0
	HAS_NVIDIA=0
	HAS_NVIDIA_581=1
	LIVE_VER=
	DEST_VER=
	QUICKPKG_RC=0
	EMERGE_RC=0
}

check() {
	local _NAME="${1}" _EXPECT="${2}" _GOT
	_GOT="$(cat "${TMP}/dest/etc/portage/make.conf")"
	if [ "${_GOT}" = "${_EXPECT}" ]; then
		echo "PASS: ${_NAME}"
	else
		echo "FAIL: ${_NAME}"; printf 'expected:\n%s\ngot:\n%s\n' "${_EXPECT}" "${_GOT}"
		FAILS=$((FAILS+1))
	fi
}

check_log() {
	if grep -q "${2}" "${TMP}/log"; then
		echo "PASS: ${1}"
	else
		echo "FAIL: ${1} (no '${2}' in log)"; FAILS=$((FAILS+1))
	fi
}

# usage: check_nvidia NAME EXPECTED_CHROOT_ARGS (empty for no chroot call)
check_nvidia() {
	local _GOT=
	[ -f "${TMP}/chroot.log" ] && _GOT="$(cat "${TMP}/chroot.log")"
	if [ "${_GOT}" = "${2}" ]; then
		echo "PASS: ${1}"
	else
		echo "FAIL: ${1}"; printf 'expected chroot: %s\ngot: %s\n' "${2}" "${_GOT}"
		FAILS=$((FAILS+1))
	fi
}

ORIG='CFLAGS="-O2"'
WRITTEN="${ORIG}

# written
VIDEO_CARDS=\"intel\""
APPENDED="${ORIG}

# test
VIDEO_CARDS=\"intel\""

setup; rm "${SCRIPT}"
add_video_cards || FAILS=$((FAILS+1))
check "script missing" "${ORIG}"

setup; chmod -x "${SCRIPT}"
add_video_cards || FAILS=$((FAILS+1))
check "script not executable" "${ORIG}"

setup; printf '#!/bin/sh\nexit 1\n' >"${SCRIPT}"
add_video_cards || FAILS=$((FAILS+1))
check "script fails" "${ORIG}"

setup; printf '#!/bin/sh\necho "# nothing"\n' >"${SCRIPT}"
add_video_cards || FAILS=$((FAILS+1))
check "script prints no VIDEO_CARDS" "${ORIG}"

setup; DIALOG_ANSWER=64
add_video_cards || FAILS=$((FAILS+1))
check "user says no" "${ORIG}"

setup; DIALOG_ANSWER=64; old_script
add_video_cards || FAILS=$((FAILS+1))
check "user says no, old script" "${ORIG}"

setup
add_video_cards || FAILS=$((FAILS+1))
check "user says yes, script writes make.conf" "${WRITTEN}"
check_log "write logged" '^Wrote VIDEO_CARDS'

setup; printf 'VIDEO_CARDS="nvidia"\n' >>"${TMP}/dest/etc/portage/make.conf"
add_video_cards || FAILS=$((FAILS+1))
check "existing VIDEO_CARDS goes to the script" "${ORIG}
VIDEO_CARDS=\"nvidia\"

# written
VIDEO_CARDS=\"intel\""

setup; old_script
add_video_cards || FAILS=$((FAILS+1))
check "old script falls back to appending" "${APPENDED}"
check_log "append logged" '^Appended to'

setup; old_script
sed -i "2i case \"\$1\" in --write) exit 1;; esac" "${SCRIPT}"
add_video_cards || FAILS=$((FAILS+1))
check "--write fails, falls back to appending" "${APPENDED}"

setup
video_cards_script >"${TMP}/out" || FAILS=$((FAILS+1))
if [ "$(cat "${TMP}/out")" = "${SCRIPT}" ]; then echo "PASS: helper prints path"; else echo "FAIL: helper prints path"; FAILS=$((FAILS+1)); fi

setup; rm "${SCRIPT}"
if video_cards_script >/dev/null; then echo "FAIL: helper succeeds without script"; FAILS=$((FAILS+1)); else echo "PASS: helper fails without script"; fi

RAGE="${TMP}/dest emerge --rage-clean x11-drivers/nvidia-drivers"
CLEAN=

setup; NVIDIA_WORD=none; echo none >"${TMP}/bin/nvidia_word"; HAS_NVIDIA=1
handle_nvidia_drivers || FAILS=$((FAILS+1))
check_nvidia "nvidia not installed" "${CLEAN}"

setup; echo current >"${TMP}/bin/nvidia_word"
handle_nvidia_drivers || FAILS=$((FAILS+1))
check_nvidia "nvidia current" "${CLEAN}"
check_log "keeping logged" 'keeping it'

setup; echo none >"${TMP}/bin/nvidia_word"
handle_nvidia_drivers || FAILS=$((FAILS+1))
check_nvidia "nvidia none" "${RAGE}"

setup; echo nouveau >"${TMP}/bin/nvidia_word"
handle_nvidia_drivers || FAILS=$((FAILS+1))
check_nvidia "nvidia nouveau" "${RAGE}"

setup; echo 580 >"${TMP}/bin/nvidia_word"; HAS_NVIDIA_581=0
handle_nvidia_drivers || FAILS=$((FAILS+1))
check_nvidia "nvidia 580 with >=581 installed" "${RAGE}"

setup; echo 580 >"${TMP}/bin/nvidia_word"; HAS_NVIDIA_581=1
handle_nvidia_drivers || FAILS=$((FAILS+1))
check_nvidia "nvidia 580 with 580 installed" "${CLEAN}"

setup; old_script
handle_nvidia_drivers || FAILS=$((FAILS+1))
check_nvidia "nvidia old script" "${CLEAN}"
check_log "unexpected output logged" 'unexpected output'

setup; rm "${SCRIPT}"
handle_nvidia_drivers || FAILS=$((FAILS+1))
check_nvidia "nvidia script missing" "${CLEAN}"

check_sync() {
	local _NAME="${1}" _EXPECT="${2}" _GOT
	_GOT="$(cat "${TMP}/pkg.log" 2>/dev/null | sed "s|PKGDIR=${TMP}/dest/var/tmp/[^ ]*|PKGDIR=X|")"
	if [ "${_GOT}" = "${_EXPECT}" ] && [ -z "$(ls -A "${TMP}/dest/var/tmp")" ]; then
		echo "PASS: ${_NAME}"
	else
		echo "FAIL: ${_NAME}"; printf 'expected:\n%s\ngot:\n%s\nvar/tmp: %s\n' "${_EXPECT}" "${_GOT}" "$(ls -A "${TMP}/dest/var/tmp")"
		FAILS=$((FAILS+1))
	fi
}

N580=x11-drivers/nvidia-drivers-580.196.07
N595=x11-drivers/nvidia-drivers-595.112.13
SYNC="quickpkg PKGDIR=X --include-config=y =${N580}
emerge PKGDIR=X --root=${TMP}/dest --usepkgonly --binpkg-changed-deps=n --binpkg-respect-use=n --nodeps --oneshot =${N580}"

setup
sync_nvidia_drivers || FAILS=$((FAILS+1))
check_sync "sync: no nvidia-drivers on the live system" ""

setup; LIVE_VER=${N595}; DEST_VER=${N595}
sync_nvidia_drivers || FAILS=$((FAILS+1))
check_sync "sync: same version" ""

setup; LIVE_VER=${N580}; DEST_VER=${N595}
sync_nvidia_drivers || FAILS=$((FAILS+1))
check_sync "sync: 580 built at boot replaces 595" "${SYNC}"
check_log "sync logged" "Synced ${N580}"

setup; LIVE_VER=${N580}; DEST_VER=${N595}; QUICKPKG_RC=1
sync_nvidia_drivers || FAILS=$((FAILS+1))
check_sync "sync: quickpkg fails" "quickpkg PKGDIR=X --include-config=y =${N580}"
check_log "sync failure logged" "syncing ${N580} failed"

setup; LIVE_VER=${N580}; DEST_VER=${N595}; EMERGE_RC=1
sync_nvidia_drivers || FAILS=$((FAILS+1))
check_sync "sync: emerge fails" "${SYNC}"
check_log "sync emerge failure logged" "syncing ${N580} failed"

if [ "${FAILS}" -ne 0 ]; then
	echo "${FAILS} failure(s)"
	exit 1
fi
echo "all tests passed"
