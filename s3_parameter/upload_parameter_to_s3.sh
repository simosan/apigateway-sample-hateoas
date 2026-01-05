#!/bin/bash

# スクリプトのディレクトリを取得
SCRIPT_DIR="$WORKDIR/s3_parameter"

# .envファイルを読み込む
if [ ! -f "$WORKDIR/.env" ]; then
    echo "Error: .env file not found in ${SCRIPT_DIR}/.."
    exit 1
fi

source "${WORKDIR}/.env"

# 必要な環境変数のチェック
if [ -z "$BUCKET_NAME" ] || [ -z "$UPLOAD_KEY_PATH" ]; then
    echo "Error: BUCKET_NAME or UPLOAD_KEY_PATH is not set in .env"
    exit 1
fi

# JSONテンプレートファイルのパス
TEMPLATE_FILE="${SCRIPT_DIR}/superreceipt_parameter.json"
if [ ! -f "$TEMPLATE_FILE" ]; then
    echo "Error: Template file not found: $TEMPLATE_FILE"
    exit 1
fi

if [ -z "$APIID" ];then
  echo "Error: APIID is not set in environment"
  exit 1
fi

# 一時ファイルを作成
TEMP_FILE=$(mktemp)

# JSONファイルを読み込んで環境変数を置換
sed -e "s/{APPNAME}/${APPNAME}/g" \
    -e "s/{APIID}/${APIID}/g" \
    -e "s/{region}/${REGION}/g" \
    -e "s/{STAGE}/${STAGE}/g" \
    -e "s/{BUCKET_NAME}/${BUCKET_NAME}/g" \
    "$TEMPLATE_FILE" > "$TEMP_FILE"

# 置換後の内容を表示
echo "Generated JSON content:"
cat "$TEMP_FILE"
echo ""

# S3にアップロード
S3_PATH="s3://${BUCKET_NAME}/${UPLOAD_KEY_PATH}/superreceipt_parameter.json"
echo "Uploading to: $S3_PATH"

aws s3 cp "$TEMP_FILE" "$S3_PATH" --profile "$AWS_PROFILE"

if [ $? -eq 0 ]; then
    echo "Successfully uploaded parameter file to S3"
else
    echo "Error: Failed to upload to S3"
    rm -f "$TEMP_FILE"
    exit 1
fi

# 一時ファイルを削除
rm -f "$TEMP_FILE"

echo "Done!"
