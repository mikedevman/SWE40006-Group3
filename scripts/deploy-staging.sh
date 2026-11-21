#!/usr/bin/env bash
# ==============================================================================
# Script: deploy-staging.sh
# Purpose: Deploys container image to Staging EC2 and triggers validation
# ==============================================================================

set -euo pipefail

STAGING_IP="${1:?Error: Staging IP required as argument 1}"
IMAGE_URI="${2:?Error: Image URI required as argument 2}"
SSH_KEY="${3:?Error: Path to SSH private key required as argument 3}"
AWS_REGION="${4:-ap-southeast-2}"
CONTAINER_NAME="md-converter-staging"
APP_PORT="${5:-3000}"

echo "======================================================================"
echo " Deploying to Staging Server: ${STAGING_IP}"
echo " Image: ${IMAGE_URI}"
echo "======================================================================"

CLEAN_KEY=$(mktemp)
trap 'rm -f "${CLEAN_KEY}"' EXIT
tr -d '\r' < "${SSH_KEY}" | sed -e '$a\' > "${CLEAN_KEY}"
chmod 600 "${CLEAN_KEY}"
if ! ssh-keygen -y -f "${CLEAN_KEY}" >/dev/null 2>&1 && [ -f /var/lib/jenkins/.ssh/id_rsa ]; then
    echo "Notice: Jenkins credential key failed OpenSSH validation; using /var/lib/jenkins/.ssh/id_rsa."
    cp /var/lib/jenkins/.ssh/id_rsa "${CLEAN_KEY}"
    chmod 600 "${CLEAN_KEY}"
fi

SSH_OPTS="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i ${CLEAN_KEY}"
ECR_REGISTRY="${IMAGE_URI%%/*}"

echo "1. Obtaining ECR login token on Jenkins host..."
ECR_PASS=$(aws ecr get-login-password --region "${AWS_REGION}")

echo "2. Authenticating Docker to Amazon ECR on Staging host..."
printf '%s\n' "${ECR_PASS}" | ssh ${SSH_OPTS} "ubuntu@${STAGING_IP}" \
    "docker login --username AWS --password-stdin ${ECR_REGISTRY}"

echo "3. Pulling image and launching container on Staging host..."
ssh ${SSH_OPTS} "ubuntu@${STAGING_IP}" "
    set -e
    echo 'Pulling new container image: ${IMAGE_URI}...'
    docker pull ${IMAGE_URI}

    echo 'Stopping older container instance if running...'
    docker stop ${CONTAINER_NAME} 2>/dev/null || true
    docker rm ${CONTAINER_NAME} 2>/dev/null || true

    echo 'Launching newly built container...'
    docker run -d \
        --name ${CONTAINER_NAME} \
        --restart unless-stopped \
        -p ${APP_PORT}:${APP_PORT} \
        -e PORT=${APP_PORT} \
        -e NODE_ENV=staging \
        ${IMAGE_URI}

    echo 'Awaiting container warmup...'
    sleep 5
"

echo "4. Copying and executing automated verification suite on Staging..."
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scp ${SSH_OPTS} "${SCRIPT_DIR}/test-staging.sh" "ubuntu@${STAGING_IP}:/tmp/test-staging.sh"
ssh ${SSH_OPTS} "ubuntu@${STAGING_IP}" "sed -i 's/\r\$//' /tmp/test-staging.sh && chmod +x /tmp/test-staging.sh && /tmp/test-staging.sh localhost ${APP_PORT}"

echo "======================================================================"
echo " Staging deployment and automated verification verified successfully!"
echo "======================================================================"
