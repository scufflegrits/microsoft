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
# Optional: PROFILE_TEST_REPORT_DIR, a local folder for one JUnit XML report
# per edition (pwsh.xml, powershell.xml), for example
#   PROFILE_TEST_VM=user@host PROFILE_TEST_REPORT_DIR='./private/test reports/run-01' tests/run-on-vm.sh Detailed
# Earlier reports there are deleted first. A report that is not delivered
# counts as a failure. Analyzer findings are only in the console output.
# The Windows machine needs OpenSSH Server, PowerShell 7, Pester 5+, and
# PSScriptAnalyzer (see Invoke-Tests.ps1).
set -euo pipefail
# The remote commands are built here on purpose (SC2029); cleanup runs from trap (SC2317).
# shellcheck disable=SC2029,SC2317

vm=${PROFILE_TEST_VM:?set PROFILE_TEST_VM=user@host}
verbosity=${1:-Normal}
report_dir=${PROFILE_TEST_REPORT_DIR:-}
# shellcheck disable=SC2206
opts=(-o BatchMode=yes ${PROFILE_TEST_SSH_OPTS:-})
here=$(cd "$(dirname "$0")/.." && pwd)
remote="pp-tests-$$"
partial=""

cleanup() { ssh "${opts[@]}" "$vm" "rmdir /s /q $remote" >/dev/null 2>&1 || true; }
trap cleanup EXIT

stage=$(mktemp -d)
trap 'rm -rf "$stage"; if [[ -n $partial ]]; then rm -f -- "$partial"; fi; cleanup' EXIT
if [[ -n $report_dir ]]; then
    mkdir -p -- "$report_dir"
    rm -f -- "$report_dir/pwsh.xml" "$report_dir/powershell.xml"
fi
mkdir -p "$stage/$remote"
cp -r "$here/profile.ps1" "$here/profile-completion.ps1" "$here/Install-Profile.ps1" "$here/profile.d" "$here/tests" \
    "$here/powershell-profile-guide.md" "$here/powershell-profile-guide-CHANGELOG.md" "$stage/$remote/"
scp -q -r "${opts[@]}" "$stage/$remote" "$vm:"

status=0
for edition in pwsh powershell; do
    echo "=== $edition"
    report_arg=""
    # The remote path has no spaces; the local folder never reaches the remote command.
    if [[ -n $report_dir ]]; then report_arg=" -ReportPath $remote\\reports\\$edition.xml"; fi
    ssh "${opts[@]}" "$vm" "$edition -NoProfile -ExecutionPolicy Bypass -File $remote\\tests\\Invoke-Tests.ps1 -RequireAnalyzer -Output $verbosity$report_arg" || status=1
    if [[ -n $report_dir ]]; then
        # Download beside the final name, then rename, so a failed transfer
        # never leaves a partial file under the final name.
        if partial=$(mktemp "$report_dir/.$edition.xml.XXXXXX") &&
            scp -q "${opts[@]}" "$vm:$remote/reports/$edition.xml" "$partial" &&
            chmod "$(printf '%o' $((0666 & ~8#$(umask))))" "$partial" &&
            mv -f -- "$partial" "$report_dir/$edition.xml"; then
            echo "Report: $report_dir/$edition.xml"
        else
            echo "No report delivered for $edition." >&2
            status=1
        fi
        if [[ -n $partial ]]; then rm -f -- "$partial"; fi
        partial=""
    fi
done
exit $status
