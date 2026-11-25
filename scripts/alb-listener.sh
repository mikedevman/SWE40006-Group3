#!/usr/bin/env bash
# ==============================================================================
# Script: alb-listener.sh
# Purpose: Listen in real time for ALB Target Group switches and health changes
# ==============================================================================

set -euo pipefail

ALB_ARN="${1:-arn:aws:elasticloadbalancing:ap-southeast-2:410244642609:loadbalancer/app/markflow-prod-alb/ab98cca300dff538}"
TG_BLUE_ARN="${2:-arn:aws:elasticloadbalancing:ap-southeast-2:410244642609:targetgroup/markflow-prod-tg-blue/1fa4ed63c4763efc}"
TG_GREEN_ARN="${3:-arn:aws:elasticloadbalancing:ap-southeast-2:410244642609:targetgroup/markflow-prod-tg-green/5cf82c4304d376ad}"
AWS_REGION="${4:-ap-southeast-2}"
INTERVAL="${5:-2}"

trap 'echo ""; echo "Listener stopped."; exit 0' INT TERM

LISTENER_ARN=$(aws elbv2 describe-listeners \
    --region "${AWS_REGION}" \
    --load-balancer-arn "${ALB_ARN}" \
    --query 'Listeners[0].ListenerArn' \
    --output text)

get_status() {
    local active_tg blue_weight green_weight active_label blue_health green_health

    active_tg=$(aws elbv2 describe-listeners \
        --region "${AWS_REGION}" \
        --listener-arns "${LISTENER_ARN}" \
        --query 'Listeners[0].DefaultActions[0].ForwardConfig.TargetGroups[?Weight>`0`].TargetGroupArn | [0]' \
        --output text)

    if [ -z "${active_tg}" ] || [ "${active_tg}" == "None" ]; then
        active_tg=$(aws elbv2 describe-listeners \
            --region "${AWS_REGION}" \
            --listener-arns "${LISTENER_ARN}" \
            --query 'Listeners[0].DefaultActions[0].TargetGroupArn' \
            --output text)
    fi

    blue_weight=$(aws elbv2 describe-listeners \
        --region "${AWS_REGION}" \
        --listener-arns "${LISTENER_ARN}" \
        --query "Listeners[0].DefaultActions[0].ForwardConfig.TargetGroups[?TargetGroupArn=='${TG_BLUE_ARN}'].Weight | [0]" \
        --output text 2>/dev/null || echo "?")
    green_weight=$(aws elbv2 describe-listeners \
        --region "${AWS_REGION}" \
        --listener-arns "${LISTENER_ARN}" \
        --query "Listeners[0].DefaultActions[0].ForwardConfig.TargetGroups[?TargetGroupArn=='${TG_GREEN_ARN}'].Weight | [0]" \
        --output text 2>/dev/null || echo "?")

    if [ "${blue_weight}" == "None" ] || [ "${blue_weight}" == "?" ]; then
        if [ "${active_tg}" == "${TG_BLUE_ARN}" ]; then blue_weight="100"; else blue_weight="0"; fi
    fi
    if [ "${green_weight}" == "None" ] || [ "${green_weight}" == "?" ]; then
        if [ "${active_tg}" == "${TG_GREEN_ARN}" ]; then green_weight="100"; else green_weight="0"; fi
    fi

    if [ "${active_tg}" == "${TG_BLUE_ARN}" ]; then
        active_label="BLUE (3001)"
    elif [ "${active_tg}" == "${TG_GREEN_ARN}" ]; then
        active_label="GREEN (3002)"
    else
        active_label="UNKNOWN"
    fi

    blue_health=$(aws elbv2 describe-target-health \
        --region "${AWS_REGION}" \
        --target-group-arn "${TG_BLUE_ARN}" \
        --query 'TargetHealthDescriptions[0].TargetHealth.State' \
        --output text 2>/dev/null || echo "unknown")

    green_health=$(aws elbv2 describe-target-health \
        --region "${AWS_REGION}" \
        --target-group-arn "${TG_GREEN_ARN}" \
        --query 'TargetHealthDescriptions[0].TargetHealth.State' \
        --output text 2>/dev/null || echo "unknown")

    echo "Active: ${active_label} | BLUE: ${blue_weight}% (${blue_health}) | GREEN: ${green_weight}% (${green_health})"
}

echo "======================================================================"
echo " ALB REAL-TIME LISTENER (Region: ${AWS_REGION}, Poll: ${INTERVAL}s)"
echo " Press Ctrl+C to stop"
echo "======================================================================"

PREV_STATE=""
while true; do
    CURR_STATE=$(get_status)
    NOW=$(date '+%H:%M:%S')
    if [ "${CURR_STATE}" != "${PREV_STATE}" ]; then
        if [ -n "${PREV_STATE}" ]; then
            echo "[${NOW}] >>> CHANGE DETECTED: ${CURR_STATE}"
        else
            echo "[${NOW}] ${CURR_STATE}"
        fi
        PREV_STATE="${CURR_STATE}"
    fi
    sleep "${INTERVAL}"
done
