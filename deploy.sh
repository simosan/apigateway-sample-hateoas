#!/bin/bash

set -e

# Color output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Load environment variables from .env
source .env

echo -e "${YELLOW}SuperReceipt Infrastructure Deployment${NC}"
echo "Profile: $AWS_PROFILE"
echo "Region: $AWS_REGION"
echo ""

# Step 1: Create code zip file
echo -e "${YELLOW}[Step 1] Preparing Lambda code...${NC}"
if [ ! -f "get_request_url.py" ] || [ ! -f "get_superreciept.py" ] || [ ! -f "get_file.py" ]; then
    echo -e "${RED}Error: get_request_url.py, get_superreciept.py, or get_file.py not found!${NC}"
    exit 1
fi

# Remove old zip if exists
rm -f superreceipt-code.zip

# Create new zip with latest code
zip -q superreceipt-code.zip get_request_url.py get_superreciept.py get_file.py
echo -e "${GREEN}✓ Code packaged${NC}"

# Step 2: Upload code to S3
echo -e "${YELLOW}[Step 2] Uploading code to S3...${NC}"
aws s3 cp superreceipt-code.zip "s3://$BUCKET_NAME/$CODE_KEY" \
    --profile "$AWS_PROFILE" \
    --region "$AWS_REGION"
echo -e "${GREEN}✓ Code uploaded to s3://$BUCKET_NAME/$CODE_KEY${NC}"

# Step 3: Deploy Lambda Stack with SAM
echo -e "${YELLOW}[Step 3] Deploying Lambda functions with SAM...${NC}"

sam deploy \
    --template-file "$LAMBDA_TEMPLATE_FILE" \
    --stack-name "$LAMBDA_STACK_NAME" \
    --region "$AWS_REGION" \
    --profile "$AWS_PROFILE" \
    --parameter-overrides \
        VpcId=$VPCID \
        SubnetIds="$SUBNETIDS" \
        SecurityGroupId=$LAMBDA_SG_ID \
        S3BucketName=$BUCKET_NAME \
        S3ParameterKey=$S3_PARAMETER_KEY \
        S3KeyPath=$KEY_PATH \
        PgDatabase=$PGDATABASE \
        PgUser=$PGUSER \
        PgPassword=$PGPASSWORD \
        PgHost=$PGHOST \
        CodeS3Bucket=$BUCKET_NAME \
        CodeS3Key=$CODE_KEY \
        LambdaRuntime=$LAMBDA_RUNTIME \
        LambdaArchitectures=$LAMBDA_ARCHITECTURES \
        LambdaLayerArn=$LAMBDA_LAYER_ARN \
        CreateS3VpcEndpoint=false \
        CreateDynamoDBVpcEndpoint=false \
        PgDatabase=$PGDATABASE \
        PgUser=$PGUSER \
        PgPassword=$PGPASSWORD \
        PgHost=$PGHOST \
        PgPort=$PGPORT \
        PgSchema=$PGSCHEMA \
        PgTable=$PGTABLE \
        DynamoDBTmpTable=$DYNAMODB_TMP_TABLE \
    --capabilities CAPABILITY_IAM \
    --no-confirm-changeset || true

echo -e "${GREEN}✓ Lambda stack deployed (or already up to date)${NC}"

# Step 3.5: Update Lambda function code directly to ensure changes are picked up
echo -e "${YELLOW}[Step 3.5] Updating Lambda function code...${NC}"

echo "Updating get_request_url function..."
aws lambda update-function-code \
    --function-name get_request_url \
    --s3-bucket "$BUCKET_NAME" \
    --s3-key "$CODE_KEY" \
    --profile "$AWS_PROFILE" \
    --region "$AWS_REGION" \
    --query 'FunctionArn' \
    --output text > /dev/null

sleep 1

echo "Updating get_superreciept function..."
aws lambda update-function-code \
    --function-name get_superreciept \
    --s3-bucket "$BUCKET_NAME" \
    --s3-key "$CODE_KEY" \
    --profile "$AWS_PROFILE" \
    --region "$AWS_REGION" \
    --query 'FunctionArn' \
    --output text > /dev/null

sleep 1

echo "Updating get_file function..."
aws lambda update-function-code \
    --function-name get_file \
    --s3-bucket "$BUCKET_NAME" \
    --s3-key "$CODE_KEY" \
    --profile "$AWS_PROFILE" \
    --region "$AWS_REGION" \
    --query 'FunctionArn' \
    --output text > /dev/null

echo -e "${GREEN}✓ Lambda functions updated with latest code${NC}"

# Step 4: Deploy API Gateway Stack
echo -e "${YELLOW}[Step 4] Deploying API Gateway and StepFunctions...${NC}"

# Check if stack exists
STACK_EXISTS=$(aws cloudformation describe-stacks \
    --stack-name "$API_STACK_NAME" \
    --region "$AWS_REGION" \
    --profile "$AWS_PROFILE" \
    --query 'Stacks[0].StackName' \
    --output text 2>/dev/null || echo "")

