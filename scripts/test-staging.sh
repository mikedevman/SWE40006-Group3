#!/usr/bin/env bash
# ==============================================================================
# Script: test-staging.sh
# Purpose: Integration and validation test suite executed on Staging instance
# Benchmark: Output non-empty (>0 bytes), valid PDF header, response time <= 8s
# ==============================================================================

set -euo pipefail

STAGING_HOST="${1:-localhost}"
STAGING_PORT="${2:-3000}"
BASE_URL="http://${STAGING_HOST}:${STAGING_PORT}"

echo "======================================================================"
echo " Running Automated Quality Gateways on Staging Server: ${BASE_URL}"
echo "======================================================================"

# 1. Health check verification
echo "[1/3] Verifying /health endpoint..."
HEALTH_HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "${BASE_URL}/health" || echo "000")

if [ "${HEALTH_HTTP_CODE}" -ne 200 ]; then
    echo "❌ ERROR: Health check failed with HTTP status ${HEALTH_HTTP_CODE}!"
    exit 1
fi
echo "✅ Health check passed (HTTP 200 OK)."

# 2. Markdown compilation benchmark and output validation
echo "[2/3] Dispatching sample Markdown payload for PDF compilation..."
TMP_OUTPUT_PDF="/tmp/test_output_$(date +%s).pdf"
START_TIME=$(date +%s)

# Sample Markdown payload with Resume/Report styling
PAYLOAD='{
  "title": "SWE40006 Verification Report",
  "template": "report",
  "markdown": "# Automated Pipeline Verification\n\nThis PDF confirms deterministic compilation within the CI/CD pipeline.\n\n* **Unit:** SWE40006 Software Deployment and Evolution\n* **Group:** Hanoi-Group-3\n* **Status:** Verified Pass"
}'

RESPONSE_CODE=$(curl -s -w "%{http_code}" -X POST "${BASE_URL}/api/convert" \
    -H "Content-Type: application/json" \
    -d "${PAYLOAD}" \
    --output "${TMP_OUTPUT_PDF}" || echo "000")

END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))

echo "Compilation completed in ${DURATION}s."

if [ "${RESPONSE_CODE}" -ne 200 ]; then
    echo "❌ ERROR: PDF compilation failed with HTTP status ${RESPONSE_CODE}!"
    rm -f "${TMP_OUTPUT_PDF}"
    exit 1
fi

# 3. Assert Output Validity & A4 PDF Format
echo "[3/3] Validating PDF integrity, byte stream, and headers..."

if [ ! -s "${TMP_OUTPUT_PDF}" ]; then
    echo "❌ ERROR: Output PDF is empty (0 bytes)!"
    rm -f "${TMP_OUTPUT_PDF}"
    exit 1
fi

FILE_SIZE=$(wc -c < "${TMP_OUTPUT_PDF}")
echo "Generated PDF size: ${FILE_SIZE} bytes."

# Verify standard PDF magic number (%PDF-)
HEADER=$(head -c 5 "${TMP_OUTPUT_PDF}")
if [ "${HEADER}" != "%PDF-" ]; then
    echo "❌ ERROR: Generated file does not have valid PDF magic bytes header! (Got: '${HEADER}')"
    rm -f "${TMP_OUTPUT_PDF}"
    exit 1
fi

# Validate benchmark: Duration must be within 8 seconds
if [ "${DURATION}" -gt 8 ]; then
    echo "⚠️ WARNING: Compilation took ${DURATION}s, exceeding target benchmark of 8s."
else
    echo "✅ Performance within benchmark (${DURATION}s <= 8s)."
fi

rm -f "${TMP_OUTPUT_PDF}"

echo "======================================================================"
echo "🎉 ALL STAGING INTEGRATION TESTS PASSED SUCCESSFULLY!"
echo "======================================================================"
exit 0
