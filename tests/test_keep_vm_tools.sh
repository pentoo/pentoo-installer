#!/bin/bash
# usage: tests/test_keep_vm_tools.sh   (no root, no dialog needed)
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "${TMP}"' EXIT
FAILS=0

eval "$(sed -n "/^keep_vm_tools() {/,/^}/p" "${ROOT}/share/pentoo-installer/copy_distro")"
type keep_vm_tools >/dev/null || { echo "keep_vm_tools not found"; exit 1; }

INSTALLED=0
CHROOT_FAIL_ON=
portageq() {
	[ "${1}" = has_version ] && [ "${2}" = / ] && [ "${3}" = app-emulation/open-vm-tools ] || return 1
	return "${INSTALLED}"
}
chroot() {
	echo "$*" >>"${TMP}/chroot.log"
	[ -n "${CHROOT_FAIL_ON}" ] && [[ "$*" == *"${CHROOT_FAIL_ON}"* ]] && return 7
	return 0
}

export DESTDIR=/dest
export vm_from="test"

# usage: run NAME EXPECTED_RC EXPECTED_CHROOT_LOG (lines separated by newlines)
run() {
	local _RC _GOT=
	rm -f "${TMP}/chroot.log"
	keep_vm_tools >/dev/null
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

vm=VMware; INSTALLED=0; CHROOT_FAIL_ON=
run "VMware, installed" 0 "${EMERGE}
${RCUPDATE}"

vm=VMware; INSTALLED=1
run "VMware, not installed" 0 ""

INSTALLED=0
for vm in VirtualBox Qemu/KVM Xen "MS Hyper-V" ""; do
	run "${vm:-no vm}, installed" 0 ""
done

vm=VMware; INSTALLED=0; CHROOT_FAIL_ON=emerge
run "VMware, emerge fails" 7 "${EMERGE}"

if [ "${FAILS}" -ne 0 ]; then
	echo "${FAILS} failure(s)"
	exit 1
fi
echo "all tests passed"
