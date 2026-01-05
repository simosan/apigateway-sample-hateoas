#!/bin/bash

export AWS_PAGER=""

if [ $# -ne 1 ];then
   echo "./delRDSInstance.sh [INSTANCENAME]"
   exit 255
fi


aws rds delete-db-instance \
    --profile $AWS_PROFILE \
    --db-instance-identifier $1 \
    --skip-final-snapshot \
    --delete-automated-backups
