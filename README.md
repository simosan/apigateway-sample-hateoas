# SuperReceipt API Infrastructure Deployment Guide

## 概要

このディレクトリには、SuperReceipt API インフラストラクチャをデプロイするための CloudFormation / SAM テンプレートが含まれています。

### コンポーネント

1. **Lambda 関数**（SAM テンプレート）
   - `get_request_url`: DynamoDB にリクエスト ID を登録、S3 パラメータ取得
   - `get_superreciept`: PostgreSQL からデータを取得し、CSV として S3 にアップロード（ヘッダー付き）
   - `get_file`: S3 からファイルを取得する

2. **API Gateway（Private REST API）**（CloudFormation テンプレート）
   - 4 つのエンドポイント：
     - `POST /superreceipt` - Lambda (get_request_url)
     - `POST /superreceipt/superreceiptlog` - StepFunctions StartExecution
     - `GET /superreceipt/superreceiptlog/status` - StepFunctions DescribeExecution
     - `GET /superreceipt/download/{reqid}` - Lambda (get_file)

3. **StepFunctions State Machine**（CloudFormation テンプレート内で自動生成）
   - Lambda (get_superreciept) を非同期で実行

4. **VPC Endpoints**
   - CloudWatch Logs（Interface）
   - S3（Gateway）
   - DynamoDB（Gateway）
   - execute-api（Interface、Private API アクセス用）

---

## 前提条件

### 必要な AWS リソース
- VPC と Private Subnets（別途作成要）
- Security Group（Lambda 用、execute-api VPC Endpoint 用）
- S3 バケット（Lambda コード・パラメータファイル・ダウンロードファイル用）
- DynamoDB テーブル（SUPERRECIPTLOG-TMPINFO）
- PostgreSQL RDS インスタンス（別途作成要）
- ClientVPN または同等の VPC アクセス方法

### ローカル環境
- AWS CLI v2 以上
- SAM CLI
- Python 3.13 以上
- jq（JSON パース用）
- bash 4.0 以上

---

## ファイル構成

```
.
├── sam-lambda-template.yaml              # SAM テンプレート（Lambda 関数）
├── cfn-restapi-template.yaml             # CloudFormation テンプレート（API Gateway + StepFunctions）
├── get_request_url.py                    # Lambda ハンドラー（リクエスト URL 取得）
├── get_superreciept.py                   # Lambda ハンドラー（データ取得・CSV生成）
├── get_file.py                           # Lambda ハンドラー（ファイル取得）
├── s3_parameter/
│   ├── superrecipt_parameter.json         # API パラメータ（S3 に保存）
│   └── upload_parameter_to_s3.sh          # パラメータファイル アップロード スクリプト
├── rds/
│   ├── mkRDSInstance.sh                   # RDS インスタンス作成スクリプト
│   ├── delmkRDSInstance.sh                # RDS インスタンス削除スクリプト
│   └── *.sql                              # DB スキーマ定義
├── deploy.sh                              # 統合デプロイ実行スクリプト
├── test.sh                                # API 動作確認用テストスクリプト
├── .env                                   # 環境設定ファイル（必須）
└── DEPLOYMENT_GUIDE.md                    # このファイル
```

---

## デプロイ手順

### Step 1: 環境変数の準備

`.env_work` を例として参考に、`.env` ファイルを作成し、各自の環境に合わせて設定してください。

### Step 2: RDS インスタンスの作成（初回のみ）

```bash
source .env
cd rds/
./mkRDSInstance.sh
cd ..
# データは RDS に接続してインポートしてください。
```

### Step 3: DynamoDB テーブルの作成（初回のみ）

```bash
source .env
cd dynamodb/
aws cloudformation create-stack \
  --profile $AWS_PROFILE \
  --stack-name get-superreciptlog-dynamodb \
  --template-body file://dynamodb-table.yaml
cd ..
```

### Step 4: 統合デプロイの実行

```bash
chmod +x deploy.sh
./deploy.sh
```

デプロイスクリプトは以下の処理を自動実行します：

1. Lambda コードを ZIP パッケージ化
2. S3 にコードをアップロード
3. SAM で Lambda 関数をデプロイ
4. CloudFormation で API Gateway + StepFunctions をデプロイ
5. Lambda 関数コードを更新（最新版を反映）
6. S3 パラメータファイルをアップロード

---

## API 使用例

### 前提条件

Private API のため、ClientVPN 経由で VPC 内からのアクセスが必要です。以下の例では既に VPC 内のネットワークに接続していると想定します。

### 1. リクエストパラメータを取得

