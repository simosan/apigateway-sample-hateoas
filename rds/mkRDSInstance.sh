#!/bin/bash

set -euo pipefail

export AWS_PAGER=""

# スクリプトのディレクトリを取得
SCRIPT_DIR="/Users/sim/Documents/bin/cloud/aws/apigateway/GET_SUPERRECIPTLOG/rds"
DUMP_FILE="${SCRIPT_DIR}/work/super_receipt_log.dump"

# .envファイルを読み込む
if [ ! -f "${SCRIPT_DIR}/../.env" ]; then
    echo "Error: .env file not found in ${SCRIPT_DIR}/.."
    exit 1
fi

source "${SCRIPT_DIR}/../.env"

# 必要な環境変数のチェック
if [ -z "$AWS_PROFILE" ] || [ -z "$DBENGINE" ] || [ -z "$DBVERSION" ] || [ -z "$INSTANCENAME" ] || [ -z "$STORAGESIZE" ] || [ -z "$DBINSTANCETYPE" ] || [ -z "$PGPASSWORD" ] || [ -z "$PGUSER" ]; then
    echo "One or more required environment variables are not set."
    exit 1
fi

if ! command -v psql >/dev/null 2>&1; then
    echo "Error: psql is not installed or not in PATH."
    exit 1
fi

if [ ! -f "$DUMP_FILE" ]; then
    echo "Error: dump file not found at $DUMP_FILE"
    exit 1
fi

# PGDATABASEは未指定の場合、インスタンス名を利用
: "${PGDATABASE:=$INSTANCENAME}"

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

echo "Waiting for DB instance $INSTANCENAME to become available..."
aws rds wait db-instance-available \
    --profile $AWS_PROFILE \
    --db-instance-identifier $INSTANCENAME

PGHOST=$(aws rds describe-db-instances \
    --profile $AWS_PROFILE \
    --db-instance-identifier $INSTANCENAME \
    --query 'DBInstances[0].Endpoint.Address' \
    --output text)

PGPORT=$(aws rds describe-db-instances \
    --profile $AWS_PROFILE \
    --db-instance-identifier $INSTANCENAME \
    --query 'DBInstances[0].Endpoint.Port' \
    --output text)

if [ "$PGHOST" = "None" ] || [ -z "$PGHOST" ]; then
    echo "Error: could not retrieve endpoint address for $INSTANCENAME."
    exit 1
fi

echo "Instance available at ${PGHOST}:${PGPORT}. Starting import..."

PGHOST=$PGHOST PGPORT=$PGPORT PGDATABASE=$PGDATABASE PGUSER=$PGUSER PGPASSWORD=$PGPASSWORD \
psql -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" < "$DUMP_FILE"

echo "Import completed."
