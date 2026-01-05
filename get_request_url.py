import os
import boto3
import secrets
import string
import json
from datetime import datetime, timezone, timedelta

# reqid用のランダム文字列生成
def generate_random_string(length):
    characters = string.ascii_letters + string.digits
    return ''.join(secrets.choice(characters) for _ in range(length))

# 日時取得（GMT+9）
def get_current_jst_datetime():
    JST = timezone(timedelta(hours=9))
    now = datetime.now(JST)
    format_data = now.strftime('%Y-%m-%dT%H:%M:%S')
    return format_data

# データリクエスト単位のS3キー作成
# 作成イメージ　S3://sim-lambda-work/superrecipt/download/{requestid}/superreciptlog.csv
def make_s3_key(qdata):
    bucket_name = os.environ.get("BUCKET_NAME", "")
    keypath_tmp = os.environ.get("KEY_PATH", "")
    requid = qdata['reqid']
    keypath = keypath_tmp + '/' + requid + '/'
    s3 = boto3.client("s3")

    s3.put_object(
        Bucket=bucket_name,
        Key=keypath,
    )

# DyanamoDBにリクエスト単位のメタデータを書き込み
def write_per_reqdata(qdata):
    dynamoDB = boto3.resource('dynamodb')
    table_tmpinfo= dynamoDB.Table(os.environ.get("DYNAMODB_TMP_TABLE", ""))

    requid = qdata['reqid']
    per_req_download_url = qdata['downloadurl']
    item = {
        "reqid": requid,
        "reqendpoint": qdata['reqendpoint'],
        "put_date_gmt": get_current_jst_datetime(),
        "per_req_download_url": per_req_download_url
    }

    table_tmpinfo.put_item(Item=item)

def get_request_url(event, context):
    # Dynamo一時テーブル用のS3パラメータ取得
    s3client = boto3.client('s3')
    try:
        json_obj = s3client.get_object(
            Bucket=os.environ.get("BUCKET_NAME", ""),
            Key=os.environ.get("S3_PARAMETER_KEY", "")
        )
    except Exception as e:
        return {
            "statusCode": 500,
            "message": f"[Error]-[get-request-url] getting-s3-parameter Error {e}"
        }

    query_data = {}
    json_data = json.load(json_obj['Body'])
    query_data['reqendpoint'] = json_data['reqendpoint']
    query_data['requrl'] = json_data['requrl']
    query_data['statusurl'] = json_data['statusurl']
    query_data['reqid'] = generate_random_string(20) # 20文字のランダム文字列生成

    # API Gateway ダウンロードURLを生成（API経由でS3にアクセス）
    # 環境変数から API Gateway URL を取得、またはパラメータファイルから推測
    if 'downloadurl' in json_data:
        download_base_url = json_data['downloadurl']
    else:
        # requrl から推測: https://xxx.execute-api.xxx.amazonaws.com/prod/superreceipt/alldata
        # -> https://xxx.execute-api.xxx.amazonaws.com/prod/superreceipt/download/{reqid}
        api_base = json_data['requrl'].rsplit('/', 1)[0]  # .../superreceipt まで
        download_base_url = api_base + '/download'

    query_data['downloadurl'] = download_base_url + '/' + query_data['reqid']

    # DynamoDB一時テーブルにリクエスト単位のメタデータを書き込み
    try:
        write_per_reqdata(query_data)
    except Exception as e:
        return {
            "statusCode": 500,
            "headers": {
                "Content-Type": "application/json"
            },
            "body": json.dumps({
                "message": f"[Error]-[get-request-url] write_per_reqdata Error {e}"
            })
        }
    # データ格納用のS3キー作成
    try:
        make_s3_key(query_data)
    except Exception as e:
        return {
            "statusCode": 500,
            "headers": {
                "Content-Type": "application/json"
            },
            "body": json.dumps({
                "message": f"[Error]-[get-request-url] make_s3_key Error {e}"
            })
        }

    data = {
        'reqid': query_data['reqid'],
        'downloadurl': query_data['downloadurl'],
        'reqendpoint': query_data['reqendpoint'],
        'requrl': query_data['requrl'],
        'statusurl': query_data['statusurl']
    }

    return {
        'statusCode': 200,
        'headers': {
            'Content-Type': 'application/json'
        },
        'body': json.dumps(data)
    }