```bash
APIID="xxxxxxxx"
REGION="ap-northeast-1"
STAGE="prod"
BASE_URL="https://${APIID}.execute-api.${REGION}.amazonaws.com/${STAGE}"

curl -sk -X POST "${BASE_URL}/superreceipt" \
  -H "x-apigw-api-id: ${APIID}"

# レスポンス例（reqidはランダム生成(20文字）されます）
{
  "reqid": "W6lZxS4z2pG5P0r434PY",
  "downloadurl": "https://${APIID}.execute-api.${REGION}.amazonaws.com/${STAGE}/superreceipt/download/W6lZxS4z2pG5P0r434PY",
  "requrl": "https://${APIID}.execute-api.${REGION}.amazonaws.com/${STAGE}/superreceipt/superreceiptlog",
  "statusurl": "https://${APIID}.execute-api.${REGION}.amazonaws.com/${STAGE}/superreceipt/superreceiptlog/status"
}
```

### 2. データ取得を非同期で開始

```bash
REQID="W6lZxS4z2pG5P0r434PY"
REQURL="https://${APIID}.execute-api.${REGION}.amazonaws.com/${STAGE}/superreceipt/superreceiptlog"

curl -sk -X POST "${REQURL}" \
  -H "x-apigw-api-id: ${APIID}" \
  -H "Content-Type: application/json" \
  -d '{"reqid":"'${REQID}'"}'

# レスポンス例
{
  "executionArn": "arn:aws:states:ap-northeast-1:xxxxxxxxxx:execution:SuperReceieptStateMachine-xxx:yyyy",
  "startDate": "2026-01-04T10:09:00.000Z"
}
```

### 3. 実行状態を確認

```bash
ARN="arn:aws:states:ap-northeast-1:xxxxxxxxxxx:execution:SuperReceieptStateMachine-xxx:yyyy"
STATUSURL="https://${APIID}.execute-api.${REGION}.amazonaws.com/${STAGE}/superreceipt/superreceiptlog/status"

curl -sk -X GET "${STATUSURL}?executionArn=${ARN}" \
  -H "x-apigw-api-id: ${APIID}"

# レスポンス例
{
  "status": "SUCCEEDED",
  "executionArn": "arn:aws:states:ap-northeast-1:xxxxxxxxxxx:execution:...",
  "output": "{\"statusCode\": 200, \"message\": \"SUCCESS\"}"
}
```

### 4. ファイルをダウンロード

```bash
DOWNLOADURL="https://${APIID}.execute-api.${REGION}.amazonaws.com/${STAGE}/superreceipt/download/${REQID}"

curl -sk "${DOWNLOADURL}" \
  -H "x-apigw-api-id: ${APIID}" \
  -o "super_receipt_log.csv"
```

### テストスクリプト

すべての処理をまとめたテストスクリプト `test.sh` を実行して動作確認も可能です：

```bash
chmod +x test.sh
./test.sh
```

---

## トラブルシューティング

### API が Forbidden を返す

**原因**: Private API への `x-apigw-api-id` ヘッダーが不足しているか、リソースポリシーが VPC エンドポイントを許可していない。

**解決策**:
- すべてのリクエストに `-H "x-apigw-api-id: ${APIID}"` を追加
- API Gateway のリソースポリシーで VPC エンドポイント ID が正しいか確認

### Lambda 関数が実行失敗する

**原因**: DB 接続エラー、S3 アクセス権限不足など。

**解決策**:
```bash
# CloudWatch ログを確認
aws logs tail /aws/lambda/superreceipt --follow --profile $AWS_PROFILE
```

### ステータス確認時に AccessDeniedException が返される

**原因**: API Gateway の IAM ロール（`ApiGatewayStepFunctionsRole`）に `states:DescribeExecution` 権限がない。

**解決策**:
```bash
# CloudFormation テンプレートで権限を確認・更新
# cfn-restapi-template.yaml の ApiGatewayStepFunctionsRole セクションを確認
```

### PostgreSQL への接続が失敗する

**原因**: RDS セキュリティグループ設定、ネットワーク接続性の問題。

**解決策**:
- Lambda セキュリティグループから RDS セキュリティグループへのアクセスを許可
- RDS エンドポイントが正しいか確認（`.env` の `PGHOST` を確認）

---

## クリーンアップ

### スタックの削除

```bash
# API Gateway + StepFunctions スタック削除
aws cloudformation delete-stack \
  --stack-name "APIのスタック名" \
  --region "$AWS_REGION" \
  --profile "$AWS_PROFILE"

# Lambda スタック削除
aws cloudformation delete-stack \
  --stack-name "Lambdaのスタック名" \
  --region "$AWS_REGION" \
  --profile "$AWS_PROFILE"

# RDS インスタンス削除
cd rds/
./delmkRDSInstance.sh DBインスタンス名
cd ..

# DynamoDB テーブル削除
aws dynamodb delete-table \
  --table-name SUPERRECIPTLOG-TMPINFO \
  --region "$AWS_REGION" \
  --profile "$AWS_PROFILE"
```

---

## 注意事項

1. **Private API について**: このデプロイメントは Private REST API を使用します。VPC エンドポイント経由でのアクセスが必須です。
2. **x-apigw-api-id ヘッダー**: Private API では複数の API が同じ VPC エンドポイントを共有するため、このヘッダーで API を特定する必要があります。

---
