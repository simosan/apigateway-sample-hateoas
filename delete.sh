#!/bin/bash

set -e

# Color output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

source .env

echo -e "${YELLOW}SuperReceipt Infrastructure Deletion${NC}"
echo "Profile: $AWS_PROFILE"
echo "Region: $AWS_REGION"
echo ""

# Delete RDS Database
echo -e "${YELLOW}[Step 1] Deleting RDS Database...${NC}"
./rds/delmkRDSInstance.sh "$INSTANCENAME" &

# Delete CloudFormation Stack
echo -e "${YELLOW}[Step 2] Deleting APIGateway CloudFormation Stack...${NC}"
aws cloudformation delete-stack \
    --stack-name "$API_STACK_NAME" \
    --profile "$AWS_PROFILE" \
    --region "$AWS_REGION"
echo -e "${GREEN}✓ APIGateway CloudFormation Stack deletion initiated${NC}"

echo "Waiting for APIGateway stack deletion to complete..."
aws cloudformation wait stack-delete-complete \
    --stack-name "$API_STACK_NAME" \
    --profile "$AWS_PROFILE" \
    --region "$AWS_REGION"
echo -e "${GREEN}✓ APIGateway CloudFormation Stack deleted${NC}"

echo -e "${YELLOW}[Step 3] Deleting Lambda CloudFormation Stack...${NC}"
aws cloudformation delete-stack \
    --stack-name "$LAMBDA_STACK_NAME" \
    --profile "$AWS_PROFILE" \
    --region "$AWS_REGION"
echo -e "${GREEN}✓ Lambda CloudFormation Stack deletion initiated${NC}"

echo "Waiting for Lambda stack deletion to complete..."
aws cloudformation wait stack-delete-complete \
    --stack-name "$LAMBDA_STACK_NAME" \
    --profile "$AWS_PROFILE" \
    --region "$AWS_REGION"
echo -e "${GREEN}✓ Lambda CloudFormation Stack deleted${NC}"


