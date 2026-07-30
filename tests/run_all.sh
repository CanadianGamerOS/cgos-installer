#!/usr/bin/env bash
# CGOS installer test harness. Safe to run anywhere: every destructive binary
# is stubbed, and the install-flow suites run inside `unshare -rm` with a
# tmpfs /mnt and a fake /etc. Nothing touches the real system.
cd "$(dirname "$(readlink -f "$0")")" || exit 1
bash setup_stubs.sh || exit 1
fail=0
bash t_unit.sh        || fail=1
bash t_menu.sh        || fail=1
if unshare -rm true 2>/dev/null; then
  unshare -rm bash t_install_ns.sh  || fail=1
  unshare -rm bash t_install_ns2.sh || fail=1
  unshare -rm bash t_install_ns3.sh || fail=1
else
  echo "SKIP: user namespaces unavailable — install-flow suites not run"
fi
exit $fail
