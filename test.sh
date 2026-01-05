#!/bin/bash

# .envファイルを読み込み
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -f "${SCRIPT_DIR}/.env" ]; then
    source "${SCRIPT_DIR}/.env"
fi

if [ -z "${APIID}" ]; then
    echo "Error: APIID is not set. export APIID=your_api_id"
    exit 1
fi

# （注意）PrivateAPIにアクセスは場合は、ヘッダーにx-apigw-api-id（APIID）を設定する必要がある。

# Private API用のベースURL (例：ClientVPN経由でVPC内から通常URLでアクセス)
BASE_URL="https://${APIID}.execute-api.${REGION}.amazonaws.com/${STAGE}"
HATEOASURL="${BASE_URL}/superreceipt"
FILENAME="super_receipt_log.csv"

#リクエスト（URLパラメータなど取得)
echo "URLパラメータ取得前時刻"
date '+%Y/%m/%d %H:%M:%S'
RESPONSE=$(curl -sk -X POST -H "x-apigw-api-id: ${APIID}" ${HATEOASURL} 2>&1)
CURL_EXIT_CODE=$?
echo "curl exit code: ${CURL_EXIT_CODE}"

# API Gatewayがbodyを処理済みなので、直接JSONをパースできる
REQJSON="${RESPONSE}"
echo "Parsed JSON:"
echo ${REQJSON} | jq
REQID=$(echo ${REQJSON} | jq -r '.reqid')
REQURL_FROM_API=$(echo ${REQJSON} | jq -r '.requrl')
STATUSURL_FROM_API=$(echo ${REQJSON} | jq -r '.statusurl')
DOWNLOAD_URL=$(echo ${REQJSON} | jq -r '.downloadurl')


#リクエストIDごとにPOST（返却されたstepfunctionのarnを使用）
echo "データ取得のPOST実行前時刻"
date '+%Y/%m/%d %H:%M:%S'
 ARN=$(curl -sk \
      -X POST ${REQURL_FROM_API} \
      -H "x-apigw-api-id: ${APIID}" \
      -H "Content-Type: application/json" \
      -d '{"reqid" : "'${REQID}'"}' \
      | jq -r ".executionArn")
echo "ARN: ${ARN}"

#ステータス確認（ループ）- 返却されたJSONのstatusurlを使用
COUNT=1
while :
do
    # statusurlにクエリパラメータとしてexecutionArnを渡す
    STATUS_RESPONSE=$(curl -sk \
        "${STATUSURL_FROM_API}?executionArn=${ARN}" \
        -H "x-apigw-api-id: ${APIID}")

    STATUS=$(echo "${STATUS_RESPONSE}" | jq -r '.status // empty')

    if [ "${STATUS}" == "SUCCEEDED" ];then
        echo "${STATUS}  終了します"
        break
    elif [ "${STATUS}" == "FAILED" ];then
        echo "${STATUS}!! 異常終了します"
        exit 255
    fi

    echo "ステータス：${STATUS}  $(date '+%H:%M:%S')"

    sleep ${COUNT}
done


# API Gateway 経由で curl でファイルをダウンロード（VPC エンドポイント経由）
echo "S3からファイル取得"
date '+%Y/%m/%d %H:%M:%S'
DOWNLOAD_RESPONSE=$(curl -sk "${DOWNLOAD_URL}" \
    -H "x-apigw-api-id: ${APIID}")


# ダウンロード結果をファイルに保存
echo "${DOWNLOAD_RESPONSE}" > "./${FILENAME}"
echo "ファイルダウンロード完了: ${FILENAME}"
ls -lh "./${FILENAME}"
