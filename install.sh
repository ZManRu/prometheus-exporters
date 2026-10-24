#!/bin/bash
set -e 

mkdir tmp

# node-exporter
NODE_EXP_LINK=$(
    curl -s https://api.github.com/repos/prometheus/node_exporter/releases/latest \ | grep "browser_download_url.*linux-amd64.tar.gz" \
    | cut -d : -f 2,3 \
    | tr -d '\"'
  )
NODE_EXP_TAR="node_exp.tar.gz"

cd tmp
wget -O $NODE_EXP_TAR $NODE_EXP_LINK
#tar -xf $NODE_EXP_TAR
FOLDER_NAME=$(tar -xf $NODE_EXP_TAR | head -n 1 | cut -d '/' -f 1)

echo "Извлекли в $FOLDER_NAME"



#rm -R tmp