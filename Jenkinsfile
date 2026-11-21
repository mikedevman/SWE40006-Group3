pipeline {
    agent any

    environment {
        AWS_REGION         = 'ap-southeast-2'
        SSH_KEY_CRED_ID    = 'markflow-jenkins-ssh-key'   // Matches your credential in Jenkins
        PROJECT_NAME       = 'cloud-markdown-converter'
        ACCOUNT_ID         = '410244642609'
        ECR_REGISTRY       = '410244642609.dkr.ecr.ap-southeast-2.amazonaws.com'

        // Direct AWS Infrastructure Parameters
        STAGING_IP         = '13.239.0.132'
        PROD_IP            = '54.252.2.139'
        ALB_ARN            = 'arn:aws:elasticloadbalancing:ap-southeast-2:410244642609:loadbalancer/app/markflow-prod-alb/ab98cca300dff538'
        TG_BLUE_ARN        = 'arn:aws:elasticloadbalancing:ap-southeast-2:410244642609:targetgroup/markflow-prod-tg-blue/1fa4ed63c4763efc'
        TG_GREEN_ARN       = 'arn:aws:elasticloadbalancing:ap-southeast-2:410244642609:targetgroup/markflow-prod-tg-green/5cf82c4304d376ad'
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
                    IMAGE_TAG    = "${ECR_REGISTRY}/${PROJECT_NAME}:${SHORT_COMMIT}"
                    IMAGE_LATEST = "${ECR_REGISTRY}/${PROJECT_NAME}:latest"
                    echo "====================================================="
                    echo "Commit: ${SHORT_COMMIT}"
                    echo "Target Image: ${IMAGE_TAG}"
                    echo "====================================================="
                }
            }
        }

        stage('Quality Gateways: Unit Tests') {
            steps {
                echo "Executing backend unit tests..."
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
                    docker image prune -f || true
                """
            }
        }

        stage('Deploy & Verify on Staging') {
            steps {
                echo "Deploying to Staging EC2 host (${STAGING_IP}) on port 3000..."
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
                echo "Performing Zero-Downtime Blue-Green rollout on markflow-prod (${PROD_IP})..."
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_KEY_CRED_ID, keyFileVariable: 'SSH_KEY')]) {
                    sh """
                        chmod +x scripts/*.sh
                        ./scripts/deploy-blue-green.sh \
                            "${IMAGE_TAG}" \
                            "${ALB_ARN}" \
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
            echo "Build process completed."
        }
    }
}
