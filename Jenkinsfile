pipeline {
    agent any

    environment {
        AWS_REGION         = 'ap-southeast-2'            // Your AWS region (Sydney)
        SSH_KEY_CRED_ID    = 'ec2-ssh-key'               // Stored in Jenkins Credentials
        PROJECT_NAME       = 'cloud-markdown-converter'

        // Server IPs and Target Group ARNs from your AWS Console
        STAGING_IP         = credentials('staging-ip')
        PROD_IP            = credentials('prod-ip')
        ALB_LISTENER_ARN   = credentials('alb-listener-arn')
        TG_BLUE_ARN        = credentials('tg-blue-arn')
        TG_GREEN_ARN       = credentials('tg-green-arn')
    }

    options {
        timeout(time: 15, unit: 'MINUTES')
        disableConcurrentBuilds()
    }

    stages {
        stage('Checkout & Tagging') {
            steps {
                script {
                    SHORT_COMMIT = sh(script: 'git rev-parse --short HEAD', returnStdout: true).trim()
                    ACCOUNT_ID   = sh(script: 'aws sts get-caller-identity --query Account --output text', returnStdout: true).trim()
                    ECR_REGISTRY = "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
                    IMAGE_TAG    = "${ECR_REGISTRY}/${PROJECT_NAME}:${SHORT_COMMIT}"
                    IMAGE_LATEST = "${ECR_REGISTRY}/${PROJECT_NAME}:latest"
                    echo "Release Image: ${IMAGE_TAG}"
                }
            }
        }

        stage('Quality Gateways: Unit Tests') {
            steps {
                echo "Executing unit tests in CloudMarkDownConverter/backend..."
                sh '''
                    cd CloudMarkDownConverter/backend
                    npm test
                '''
            }
        }

        stage('Docker Build (Layer Cached)') {
            steps {
                echo "Building Docker container with layer caching..."
                sh """
                    aws ecr get-login-password --region ${AWS_REGION} | docker login --username AWS --password-stdin ${ECR_REGISTRY} || true
                    docker pull ${IMAGE_LATEST} || true
                    docker build --cache-from ${IMAGE_LATEST} -t ${IMAGE_TAG} -t ${IMAGE_LATEST} .
                """
            }
        }

        stage('Push to Amazon ECR') {
            steps {
                echo "Publishing container image to ECR..."
                sh """
                    aws ecr get-login-password --region ${AWS_REGION} | docker login --username AWS --password-stdin ${ECR_REGISTRY}
                    docker push ${IMAGE_TAG}
                    docker push ${IMAGE_LATEST}
                """
            }
        }

        stage('Deploy & Verify on Staging') {
            steps {
                echo "Deploying to Staging EC2 host on port 3000..."
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_KEY_CRED_ID, keyFileVariable: 'SSH_KEY')]) {
                    sh """
                        chmod +x scripts/*.sh
                        ./scripts/deploy-staging.sh "${STAGING_IP}" "${IMAGE_TAG}" "${SSH_KEY}" "${AWS_REGION}" "3000"
                    """
                }
            }
        }

        stage('Blue-Green Deploy to Production') {
            steps {
                echo "Performing Zero-Downtime Blue-Green rollout on markflow-prod..."
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_KEY_CRED_ID, keyFileVariable: 'SSH_KEY')]) {
                    sh """
                        chmod +x scripts/*.sh
                        ./scripts/deploy-blue-green.sh \
                            "${IMAGE_TAG}" \
                            "${ALB_LISTENER_ARN}" \
                            "${TG_BLUE_ARN}" \
                            "${TG_GREEN_ARN}" \
                            "${PROD_IP}" \
                            "${SSH_KEY}" \
                            "${AWS_REGION}"
                    """
                }
            }
        }
    }

    post {
        always {
            sh "docker image prune -f || true"
        }
    }
}