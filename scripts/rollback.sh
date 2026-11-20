#!/usr/bin/env bash
# ==============================================================================
# Script: rollback.sh
# Purpose: Instant rollback by redirecting ALB traffic to the standby target group
# ==============================================================================

set -euo pipefail

LISTENER_ARN="${1:?Error: ALB Listener ARN required as argument 1}"
TG_BLUE_ARN="${2:?Error: Blue Target Group ARN required as argument 2}"
TG_GREEN_ARN="${3:?Error: Green Target Group ARN required as argument 3}"
AWS_REGION="${4:-ap-southeast-1}"

echo "======================================================================"
echo " ⚠️ INITIATING EMERGENCY ALB ROLLBACK"
echo "======================================================================"

CURRENT_TG_ARN=$(aws elbv2 describe-listeners \
    --region "${AWS_REGION}" \
    --listener-arns "${LISTENER_ARN}" \
    --query 'Listeners[0].DefaultActions[0].TargetGroupArn' \
    --output text)

if [ "${CURRENT_TG_ARN}" == "${TG_BLUE_ARN}" ]; then
    ROLLBACK_TG="${TG_GREEN_ARN}"
    TARGET_COLOR="GREEN"
else
    ROLLBACK_TG="${TG_BLUE_ARN}"
    TARGET_COLOR="BLUE"
fi

echo "Rolling back traffic to: ${TARGET_COLOR} (${ROLLBACK_TG})..."

aws elbv2 modify-listener \
    --region "${AWS_REGION}" \
    --listener-arn "${LISTENER_ARN}" \
    --default-actions Type=forward,TargetGroupArn="${ROLLBACK_TG}" > /dev/null

echo "✅ ROLLBACK COMPLETE! ALB now routing live traffic to ${TARGET_COLOR}."
