#!/bin/bash
# usage: tests/test_handle_vm_tools.sh   (no root, no dialog needed)
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "${TMP}"' EXIT
FAILS=0

eval "$(sed -n "/^handle_vm_tools() {/,/^}/p" "${ROOT}/share/pentoo-installer/copy_distro")"
type handle_vm_tools >/dev/null || { echo "handle_vm_tools not found"; exit 1; }

# LIVE and DEST: 0 if open-vm-tools is installed on the live system / in the
# install, 1 if not; CARDS is the install's VIDEO_CARDS, CARDS_RC what
# portageq envvar returns
LIVE=0
DEST=0
CARDS=
CARDS_RC=0
CHROOT_FAIL_ON=
portageq() {
	[ "${1}" = has_version ] && [ "${3}" = app-emulation/open-vm-tools ] || return 1
	case "${2}" in
		/) return "${LIVE}" ;;
		"${DESTDIR}") return "${DEST}" ;;
	esac
	return 1
}
chroot() {
	if [ "${2}" = portageq ] && [ "${3}" = envvar ] && [ "${4}" = VIDEO_CARDS ]; then
		echo "${CARDS}"
		return "${CARDS_RC}"
	fi
	echo "$*" >>"${TMP}/chroot.log"
	[ -n "${CHROOT_FAIL_ON}" ] && [[ "$*" == *"${CHROOT_FAIL_ON}"* ]] && return 7
	return 0
}

export DESTDIR=/dest
export LOG="${TMP}/install.log"
export vm_from="test"

# usage: run NAME EXPECTED_RC EXPECTED_CHROOT_LOG (lines separated by newlines)
run() {
	local _RC _GOT=
	rm -f "${TMP}/chroot.log"
	handle_vm_tools >/dev/null
	_RC=$?
	[ -f "${TMP}/chroot.log" ] && _GOT="$(cat "${TMP}/chroot.log")"
	if [ "${_RC}" = "${2}" ] && [ "${_GOT}" = "${3}" ]; then
		echo "PASS: ${1}"
	else
		echo "FAIL: ${1}"; printf 'expected rc %s chroot:\n%s\ngot rc %s:\n%s\n' "${2}" "${3}" "${_RC}" "${_GOT}"
		FAILS=$((FAILS+1))
	fi
}

EMERGE="/dest emerge --noreplace --nodeps app-emulation/open-vm-tools"
RCUPDATE="/dest rc-update add vmware-tools default"
REMOVE="/dest emerge --rage-clean app-emulation/open-vm-tools"
PROFILE="amdgpu radeonsi radeon intel i915 nvidia nouveau virgl vmware dummy fbdev vesa"

vm=VMware; LIVE=0; DEST=0; CARDS=vmware; CARDS_RC=0; CHROOT_FAIL_ON=
run "VMware, installed" 0 "${EMERGE}
${RCUPDATE}"

vm=VMware; LIVE=1; DEST=1
run "VMware, not installed" 0 ""

vm=VMware; LIVE=0; DEST=0; CARDS=intel
run "VMware, installed, VIDEO_CARDS without vmware" 0 "${EMERGE}
${RCUPDATE}"

vm=VMware; CARDS=vmware; CHROOT_FAIL_ON=emerge
run "VMware, emerge fails" 7 "${EMERGE}"
CHROOT_FAIL_ON=

LIVE=0; DEST=0
for vm in VirtualBox Qemu/KVM Xen "MS Hyper-V" ""; do
	CARDS=intel
	run "${vm:-no vm}, VIDEO_CARDS written without vmware: removed" 0 "${REMOVE}"
	CARDS=""
	run "${vm:-no vm}, empty VIDEO_CARDS: removed" 0 "${REMOVE}"
	CARDS=${PROFILE}
	run "${vm:-no vm}, the profile's VIDEO_CARDS: kept" 0 ""
done

vm=VirtualBox; CARDS=vmware
run "VirtualBox VMSVGA, VIDEO_CARDS=vmware: kept" 0 ""

vm=""; CARDS="intel vmwarex"
run "no vm, a value that only starts with vmware: removed" 0 "${REMOVE}"

vm=""; DEST=1; CARDS=intel
run "no vm, not in the install" 0 ""

vm=""; DEST=0; CARDS=intel; CARDS_RC=1
run "no vm, VIDEO_CARDS unreadable: kept" 0 ""
CARDS_RC=0

vm=""; CHROOT_FAIL_ON=rage-clean
run "no vm, removal fails: logged, install goes on" 0 "${REMOVE}"
CHROOT_FAIL_ON=
if grep -q "removing app-emulation/open-vm-tools failed" "${LOG}"; then
	echo "PASS: the failed removal is logged"
else
	echo "FAIL: the failed removal is not logged"; FAILS=$((FAILS+1))
fi

if [ "${FAILS}" -ne 0 ]; then
	echo "${FAILS} failure(s)"
	exit 1
fi
echo "all tests passed"
