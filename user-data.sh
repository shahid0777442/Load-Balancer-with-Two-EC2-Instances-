#!/bin/bash
# EC2 user data for the TechGear lab (Amazon Linux 2023).
# Set BACKEND_NAME to "Backend-1" on laptop-web-1 and "Backend-2" on laptop-web-2.
BACKEND_NAME="Backend-1"

# Retry until the package repository is reachable (private subnet needs outbound access)
until dnf install -y nginx; do sleep 15; done
systemctl enable --now nginx

# Instance metadata via IMDSv2
TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 21600")
IID=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/instance-id)
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/placement/availability-zone)

# Application page showing which backend served the request
cat > /usr/share/nginx/html/index.html <<HTML
<!DOCTYPE html>
<html>
<head><title>ALB Lab</title></head>
<body style="font-family:Arial;text-align:center;margin-top:80px">
  <h1>Hello from ${BACKEND_NAME}</h1>
  <p>Instance ID: ${IID}</p>
  <p>Availability Zone: ${AZ}</p>
</body>
</html>
HTML

# Health-check endpoint (target group path: /health, success code 200)
echo "ok" > /usr/share/nginx/html/health

# Identity endpoint used by the traffic-distribution tests
echo "${BACKEND_NAME} ${IID} ${AZ}" > /usr/share/nginx/html/whoami
