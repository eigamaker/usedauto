#!/bin/bash

set -euo pipefail

REPORT="business-types"
SEEDS=""
YEARS="10"
BUSINESS_TYPES="general,sports,camper,imported,outdoor,commercial,welfare,mobileBusiness"
GROWTH_PLANS="none,expansion,stores,specialty,loyalty,delegated,signboard,thrift,lighten,proposals"
# Nearby seeds share dice (the game rolls on seed + a small number), so these are
# far apart: 1,000,003 times 4 to 13. Times 1 to 3 were used to tune the auto player.
# Keep in step with GrowthStrategySimulationTests.defaultSeeds.
GROWTH_SEEDS="4000012,5000015,6000018,7000021,8000024,9000027,10000030,11000033,12000036,13000039"
DESTINATION="${SIM_DESTINATION:-}"
OUTPUT_DIR=""

usage() {
    cat <<USAGE
Usage: $0 [options]
  --report business-types|growth   Which check to run (default: business-types)
  --seeds 1...30|1,2,3             Default: 1...30. For growth, ten seeds far apart:
                                   $GROWTH_SEEDS
  --years 1...10                   Default: 10
  --business-types LIST            general,sports,camper,imported,outdoor,commercial,welfare,mobileBusiness
  --growth-plans LIST              none,expansion,stores,specialty,loyalty,delegated,signboard,thrift,lighten,proposals
                                   (none is always run: the others are measured against it.
                                   delegated leaves the shop to its staff from week 24)
  --destination DEST               Must contain an explicit Simulator id
  --output DIR
USAGE
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --report)
            REPORT="$2"
            shift 2
            ;;
        --seeds)
            SEEDS="$2"
            shift 2
            ;;
        --years)
            YEARS="$2"
            shift 2
            ;;
        --business-types)
            BUSINESS_TYPES="$2"
            shift 2
            ;;
        --growth-plans)
            GROWTH_PLANS="$2"
            shift 2
            ;;
        --destination)
            DESTINATION="$2"
            shift 2
            ;;
        --output)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

case "$REPORT" in
    business-types)
        SEEDS="${SEEDS:-1...30}"
        TEST_ID="LongTermSimulationTests/testGenerateTenYearBusinessTypeReport"
        REPORT_NAME="business-type-report"
        ;;
    growth)
        SEEDS="${SEEDS:-$GROWTH_SEEDS}"
        TEST_ID="GrowthStrategySimulationTests/testGenerateGrowthStrategyReport"
        REPORT_NAME="growth-strategy-report"
        ;;
    *)
        echo "--report must be business-types or growth" >&2
        exit 2
        ;;
esac

if [[ ! "$YEARS" =~ ^[0-9]+$ ]] || (( YEARS < 1 || YEARS > 10 )); then
    echo "--years must be an integer from 1 through 10" >&2
    exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DEVICE_ID=""
if [[ -z "$DESTINATION" ]]; then
    DEVICE_ID="$(xcrun simctl list devices available \
        | sed -n 's/.*iPhone 16 (\([0-9A-F-]*\)) (.*/\1/p' \
        | head -n 1)"
    if [[ -z "$DEVICE_ID" ]]; then
        DEVICE_ID="$(xcrun simctl list devices available \
            | sed -n 's/.*iPhone[^()]*(\([0-9A-F-]*\)) (.*/\1/p' \
            | head -n 1)"
    fi
    if [[ -z "$DEVICE_ID" ]]; then
        echo "No available iPhone Simulator was found. Pass --destination explicitly." >&2
        exit 1
    fi
    DESTINATION="platform=iOS Simulator,id=$DEVICE_ID"
elif [[ "$DESTINATION" =~ id=([^,]+) ]]; then
    DEVICE_ID="${BASH_REMATCH[1]}"
else
    echo "A custom --destination must contain an explicit Simulator id." >&2
    exit 2
