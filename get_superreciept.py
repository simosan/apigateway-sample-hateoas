import os
import psycopg2
import boto3
import csv
import json
import logging

# ロギング設定
logger = logging.getLogger()
logger.setLevel(logging.INFO)

key = 'superreceiptlog.csv'

def getsuperreciept_writetmp(reqid):
    # S3アップロード用データをlambdaのtmp領域に書き込み
    logger.info(f"[get_superreciept] Starting for reqid: {reqid}")
    tmppath = f'/tmp/{reqid}tmp.csv'
    conn = None
    cur = None
    try:
      with open(tmppath, "a", encoding="utf_8", newline='\n') as f:
        user = os.environ['PGUSER']
        password = os.environ['PGPASSWORD']
        host = os.environ['PGHOST']
        database = os.environ['PGDATABASE']
        schema = os.environ['PGSCHEMA']
        table = os.environ['PGTABLE']

        # DB接続
        conn = psycopg2.connect(
            dbname=database,
            user=user,
            password=password,
            host=host,
            options=f'-c search_path={schema}'
        )
        logger.info(f"[get_superreciept] DB connected to {host}")

        # カーソル作成
        cur = conn.cursor()

        # SQL の実行
        cur.execute(f'SELECT *  FROM {table} ORDER BY key;')

        # カラム名（ヘッダー）を取得
        column_names = [desc[0] for desc in cur.description]

        records = cur.fetchall()
        logger.info(f"[get_superreciept] Retrieved {len(records)} records from DB")

        writer = csv.writer(f)
        # ヘッダー行を書き込み
        writer.writerow(column_names)
        # データ行を書き込み
        writer.writerows(records)
        logger.info(f"[get_superreciept] CSV file written to {tmppath}")
    except Exception as e:
          logger.error(f"[Error]-[get_superreciept]-[getsuperreciept_writetmp]: {e}", exc_info=True)
          return {
              "statusCode": 500,
              "headers": {
                  "Content-Type": "application/json"
              },
              "body": json.dumps({
                  "message": f"false! {e}"
              })
          }
    finally:
      # クローズ処理
      if cur:
          cur.close()
      if conn:
          conn.close()

    return {
        "statusCode": 200,
        "exppath": tmppath
    }


def get_superreciept(event, context):
    logger.info(f"[get_superreciept] Function invoked with event: {event}")
    # リクエストボディがPollingであれば、即リターン
    if event['reqid'] == 'POLLING':
       logger.info("[get_superreciept] POLLING request detected")
       return  {
          'statusCode': 200,
          'headers': {
              'Content-Type': 'application/json'
          },
          'body': json.dumps({
              'message': 'POLLING SUCCESS!'
          })
       }

    # POSTのbody句（reqid）取得　
    reqid = event['reqid']
    logger.info(f"[get_superreciept] Processing reqid: {reqid}")
    # pgにアクセスし、super_receipt_logテーブル全体を取得し、tmp領域にCSVデータを書き込み
    result = getsuperreciept_writetmp(reqid)
    if result['statusCode'] != 200:
        logger.error(f"[get_superreciept] Error in getsuperreciept_writetmp: {result}")
        return result

    tmppath = result['exppath']

    filename = 'superreceiptlog.csv'
    bucket_name = os.environ.get("BUCKET_NAME", "")
    # keypath例: superreceipt/download/<reqid>/
    keypath_tmp = os.environ.get("KEY_PATH", "")
    fullkeypath = keypath_tmp + '/' + reqid + '/'
    logger.info(f"[get_superreciept] Uploading to S3: s3://{bucket_name}/{fullkeypath}{filename}")

    # S3アップロード用データをlambdaのtmp領域に書き込み
    s3 = boto3.client("s3")
    try:
        s3.upload_file(tmppath, bucket_name, fullkeypath + filename)
        logger.info(f"[get_superreciept] S3 upload successful")
    except Exception as e:
        logger.error(f"[get_superreciept] S3 upload failed: {e}", exc_info=True)
        return {
            "statusCode": 500,
            "headers": {
                "Content-Type": "application/json"
            },
            "body": json.dumps({
                "message": f"false! {e}"
            })
        }
    finally:
        # tmpファイル削除
        os.remove(tmppath)

    return {
        "statusCode": 200,
        "headers": {
            "Content-Type": "application/json"
        },
        "body": json.dumps({
            "message": "SUCCESS"
        })
    }
