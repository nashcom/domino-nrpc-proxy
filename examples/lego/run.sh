#!/bin/bash

echo

mkdir -p lego-data
mkdir -p tls

chown -R 1000:1000 lego-data
chown -R 1000:1000 tls 

sudo chmod 750 lego-data
sudo chmod 750 tls

export HOSTNAME="$(hostname -f)"

for ARG in "$@"; do
  case "$ARG" in
    -standalone)
      export NGINX_LEGO_STANDALONE=true
      export NGINX_CONFIG=nginx-standalone.conf
      ;;
    -production)
      export LEGO_SERVER=letsencrypt
      ;;
    -staging)
      export LEGO_SERVER=letsencrypt-staging
      ;;
    -ec256)
      export LEGO_KEY_TYPE=EC256
      ;;
    -ec384)
      export LEGO_KEY_TYPE=EC384
      ;;
    -rsa2048)
      export LEGO_KEY_TYPE=RSA2048
      ;;
    -rsa4096)
      export LEGO_KEY_TYPE=RSA4096
      ;;
    -h|-help)
      echo "Usage: $0 [options]"
      echo
      echo "  -standalone   Use LEGO standalone mode"
      echo "  -production   Use Let's Encrypt production"
      echo "  -staging      Use Let's Encrypt staging (default)"
      echo "  -ec256        ECDSA NIST P-256"
      echo "  -ec384        ECDSA NIST P-384 (default)"
      echo "  -rsa2048      RSA 2048 bit"
      echo "  -rsa4096      RSA 4096 bit"
      echo "  -h, -help     Show this help"
      echo
      exit 0
      ;;
    *)
      echo "Unknown option: $ARG" >&2
      exit 1
      ;;
  esac
done

echo

docker compose up --force-recreate

echo