fi
if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR="$PROJECT_DIR/build/simulation-results/$(date -u +%Y%m%dT%H%M%SZ)"
elif [[ "$OUTPUT_DIR" != /* ]]; then
    OUTPUT_DIR="$PROJECT_DIR/$OUTPUT_DIR"
fi

mkdir -p "$OUTPUT_DIR"
RESULT_BUNDLE="$OUTPUT_DIR/TestResults.xcresult"
ATTACHMENTS_DIR="$OUTPUT_DIR/attachments"
LOG_FILE="$OUTPUT_DIR/xcodebuild.log"
DERIVED_DATA_ARGS=()
if [[ -n "${SIM_DERIVED_DATA_PATH:-}" ]]; then
    if [[ "$SIM_DERIVED_DATA_PATH" = /* ]]; then
        DERIVED_DATA_ARGS=(-derivedDataPath "$SIM_DERIVED_DATA_PATH")
    else
        DERIVED_DATA_ARGS=(-derivedDataPath "$PROJECT_DIR/$SIM_DERIVED_DATA_PATH")
    fi
fi

echo "Long-term simulation: $REPORT"
echo "  seeds: $SEEDS"
echo "  years: $YEARS"
if [[ "$REPORT" == growth ]]; then
    echo "  growth plans: $GROWTH_PLANS"
else
    echo "  business types: $BUSINESS_TYPES"
fi
echo "  output: $OUTPUT_DIR"

xcrun simctl boot "$DEVICE_ID" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$DEVICE_ID" -b >/dev/null

# The tests run inside the Simulator, so they only see variables set there.
VARIABLE_NAMES=(
    RUN_LONG_TERM_TESTS
    RUN_LONG_TERM_SIMULATION
    SIMULATION_SEEDS
    SIMULATION_YEARS
    SIMULATION_BUSINESS_TYPES
    SIMULATION_GROWTH_PLANS
    SWIFT_DETERMINISTIC_HASHING
)
cleanup_environment() {
    local name
    for name in "${VARIABLE_NAMES[@]}"; do
        xcrun simctl spawn "$DEVICE_ID" launchctl unsetenv "$name" >/dev/null 2>&1 || true
    done
}
trap cleanup_environment EXIT

set_variable() {
    xcrun simctl spawn "$DEVICE_ID" launchctl setenv "$1" "$2"
}
set_variable RUN_LONG_TERM_TESTS 1
set_variable RUN_LONG_TERM_SIMULATION 1
set_variable SIMULATION_SEEDS "$SEEDS"
set_variable SIMULATION_YEARS "$YEARS"
set_variable SIMULATION_BUSINESS_TYPES "$BUSINESS_TYPES"
set_variable SIMULATION_GROWTH_PLANS "$GROWTH_PLANS"
set_variable SWIFT_DETERMINISTIC_HASHING 1

(
    cd "$PROJECT_DIR"
    xcodebuild test \
        -project UsedCarCity.xcodeproj \
        -scheme UsedCarCity \
        -destination "$DESTINATION" \
        "-only-testing:UsedCarCityTests/$TEST_ID" \
        -parallel-testing-enabled NO \
        -test-timeouts-enabled NO \
        ${DERIVED_DATA_ARGS[@]+"${DERIVED_DATA_ARGS[@]}"} \
        -resultBundlePath "$RESULT_BUNDLE" \
        CODE_SIGNING_ALLOWED=NO
) 2>&1 | tee "$LOG_FILE"

xcrun xcresulttool export attachments \
    --path "$RESULT_BUNDLE" \
    --output-path "$ATTACHMENTS_DIR"

for expected in "$REPORT_NAME.json" "$REPORT_NAME.md"; do
    extension="${expected##*.}"
    source_file="$(find "$ATTACHMENTS_DIR" -type f -name "*.$extension" ! -name manifest.json -print -quit)"
    if [[ -z "$source_file" ]]; then
        echo "Missing exported attachment: $expected" >&2
        echo "See $ATTACHMENTS_DIR/manifest.json" >&2
        exit 1
    fi
    cp "$source_file" "$OUTPUT_DIR/$expected"
done

echo "Reports generated:"
echo "  $OUTPUT_DIR/$REPORT_NAME.md"
echo "  $OUTPUT_DIR/$REPORT_NAME.json"
