#!/usr/bin/env bash
# The remote commands are built here on purpose (SC2029); cleanup runs from trap (SC2317, SC2329).
# shellcheck disable=SC2029,SC2317,SC2329
# Run the suite in pwsh on a scratch copy over SSH. Clean up on exit.
#
#   PROFILE_TEST_VM=user@host tests/run-on-vm.sh [Normal|Detailed]
#
# Optional: PROFILE_TEST_SSH_OPTS, extra ssh/scp options, for example
#   "-i ~/.ssh/id_ed25519 -o UserKnownHostsFile=~/.ssh/win11_known_hosts"
# Optional: PROFILE_TEST_REPORT_DIR, a local folder for one JUnit XML report
# (pwsh.xml), for example
#   PROFILE_TEST_VM=user@host PROFILE_TEST_REPORT_DIR='./private/test reports/run-01' tests/run-on-vm.sh Detailed
# Earlier reports there are deleted first. A report that is not delivered
# counts as a failure. Analyzer findings are only in the console output.
# The Windows machine needs OpenSSH Server, PowerShell 7.6+, Pester 6.3.0+, and
# PSScriptAnalyzer (see Invoke-Tests.ps1).
set -euo pipefail

verbosity=${1:-Normal}
case $verbosity in
    Normal|Detailed) ;;
    *) echo "Invalid verbosity '$verbosity'; use Normal or Detailed." >&2; exit 2 ;;
esac
vm=${PROFILE_TEST_VM:?set PROFILE_TEST_VM=user@host}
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
    rm -f -- "$report_dir/pwsh.xml"
fi
mkdir -p "$stage/$remote"
cp -r "$here/profile.ps1" "$here/profile-completion.ps1" "$here/Install-Profile.ps1" "$here/profile.d" "$here/tests" \
    "$here/powershell-profile-guide.md" "$here/powershell-profile-guide-CHANGELOG.md" "$stage/$remote/"
scp -q -r "${opts[@]}" "$stage/$remote" "$vm:"

status=0
report_arg=""
# The remote path has no spaces; the local folder never reaches the remote command.
if [[ -n $report_dir ]]; then report_arg=" -ReportPath $remote\\reports\\pwsh.xml"; fi
ssh "${opts[@]}" "$vm" "pwsh -NoProfile -ExecutionPolicy Bypass -File $remote\\tests\\Invoke-Tests.ps1 -RequireAnalyzer -Output $verbosity$report_arg" || status=1
if [[ -n $report_dir ]]; then
    # Download beside the final name, then rename, so a failed transfer
    # never leaves a partial file under the final name.
    if partial=$(mktemp "$report_dir/.pwsh.xml.XXXXXX") &&
        scp -q "${opts[@]}" "$vm:$remote/reports/pwsh.xml" "$partial" &&
        chmod "$(printf '%o' $((0666 & ~8#$(umask))))" "$partial" &&
        mv -f -- "$partial" "$report_dir/pwsh.xml"; then
        echo "Report: $report_dir/pwsh.xml"
    else
        echo "No report delivered for pwsh." >&2
        status=1
    fi
    if [[ -n $partial ]]; then rm -f -- "$partial"; fi
fi
exit $status