if [ -z "$STACK_EXISTS" ]; then
    # Stack doesn't exist, create it
    aws cloudformation create-stack \
        --stack-name "$API_STACK_NAME" \
        --template-body file://$API_TEMPLATE_FILE \
        --region "$AWS_REGION" \
        --profile "$AWS_PROFILE" \
        --parameters \
            ParameterKey=VpcId,ParameterValue=$VPCID \
            ParameterKey=SubnetIds,ParameterValue=\"$SUBNETIDS\" \
            ParameterKey=ClientSecurityGroupId,ParameterValue=$CLIENT_VPN_SG_ID \
            ParameterKey=LambdaStackName,ParameterValue=$LAMBDA_STACK_NAME \
            ParameterKey=CreateStepFunctions,ParameterValue=$CREATESF \
            ParameterKey=CreateExecuteApiVpcEndpoint,ParameterValue=$CREATEEXECLUTEAPIVPCE \
            ParameterKey=ExistingVpcEndpointId,ParameterValue=${EXISTING_EXECUTE_API_VPCE_ID:-} \
            ParameterKey=ApiName,ParameterValue=$APPNAME \
            ParameterKey=StageName,ParameterValue=$STAGE \
        --capabilities CAPABILITY_NAMED_IAM

    echo "Waiting for stack creation to complete..."
    aws cloudformation wait stack-create-complete \
        --stack-name "$API_STACK_NAME" \
        --region "$AWS_REGION" \
        --profile "$AWS_PROFILE"
else
    # Stack exists, update it
    UPDATE_OUTPUT=$(aws cloudformation update-stack \
        --stack-name "$API_STACK_NAME" \
        --template-body file://$API_TEMPLATE_FILE \
        --region "$AWS_REGION" \
        --profile "$AWS_PROFILE" \
        --parameters \
            ParameterKey=VpcId,ParameterValue=$VPCID \
            ParameterKey=SubnetIds,ParameterValue=\"$SUBNETIDS\" \
            ParameterKey=ClientSecurityGroupId,ParameterValue=$CLIENT_VPN_SG_ID \
            ParameterKey=LambdaStackName,ParameterValue=$LAMBDA_STACK_NAME \
            ParameterKey=CreateStepFunctions,ParameterValue=$CREATESF \
            ParameterKey=CreateExecuteApiVpcEndpoint,ParameterValue=false \
            ParameterKey=ExistingVpcEndpointId,ParameterValue=${EXISTING_EXECUTE_API_VPCE_ID:-} \
            ParameterKey=ApiName,ParameterValue=$APPNAME \
            ParameterKey=StageName,ParameterValue=$STAGE \
        --capabilities CAPABILITY_NAMED_IAM 2>&1 || true)

    if echo "$UPDATE_OUTPUT" | grep -q "No updates are to be performed"; then
        echo "No updates to be performed"
    else
        echo "Waiting for stack update to complete..."
        aws cloudformation wait stack-update-complete \
            --stack-name "$API_STACK_NAME" \
            --region "$AWS_REGION" \
            --profile "$AWS_PROFILE"
    fi
fi

echo -e "${GREEN}✓ API Gateway stack deployed${NC}"

# Step 5: Get API Gateway URL
echo -e "${YELLOW}[Step 5] Retrieving API Gateway endpoint...${NC}"

APIID=$(aws cloudformation describe-stacks \
    --stack-name "$API_STACK_NAME" \
    --query "Stacks[0].Outputs[?OutputKey=='ApiId'].OutputValue" \
    --output text \
    --profile "$AWS_PROFILE" \
    --region "$AWS_REGION")

echo -e "${GREEN}✓ API Gateway deployed${NC}"
echo ""
echo -e "${GREEN}=== Deployment Complete ===${NC}"
echo ""
echo "API Endpoints:"
echo "  - POST   https://$APIID.execute-api.$AWS_REGION.amazonaws.com/$STAGE/$APPNAME"
echo "  - POST   https://$APIID.execute-api.$AWS_REGION.amazonaws.com/$STAGE/$APPNAME/superreceiptlog"
echo "  - GET    https://$APIID.execute-api.$AWS_REGION.amazonaws.com/$STAGE/$APPNAME/superreceiptlog/status"
echo ""
echo "Stack Names:"
echo "  - Lambda: $LAMBDA_STACK_NAME"
echo "  - API:    $API_STACK_NAME"
echo ""

# Step6: s3Parameterのアップロード
export APIID=$APIID
echo -e "${YELLOW}[Step 6] Uploading S3 parameter file...${NC}"
(cd ./s3_parameter && ./upload_parameter_to_s3.sh)
if [ $? -ne 0 ]; then
    echo -e "${RED}Error: Failed to upload S3 parameter file${NC}"
    exit 1
fi
echo -e "${GREEN}✓ S3 parameter file uploaded${NC}"

# Cleanup
rm -f ./superreceipt-code.zip
