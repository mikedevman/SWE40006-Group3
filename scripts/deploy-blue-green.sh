#!/usr/bin/env bash
# ==============================================================================
# Script: deploy-blue-green.sh (Single-Host Container Blue-Green on Ports 3001/3002)
# ==============================================================================
set -euo pipefail

IMAGE_URI="${1:?Error: Image URI required}"
ALB_OR_LISTENER_ARN="${2:?Error: ALB ARN or Listener ARN required}"
TG_BLUE_ARN="${3:?Error: Blue Target Group ARN required}"
TG_GREEN_ARN="${4:?Error: Green Target Group ARN required}"
PROD_IP="${5:?Error: Production Host IP required}"
SSH_KEY="${6:?Error: Path to SSH private key required}"
AWS_REGION="${7:-ap-southeast-2}"

SSH_OPTS="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i ${SSH_KEY}"

echo "======================================================================"
echo " 🚀 INITIATING ZERO-DOWNTIME BLUE-GREEN CONTAINER DEPLOYMENT"
echo " Production Host: ${PROD_IP}"
echo " Image: ${IMAGE_URI}"
echo "======================================================================"

# 1. Resolve Listener ARN if Load Balancer ARN was provided
if [[ "${ALB_OR_LISTENER_ARN}" == *":loadbalancer/"* ]]; then
    echo "Resolving Listener ARN from Load Balancer..."
    LISTENER_ARN=$(aws elbv2 describe-listeners \
        --region "${AWS_REGION}" \
        --load-balancer-arn "${ALB_OR_LISTENER_ARN}" \
        --query 'Listeners[0].ListenerArn' \
        --output text)
    echo "Resolved Listener ARN: ${LISTENER_ARN}"
else
    LISTENER_ARN="${ALB_OR_LISTENER_ARN}"
fi

# 2. Determine currently active target group on the ALB
echo "Querying ALB routing status..."
CURRENT_TG_ARN=$(aws elbv2 describe-listeners \
    --region "${AWS_REGION}" \
    --listener-arns "${LISTENER_ARN}" \
    --query 'Listeners[0].DefaultActions[0].TargetGroupArn' \
    --output text)

if [ "${CURRENT_TG_ARN}" == "${TG_BLUE_ARN}" ]; then
    ACTIVE_COLOR="BLUE"
    ACTIVE_PORT="3001"
    TARGET_COLOR="GREEN"
    TARGET_PORT="3002"
    TARGET_TG_ARN="${TG_GREEN_ARN}"
    CONTAINER_NAME="md-converter-green"
else
    ACTIVE_COLOR="GREEN"
    ACTIVE_PORT="3002"
    TARGET_COLOR="BLUE"
    TARGET_PORT="3001"
    TARGET_TG_ARN="${TG_BLUE_ARN}"
    CONTAINER_NAME="md-converter-blue"
fi

echo "Currently Active on ALB: ${ACTIVE_COLOR} (Port ${ACTIVE_PORT})"
echo "Deploying update to Standby: ${TARGET_COLOR} (Port ${TARGET_PORT})"

# 3. Deploy update to the standby container on markflow-prod
echo "Connecting to markflow-prod (${PROD_IP}) to launch ${CONTAINER_NAME}..."
ssh ${SSH_OPTS} "ubuntu@${PROD_IP}" "
    set -e
    echo 'Logging into Amazon ECR on production host...'
    aws ecr get-login-password --region ${AWS_REGION} | docker login --username AWS --password-stdin $(echo ${IMAGE_URI} | cut -d'/' -f1)
    
    echo 'Pulling updated image: ${IMAGE_URI}...'
    docker pull ${IMAGE_URI}
    
    echo 'Replacing standby container ${CONTAINER_NAME} on port ${TARGET_PORT}...'
    docker stop ${CONTAINER_NAME} 2>/dev/null || true
    docker rm ${CONTAINER_NAME} 2>/dev/null || true
    
    docker run -d \
        --name ${CONTAINER_NAME} \
        --restart unless-stopped \
        -p ${TARGET_PORT}:3000 \
        -e PORT=3000 \
        -e NODE_ENV=production \
        -e ENVIRONMENT_COLOR=${TARGET_COLOR} \
        ${IMAGE_URI}
        
    echo 'Container started. Warming up...'
    sleep 5
"

# 4. Direct local health check on standby port
echo "Verifying ${TARGET_COLOR} container responds on port ${TARGET_PORT}..."
HEALTHY=false
for i in {1..12}; do
    HTTP_CODE=$(ssh ${SSH_OPTS} "ubuntu@${PROD_IP}" "curl -s -o /dev/null -w '%{http_code}' http://localhost:${TARGET_PORT}/health || echo '000'")
    if [ "${HTTP_CODE}" == "200" ]; then
        echo "✅ ${TARGET_COLOR} container passed local health check (HTTP 200)."
        HEALTHY=true
        break
    fi
    echo "Attempt ${i}/12: status ${HTTP_CODE}. Waiting 3s..."
    sleep 3
done

if [ "${HEALTHY}" != "true" ]; then
    echo "❌ FATAL: Standby container failed health check! Aborting cutover. Live traffic remains on ${ACTIVE_COLOR}."
    exit 1
fi

# 5. ALB Target Group Health Check Polling
echo "Waiting for AWS ALB to mark ${TARGET_COLOR} Target Group healthy..."
ALB_HEALTHY=false
for i in {1..15}; do
    STATE=$(aws elbv2 describe-target-health \
        --region "${AWS_REGION}" \
        --target-group-arn "${TARGET_TG_ARN}" \
        --query 'TargetHealthDescriptions[0].TargetHealth.State' \
        --output text 2>/dev/null || echo "initial")
    echo "ALB Target state: ${STATE} (poll ${i}/15)"
    if [ "${STATE}" == "healthy" ]; then
        ALB_HEALTHY=true
        break
    fi
    sleep 4
done

if [ "${ALB_HEALTHY}" != "true" ]; then
    echo "❌ FATAL: ALB Target Group did not turn healthy. Aborting traffic cutover."
    exit 1
fi

# 6. Zero-downtime ALB Traffic Cutover
echo "======================================================================"
echo "⚡ SWAPPING ALB TRAFFIC: ${ACTIVE_COLOR} (Port ${ACTIVE_PORT}) ➔ ${TARGET_COLOR} (Port ${TARGET_PORT})"
echo "======================================================================"

aws elbv2 modify-listener \
    --region "${AWS_REGION}" \
    --listener-arn "${LISTENER_ARN}" \
    --default-actions Type=forward,TargetGroupArn="${TARGET_TG_ARN}" > /dev/null

echo "✅ ALB listener modified. Live traffic now routes to ${TARGET_COLOR} (Port ${TARGET_PORT}) with 0 downtime!"
echo "======================================================================"
echo "🎉 ZERO-DOWNTIME BLUE-GREEN DEPLOYMENT COMPLETED SUCCESSFULLY!"
echo "======================================================================"
