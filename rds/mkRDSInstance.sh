#!/bin/bash

export AWS_PAGER=""

# スクリプトのディレクトリを取得
SCRIPT_DIR="/Users/sim/Documents/bin/cloud/aws/apigateway/GET_SUPERRECIPTLOG/rds"
# .envファイルを読み込む
if [ ! -f "../.env" ]; then
    echo "Error: .env file not found in ${SCRIPT_DIR}/.."
    exit 1
fi

source "${SCRIPT_DIR}/../.env"

# 必要な環境変数のチェック
if [ -z "$AWS_PROFILE" ] || [ -z "$DBENGINE" ] || [ -z "$DBVERSION" ] || [ -z "$INSTANCENAME" ] || [ -z "$STORAGESIZE" ] || [ -z "$DBINSTANCETYPE" ] || [ -z "$PGPASSWORD" ] || [ -z "$PGUSER" ]; then
    echo "One or more required environment variables are not set."
    exit 1
fi

aws rds create-db-instance \
    --profile $AWS_PROFILE \
    --engine $DBENGINE \
    --engine-version $DBVERSION \
    --db-instance-identifier $INSTANCENAME \
    --db-name $INSTANCENAME \
    --allocated-storage $STORAGESIZE \
    --db-instance-class $DBINSTANCETYPE \
    --vpc-security-group-ids $RDSSG \
    --db-subnet-group $RDS_SUBNET_GROUP \
    --master-username $PGUSER \
    --master-user-password $PGPASSWORD \
    --storage-type gp2 \
    --no-multi-az \
    --backup-retention-period 3
