#!/bin/bash
set -e

REPO_ROOT="$(cd "$(dirname "$0")" && pwd)"

# ── 1. Build mbt and install it to $GOPATH/bin ────────────────────────────────
echo ""
echo "=== Building mbt ==="
cd "$REPO_ROOT"
go build -o "$(go env GOPATH)/bin/mbt" .
echo "mbt built: $(mbt --version)"

# ── 2. Local integration tests (no CF needed) ─────────────────────────────────
echo ""
echo "=== Running local integration tests ==="
cd "$REPO_ROOT/integration"
go test -tags=integration -v --ginkgo.skip="Deploy basic mta archive"
cd "$REPO_ROOT"

# ── 3. CF deploy integration test ─────────────────────────────────────────────
echo ""
echo "=== CF deploy integration test ==="

# Check cf cli is installed
if ! command -v cf &>/dev/null; then
  echo "ERROR: cf CLI not found. Install it from https://docs.cloudfoundry.org/cf-cli/install-go-cli.html"
  exit 1
fi

# Check multiapps plugin is installed
if ! cf plugins | grep -q "multiapps"; then
  echo "multiapps plugin not found, installing..."
  cf install-plugin multiapps -f
fi

# Verify already logged in
if ! cf target &>/dev/null; then
  echo "ERROR: not logged in to CF. Please run 'cf login' before invoking this script."
  exit 1
fi

# Read current org from cf target
ORG=$(cf target | awk '/org:/{print $2}')
echo "Using org: $ORG"

# Create isolated space for this test run
TEST_SPACE="mbt-local-$$"
echo "Creating isolated test space: $TEST_SPACE"
cf create-space "$TEST_SPACE" -o "$ORG"
cf target -o "$ORG" -s "$TEST_SPACE"

# Cleanup always runs even on failure
cleanup() {
  echo ""
  echo "=== Cleaning up test space: $TEST_SPACE ==="
  cf delete-space "$TEST_SPACE" -o "$ORG" -f
}
trap cleanup EXIT

# Build the mtar that the deploy test expects directly (not via go test, to avoid AfterSuite cleanup)
echo ""
echo "=== Building mtar for deploy test ==="
cd "$REPO_ROOT/integration/testdata/mta_demo"
mbt build -p=cf
cd "$REPO_ROOT"

echo ""
echo "=== Running CF deploy integration tests ==="
cd "$REPO_ROOT/integration"
SPACE="$TEST_SPACE" go test -tags=integration -v --ginkgo.focus="Deploy basic mta archive"
cd "$REPO_ROOT"

echo ""
echo "=== All tests passed ==="
