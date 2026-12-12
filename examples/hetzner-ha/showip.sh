#!/bin/sh

# Shows the complete whoami answer of the Domino server, to see where a request comes from.
#   sh showip.sh             uses 8.8.8.8 as the example address
#   sh showip.sh 192.0.2.10  uses another one

cd "$(dirname "$0")" || exit 1

# Host name in the certificates, written by setup.sh
NAME=$(cat tls/hostname.txt 2>/dev/null)
NAME=${NAME:-localhost}

HTTPS_PORT=${LB_HTTPS_PORT:-8443}
EXAMPLE_IP=${1:-8.8.8.8}


print_delim()
{
  echo "--------------------------------------------------------------------------------"
}


header()
{
  echo
  print_delim
  echo "$1"
  print_delim
  echo
}


# $1 = response headers and whoami answer
show()
{
  if [ -z "$1" ]
  then
    echo "No answer. Are the containers running? docker compose ps"
    return 1
  fi

  echo "$1"
}


header "1. Request through the load balancer"
show "$(curl -s -i --cacert tls/trust.pem --resolve "$NAME:$HTTPS_PORT:127.0.0.1" --max-time 15 \
  "https://$NAME:$HTTPS_PORT/" | tr -d '\r')"

header "2. Request with the client address $EXAMPLE_IP, sent to nginx1"
show "$(docker compose exec -T nginx1 curl -s -i --cacert /tls/trust.pem --haproxy-clientip "$EXAMPLE_IP" \
  --resolve "$NAME:2443:127.0.0.1" --max-time 15 "https://$NAME:2443/" | tr -d '\r')"

header "How to read it"
cat <<'TEXT'
X-Backend        NGINX server which handled the request
Name             Domino server which answered
RemoteAddr       Who connected to the Domino server: the NGINX server (10.0.0.11 or 10.0.0.12)
X-Forwarded-For  Client address which NGINX received through PROXY protocol
X-Real-Ip        The same address
TEXT

echo
