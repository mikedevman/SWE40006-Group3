#!/usr/bin/env bash
# ==============================================================================
# Script: check-alb.sh
# Purpose: Inspect active ALB Target Group weights and Blue/Green target health
# ==============================================================================

set -euo pipefail

ALB_ARN="${1:-arn:aws:elasticloadbalancing:ap-southeast-2:410244642609:loadbalancer/app/markflow-prod-alb/ab98cca300dff538}"
TG_BLUE_ARN="${2:-arn:aws:elasticloadbalancing:ap-southeast-2:410244642609:targetgroup/markflow-prod-tg-blue/1fa4ed63c4763efc}"
TG_GREEN_ARN="${3:-arn:aws:elasticloadbalancing:ap-southeast-2:410244642609:targetgroup/markflow-prod-tg-green/5cf82c4304d376ad}"
AWS_REGION="${4:-ap-southeast-2}"

LISTENER_ARN=$(aws elbv2 describe-listeners \
    --region "${AWS_REGION}" \
    --load-balancer-arn "${ALB_ARN}" \
    --query 'Listeners[0].ListenerArn' \
    --output text)

ACTIVE_TG=$(aws elbv2 describe-listeners \
    --region "${AWS_REGION}" \
    --listener-arns "${LISTENER_ARN}" \
    --query 'Listeners[0].DefaultActions[0].ForwardConfig.TargetGroups[?Weight>`0`].TargetGroupArn | [0]' \
    --output text)

if [ -z "${ACTIVE_TG}" ] || [ "${ACTIVE_TG}" == "None" ]; then
    ACTIVE_TG=$(aws elbv2 describe-listeners \
        --region "${AWS_REGION}" \
        --listener-arns "${LISTENER_ARN}" \
        --query 'Listeners[0].DefaultActions[0].TargetGroupArn' \
        --output text)
fi

if [ "${ACTIVE_TG}" == "${TG_BLUE_ARN}" ]; then
    ACTIVE_LABEL="BLUE (Port 3001)"
elif [ "${ACTIVE_TG}" == "${TG_GREEN_ARN}" ]; then
    ACTIVE_LABEL="GREEN (Port 3002)"
else
    ACTIVE_LABEL="UNKNOWN (${ACTIVE_TG})"
fi

BLUE_HEALTH=$(aws elbv2 describe-target-health \
    --region "${AWS_REGION}" \
    --target-group-arn "${TG_BLUE_ARN}" \
    --query 'TargetHealthDescriptions[0].TargetHealth.State' \
    --output text 2>/dev/null || echo "unknown")

GREEN_HEALTH=$(aws elbv2 describe-target-health \
    --region "${AWS_REGION}" \
    --target-group-arn "${TG_GREEN_ARN}" \
    --query 'TargetHealthDescriptions[0].TargetHealth.State' \
    --output text 2>/dev/null || echo "unknown")

echo "======================================================================"
echo " ALB STATUS (Region: ${AWS_REGION})"
echo "======================================================================"
echo " Active Target Group : ${ACTIVE_LABEL}"
echo "----------------------------------------------------------------------"
echo " Listener Routing Weights:"
aws elbv2 describe-listeners \
    --region "${AWS_REGION}" \
    --listener-arns "${LISTENER_ARN}" \
    --query 'Listeners[0].DefaultActions[0].ForwardConfig.TargetGroups[*].[TargetGroupArn,Weight]' \
    --output table || true
echo " Target Health:"
echo "   - BLUE  (Port 3001) : ${BLUE_HEALTH}"
echo "   - GREEN (Port 3002) : ${GREEN_HEALTH}"
echo "======================================================================"
