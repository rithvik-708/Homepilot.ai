# ==============================================================================
# Homepilot AWS Production Deployment Script
# Account: 518969405020 | Region: us-east-1
# ==============================================================================

param(
    [string]$AwsRegion = "us-east-1",
    [string]$AccountId = "518969405020",
    [string]$StackName = "homepilot-prod"
)

$ErrorActionPreference = "Stop"

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  HOMEPILOT - AWS FARGATE PRODUCTION DEPLOYMENT" -ForegroundColor Cyan
Write-Host "  Account: $AccountId | Region: $AwsRegion" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# Check AWS CLI
$awsPath = "C:\Program Files\Amazon\AWSCLIV2\aws.exe"
if (-not (Test-Path $awsPath)) {
    $awsPath = "aws"
}

# 1. Deploy CloudFormation Stack (VPC, ALB, RDS, ECR, IAM)
Write-Host "`n[1/5] Deploying CloudFormation Stack ($StackName)..." -ForegroundColor Yellow
& $awsPath cloudformation deploy `
    --stack-name $StackName `
    --template-file ./aws/cloudformation.yaml `
    --capabilities CAPABILITY_NAMED_IAM `
    --region $AwsRegion

if ($LASTEXITCODE -ne 0) {
    Write-Error "CloudFormation deployment failed."
    exit $LASTEXITCODE
}

# 2. Retrieve Stack Outputs
Write-Host "`n[2/5] Retrieving Infrastructure Outputs..." -ForegroundColor Yellow
$outputsJson = & $awsPath cloudformation describe-stacks `
    --stack-name $StackName `
    --region $AwsRegion `
    --query "Stacks[0].Outputs" `
    --output json | ConvertFrom-Json

$albUrl = ($outputsJson | Where-Object { $_.OutputKey -eq "ALBEndpoint" }).OutputValue
$mcpUrl = ($outputsJson | Where-Object { $_.OutputKey -eq "McpEndpoint" }).OutputValue
$dbHost = ($outputsJson | Where-Object { $_.OutputKey -eq "DatabaseEndpoint" }).OutputValue
$ecrMcp = ($outputsJson | Where-Object { $_.OutputKey -eq "ECRServerURI" }).OutputValue
$ecrWeb = ($outputsJson | Where-Object { $_.OutputKey -eq "ECRWebURI" }).OutputValue

Write-Host "  ALB Endpoint: $albUrl" -ForegroundColor Green
Write-Host "  MCP Endpoint: $mcpUrl" -ForegroundColor Green
Write-Host "  RDS Endpoint: $dbHost" -ForegroundColor Green

# 3. Authenticate Docker with Amazon ECR
Write-Host "`n[3/5] Authenticating Docker with Amazon ECR..." -ForegroundColor Yellow
$ecrPassword = & $awsPath ecr get-login-password --region $AwsRegion
$ecrRegistry = "$AccountId.dkr.ecr.$AwsRegion.amazonaws.com"
$ecrPassword | docker login --username AWS --password-stdin $ecrRegistry

# 4. Build and Push Docker Containers
Write-Host "`n[4/5] Building & Pushing Containers to Amazon ECR..." -ForegroundColor Yellow

# Build & Push MCP Server
Write-Host "  Building homepilot-mcp-server..." -ForegroundColor Gray
docker build -t "$ecrMcp`:latest" -f apps/mcp-server/Dockerfile .
docker push "$ecrMcp`:latest"

# Build & Push Web Dashboard
Write-Host "  Building homepilot-web..." -ForegroundColor Gray
docker build -t "$ecrWeb`:latest" -f apps/web/Dockerfile .
docker push "$ecrWeb`:latest"

Write-Host "  Both images pushed to ECR successfully." -ForegroundColor Green

# 5. Summary
Write-Host "`n==========================================================" -ForegroundColor Cyan
Write-Host "  DEPLOYMENT COMPLETE!" -ForegroundColor Green
Write-Host "  Web Dashboard: $albUrl" -ForegroundColor Green
Write-Host "  Alexa+ MCP URI: $mcpUrl" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Cyan
