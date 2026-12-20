#!/bin/bash
# usage: tests/test_handle_thermald.sh   (no root, no dialog needed)
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "${TMP}"' EXIT
FAILS=0

eval "$(sed -n "/^handle_thermald() {/,/^}/p" "${ROOT}/share/pentoo-installer/copy_distro")"
type handle_thermald >/dev/null || { echo "handle_thermald not found"; exit 1; }

CHROOT_RC=0
chroot() {
	echo "$*" >>"${TMP}/chroot.log"
	return "${CHROOT_RC}"
}

export DESTDIR="${TMP}/dest"
export LOG="${TMP}/install.log"
mkdir -p "${DESTDIR}/etc/runlevels/default"
SERVICE="${DESTDIR}/etc/runlevels/default/thermald"

# usage: cpuinfo NAME LINES...
cpuinfo() {
	local _F="${TMP}/cpuinfo.${1}"
	shift
	printf '%s\n' "$@" >"${_F}"
}

# usage: run NAME EXPECTED_RC EXPECTED_CHROOT_LOG
run() {
	local _RC _GOT=
	rm -f "${TMP}/chroot.log"
	: >"${LOG}"
	handle_thermald >/dev/null
	_RC=$?
	[ -f "${TMP}/chroot.log" ] && _GOT="$(cat "${TMP}/chroot.log")"
	if [ "${_RC}" = "${2}" ] && [ "${_GOT}" = "${3}" ]; then
		echo "PASS: ${1}"
	else
		echo "FAIL: ${1}"; printf 'expected rc %s chroot:\n%s\ngot rc %s:\n%s\n' "${2}" "${3}" "${_RC}" "${_GOT}"
		FAILS=$((FAILS+1))
	fi
}

# usage: check_log NAME PATTERN
check_log() {
	if grep -q "${2}" "${LOG}"; then
		echo "PASS: ${1}"
	else
		echo "FAIL: ${1}"; FAILS=$((FAILS+1))
	fi
}

DEL="${DESTDIR} rc-update del thermald default"

cpuinfo intel "processor : 0" "vendor_id	: GenuineIntel" "model name	: Intel(R) Core(TM)"
cpuinfo amd "processor : 0" "vendor_id	: AuthenticAMD" "model name	: AMD Ryzen"
cpuinfo hygon "processor : 0" "vendor_id	: HygonGenuine"
cpuinfo arm "processor : 0" "BogoMIPS : 50.00" "CPU implementer : 0x41"
cpuinfo amdmodel "processor : 0" "vendor_id	: AuthenticAMD" "model name	: GenuineIntel lookalike"
cpuinfo modelonly "processor : 0" "model name	: GenuineIntel"

touch "${SERVICE}"

export CPUINFO="${TMP}/cpuinfo.intel"
run "Intel, thermald enabled: kept" 0 ""

CPUINFO="${TMP}/cpuinfo.amd"
run "AMD, thermald enabled: removed" 0 "${DEL}"
check_log "the removal is logged" "Not an Intel CPU, removing thermald from the default runlevel"

CPUINFO="${TMP}/cpuinfo.hygon"
run "Hygon, thermald enabled: removed" 0 "${DEL}"

CPUINFO="${TMP}/cpuinfo.arm"
run "no vendor_id: removed" 0 "${DEL}"

CPUINFO="${TMP}/cpuinfo.amdmodel"
run "AMD with GenuineIntel in another field: removed" 0 "${DEL}"

CPUINFO="${TMP}/cpuinfo.modelonly"
run "GenuineIntel only in model name: removed" 0 "${DEL}"

CPUINFO="${TMP}/cpuinfo.missing"
run "missing cpuinfo: removed" 0 "${DEL}"

mkdir "${TMP}/cpuinfo.dir"
CPUINFO="${TMP}/cpuinfo.dir"
run "unreadable cpuinfo: removed" 0 "${DEL}"

rm -f "${SERVICE}"
CPUINFO="${TMP}/cpuinfo.amd"
run "AMD, thermald not enabled" 0 ""

ln -s /nonexistent/thermald "${SERVICE}"
run "AMD, thermald enabled as a dangling symlink: removed" 0 "${DEL}"
rm -f "${SERVICE}"

touch "${SERVICE}"
CHROOT_RC=7
run "AMD, rc-update fails: logged, install goes on" 0 "${DEL}"
check_log "the failed removal is logged" "removing thermald from the default runlevel failed"
CHROOT_RC=0

if [ "${FAILS}" -ne 0 ]; then
	echo "${FAILS} failure(s)"
	exit 1
fi
echo "all tests passed"
