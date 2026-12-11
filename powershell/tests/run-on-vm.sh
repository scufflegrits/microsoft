#!/usr/bin/env bash
# The remote commands are built here on purpose (SC2029); cleanup runs from trap (SC2317).
# shellcheck disable=SC2029,SC2317
# Run the profile test suite on a Windows machine over SSH, in PowerShell 7
# and Windows PowerShell 5.1. Copies this folder to a scratch directory in
# the remote user's home, runs tests/Invoke-Tests.ps1 in both editions, and
# removes the copy. Exit status: 0 only if both editions pass.
#
#   PROFILE_TEST_VM=user@host tests/run-on-vm.sh [Normal|Detailed]
#
# Optional: PROFILE_TEST_SSH_OPTS, extra ssh/scp options, for example
#   "-i ~/.ssh/id_ed25519 -o UserKnownHostsFile=~/.ssh/win11_known_hosts"
# The Windows machine needs OpenSSH Server, PowerShell 7, Pester 5+, and
# PSScriptAnalyzer (see Invoke-Tests.ps1).
set -euo pipefail
# The remote commands are built here on purpose (SC2029); cleanup runs from trap (SC2317).
# shellcheck disable=SC2029,SC2317

vm=${PROFILE_TEST_VM:?set PROFILE_TEST_VM=user@host}
verbosity=${1:-Normal}
# shellcheck disable=SC2206
opts=(-o BatchMode=yes ${PROFILE_TEST_SSH_OPTS:-})
here=$(cd "$(dirname "$0")/.." && pwd)
remote="pp-tests-$$"

cleanup() { ssh "${opts[@]}" "$vm" "rmdir /s /q $remote" >/dev/null 2>&1 || true; }
trap cleanup EXIT

stage=$(mktemp -d)
trap 'rm -rf "$stage"; cleanup' EXIT
mkdir -p "$stage/$remote"
cp -r "$here/profile.ps1" "$here/profile-completion.ps1" "$here/Install-Profile.ps1" "$here/profile.d" "$here/tests" \
    "$here/powershell-profile-guide.md" "$here/powershell-profile-guide-CHANGELOG.md" "$stage/$remote/"
scp -q -r "${opts[@]}" "$stage/$remote" "$vm:"

status=0
for edition in pwsh powershell; do
    echo "=== $edition"
    ssh "${opts[@]}" "$vm" "$edition -NoProfile -ExecutionPolicy Bypass -File $remote\\tests\\Invoke-Tests.ps1 -Output $verbosity" || status=1
done
exit $status
