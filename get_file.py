import os
import boto3
import json
import logging

logger = logging.getLogger()
logger.setLevel(logging.INFO)

def get_file(event, context):
    """
    S3からファイルを取得してbase64エンコードで返す
    API Gateway経由でバイナリファイルを返すための関数
    """
    logger.info(f"Event: {json.dumps(event)}")

    # パスパラメータからreqidを取得
    reqid = event.get('pathParameters', {}).get('reqid')

    logger.info(f"reqid: {reqid}")

    if not reqid:
        return {
            'statusCode': 400,
            'headers': {
                'Content-Type': 'application/json'
            },
            'body': json.dumps({'message': 'reqid is required'})
        }

    # S3パラメータ
    bucket_name = os.environ.get("BUCKET_NAME", "")
    key_path = os.environ.get("KEY_PATH", "")
    keypath = f"{key_path}/{reqid}/superreceiptlog.csv"

    logger.info(f"bucket_name: {bucket_name}, keypath: {keypath}")

    # S3からファイル取得
    s3client = boto3.client('s3')
    try:
        response = s3client.get_object(Bucket=bucket_name, Key=keypath)
        file_content = response['Body'].read()

        # CSVファイルはテキストなので、そのまま返す
        return {
            'statusCode': 200,
            'headers': {
                'Content-Type': 'text/csv',
                'Content-Disposition': f'attachment; filename="superreceiptlog.csv"'
            },
            'body': file_content.decode('utf-8')
        }
    except s3client.exceptions.NoSuchKey:
        logger.error(f"File not found: {keypath}")
        return {
            'statusCode': 404,
            'headers': {
                'Content-Type': 'application/json'
            },
            'body': json.dumps({'message': f'File not found: {keypath}'})
        }
    except Exception as e:
        logger.error(f"Error: {str(e)}", exc_info=True)
        return {
            'statusCode': 500,
            'headers': {
                'Content-Type': 'application/json'
            },
            'body': json.dumps({'message': f'Error: {str(e)}'})
        }
