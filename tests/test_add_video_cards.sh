#!/bin/bash
# usage: tests/test_add_video_cards.sh   (no root, no dialog needed)
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "${TMP}"' EXIT
FAILS=0

eval "$(sed -n '/^add_video_cards() {/,/^}/p' "${ROOT}/share/pentoo-installer/copy_distro")"
type add_video_cards >/dev/null || { echo "add_video_cards not found"; exit 1; }

DIALOG_ANSWER=0
show_dialog() { return "${DIALOG_ANSWER}"; }
portageq() { echo "${TMP}/repo"; }

setup() {
	rm -rf "${TMP}/repo" "${TMP}/dest"
	mkdir -p "${TMP}/repo/scripts" "${TMP}/dest/etc/portage"
	printf 'CFLAGS="-O2"\n' >"${TMP}/dest/etc/portage/make.conf"
	printf '#!/bin/sh\necho "# test"\necho "VIDEO_CARDS=\\"intel\\""\n' >"${TMP}/repo/scripts/pentoo-video-cards"
	chmod +x "${TMP}/repo/scripts/pentoo-video-cards"
	: >"${TMP}/log"
	export DESTDIR="${TMP}/dest"
	export LOG="${TMP}/log"
	DIALOG_ANSWER=0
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

ORIG='CFLAGS="-O2"'

setup; rm "${TMP}/repo/scripts/pentoo-video-cards"
add_video_cards || FAILS=$((FAILS+1))
check "script missing" "${ORIG}"

setup; chmod -x "${TMP}/repo/scripts/pentoo-video-cards"
add_video_cards || FAILS=$((FAILS+1))
check "script not executable" "${ORIG}"

setup; printf 'VIDEO_CARDS="nvidia"\n' >>"${TMP}/dest/etc/portage/make.conf"
add_video_cards || FAILS=$((FAILS+1))
check "VIDEO_CARDS already set" "${ORIG}
VIDEO_CARDS=\"nvidia\""

setup; printf '#VIDEO_CARDS="nvidia"\n' >>"${TMP}/dest/etc/portage/make.conf"
add_video_cards || FAILS=$((FAILS+1))
check "commented VIDEO_CARDS does not block" "${ORIG}
#VIDEO_CARDS=\"nvidia\"

# test
VIDEO_CARDS=\"intel\""

setup; printf '#!/bin/sh\nexit 1\n' >"${TMP}/repo/scripts/pentoo-video-cards"
add_video_cards || FAILS=$((FAILS+1))
check "script fails" "${ORIG}"

setup; printf '#!/bin/sh\necho "# nothing"\n' >"${TMP}/repo/scripts/pentoo-video-cards"
add_video_cards || FAILS=$((FAILS+1))
check "script prints no VIDEO_CARDS" "${ORIG}"

setup; DIALOG_ANSWER=64
add_video_cards || FAILS=$((FAILS+1))
check "user says no" "${ORIG}"

setup
add_video_cards || FAILS=$((FAILS+1))
check "user says yes" "${ORIG}

# test
VIDEO_CARDS=\"intel\""
grep -q '^Appended to' "${TMP}/log" || { echo "FAIL: nothing logged"; FAILS=$((FAILS+1)); }

if [ "${FAILS}" -ne 0 ]; then
	echo "${FAILS} failure(s)"
	exit 1
fi
echo "all tests passed"
