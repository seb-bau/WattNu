#!/bin/bash
set -euo pipefail

fail() {
    printf 'Fehler: %s\n' "$*" >&2
    exit 1
}

cd "$(dirname "$0")"
[[ "$(uname -s)" == Darwin ]] || fail "Die iOS-Tests benötigen einen Mac mit Xcode."
[[ -d WattNu.xcodeproj ]] || fail "WattNu.xcodeproj fehlt neben dem Testskript."
if ! xcrun --find simctl >/dev/null 2>&1 && [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
xcrun --find simctl >/dev/null 2>&1 || fail "Bitte in Xcode unter Settings → Locations die Command Line Tools auswählen."
command -v python3 >/dev/null || fail "Für die Auswertung wird Python 3 benötigt."
xcodebuild -version || fail "Bitte Xcode einmal öffnen und die Einrichtung abschließen."

cache_dir="$HOME/Library/Caches/WattNu/Tests"
build_dir="$cache_dir/DerivedData"
mkdir -p "$cache_dir"
results="$(mktemp -d "$cache_dir/$(date +%Y-%m-%d_%H-%M-%S)-XXXXXX")"
printf 'Protokolle und Ergebnisse: %s\n' "$results"

xcrun simctl list runtimes --json > "$results/runtimes.json"
selection="$(python3 - "$results/runtimes.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as source:
    runtimes = json.load(source)["runtimes"]
candidates = []
for runtime in runtimes:
    if not runtime.get("isAvailable") or ".iOS-" not in runtime["identifier"]:
        continue
    version = tuple(map(int, runtime["version"].split(".")))
    if version < (18, 6):
        continue
    for device in runtime.get("supportedDeviceTypes", []):
        if device["name"].startswith("iPad"):
            priority = (version[:2] == (26, 2), version, device["name"] == "iPad mini (A17 Pro)")
            candidates.append((priority, device["identifier"], runtime["identifier"], device["name"], runtime["version"]))
if not candidates:
    sys.exit("Kein passender iPad-Simulator gefunden. Bitte in Xcode unter Settings → Components einen iOS-Simulator ab 18.6 installieren.")
_, device_id, runtime_id, name, version = max(candidates)
print(device_id, runtime_id, name, "mit iOS", version)
PY
)"
read -r device_type runtime_id device_name <<< "$selection"
printf 'Testgerät: %s\n' "$device_name"
simulator_id="$(xcrun simctl create "WattNu Tests" "$device_type" "$runtime_id")"

remove_test_simulator() {
    xcrun simctl shutdown "$simulator_id" >/dev/null 2>&1 || true
    xcrun simctl delete "$simulator_id" || printf 'Testgerät %s konnte nicht entfernt werden.\n' "$simulator_id" >&2
}
trap remove_test_simulator EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

build_options=(
    -project WattNu.xcodeproj -scheme WattNu -configuration Debug
    -destination "platform=iOS Simulator,id=$simulator_id"
    -derivedDataPath "$build_dir" -enableCodeCoverage NO CODE_SIGNING_ALLOWED=NO
)
printf '\n[1/4] App und Tests kompilieren …\n'
if ! xcodebuild "${build_options[@]}" build-for-testing > "$results/Build.log" 2>&1; then
    if grep -q '^Stack dump:' "$results/Build.log"; then
        printf 'Der Compiler ist abgestürzt. Auszug aus dem Absturzbericht:\n' >&2
        awk '
            /^Stack dump:/ { in_dump = 1; next }
            in_dump && /^(Stack dump without|Failed frontend command:)/ { exit }
            in_dump && !/Program arguments:/ { print; if (++lines == 15) exit }
        ' "$results/Build.log" >&2
    elif ! grep -Ei -m 10 -A 4 '(^|:[[:space:]]+)(fatal )?error:' "$results/Build.log" >&2; then
        tail -n 40 "$results/Build.log" >&2
    fi
    fail "Kompilierung fehlgeschlagen. Vollständiges Protokoll: $results/Build.log"
fi

printf '\n[2/4] iPad für die Tests vorbereiten …\n'
xcrun simctl bootstatus "$simulator_id" -b
app_path="$build_dir/Build/Products/Debug-iphonesimulator/WattNu.app"
bundle_id="$(plutil -extract CFBundleIdentifier raw "$app_path/Info.plist")"
xcrun simctl install "$simulator_id" "$app_path"
xcrun simctl privacy "$simulator_id" grant location "$bundle_id"

run_tests() {
    local target="$1"
    xcodebuild "${build_options[@]}" test-without-building \
        -only-testing:"$target" -parallel-testing-enabled NO \
        -test-timeouts-enabled YES -default-test-execution-time-allowance 240 \
        -maximum-test-execution-time-allowance 240 \
        -resultBundlePath "$results/$target.xcresult" 2>&1 | tee "$results/$target.log"
}

status=0
printf '\n[3/4] Fachlogik prüfen …\n'
run_tests WattNuTests || status=1
printf '\n[4/4] Bedienung auf dem iPad prüfen …\n'
run_tests WattNuUITests || status=1

printf '\nErgebnis der WattNu-Tests\n'
python3 - "$results" <<'PY' || status=1
import json
import pathlib
import subprocess
import sys

failed = False
for target, label in [("WattNuTests", "Fachlogik"), ("WattNuUITests", "iPad-Bedienung")]:
    path = pathlib.Path(sys.argv[1]) / (target + ".xcresult")
    try:
        summary = json.loads(subprocess.check_output([
            "xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(path)
        ], timeout=30))
        print(f"{label}: {summary['passedTests']} bestanden, {summary['failedTests']} fehlgeschlagen, "
              f"{summary['skippedTests']} übersprungen.")
        if not summary["totalTestCount"]:
            print(f"{label}: Keine Tests gefunden.")
            failed = True
        if summary["failedTests"] or summary["result"] != "Passed":
            failed = True
        for failure in summary.get("testFailures", []):
            print("  ", failure.get("testName", target), failure.get("failureText", ""))
    except (subprocess.SubprocessError, ValueError, KeyError) as error:
        print(f"{label}: Ergebnis nicht auswertbar ({error}).")
        failed = True
sys.exit(int(failed))
PY
printf 'Protokolle und Xcode-Berichte: %s\n' "$results"
[[ "$status" == 0 ]] || fail "Der Testlauf ist fehlgeschlagen oder unvollständig."
printf 'Beide Testgruppen erfolgreich abgeschlossen.\n'
