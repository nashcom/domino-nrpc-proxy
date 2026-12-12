#!/bin/sh

# Tests the running setup:  sh test.sh
# For the failover tests it stops some containers and starts them again.

cd "$(dirname "$0")" || exit 1

# Host name in the certificates, written by setup.sh
NAME=$(cat tls/hostname.txt 2>/dev/null)
NAME=${NAME:-localhost}

HTTP_PORT=${LB_HTTP_PORT:-8080}
HTTPS_PORT=${LB_HTTPS_PORT:-8443}
NRPC_PORT=${LB_NRPC_PORT:-11352}

HTTPS="https://$NAME:$HTTPS_PORT"
FAILED=0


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


ask()
{
  curl -s --cacert tls/trust.pem --resolve "$NAME:$HTTPS_PORT:127.0.0.1" --max-time 15 "$1"
}


# Name of the server which answered
server()
{
  ask "$1" | sed -n 's/^Name: //p'
}


# Names of all servers which answered 10 requests
servers()
{
  for i in 1 2 3 4 5 6 7 8 9 10
  do
    server "$1"
  done | sort -u | xargs
}


# TLS handshake through the load balancer: CA file, signature algorithm
handshake()
{
  if docker compose exec -T nginx1 openssl s_client -connect 10.0.0.5:443 -servername "$NAME" \
    -verify_hostname "$NAME" -verify_return_error -CAfile "/tls/$1" -sigalgs "$2" \
    -groups X25519MLKEM768 </dev/null >/dev/null 2>&1
  then
    echo "ok"
  else
    echo "failed"
  fi
}


# Description, expected result, actual result. The expected result can be a pattern
check()
{
  case "$3" in
    $2)
      echo "[ PASS ] $1: $3"
      ;;
    *)
      echo "[ FAIL ] $1: got '$3', expected '$2'"
      FAILED=$((FAILED + 1))
      ;;
  esac
}


if [ -z "$(server "$HTTPS/")" ]
then
  echo "No answer from $HTTPS"
  echo "Start the containers first: docker compose up -d"
  echo "Then check them with:       docker compose ps"
  exit 1
fi

header "Routing"
check "HTTPS goes to Domino server 1"        "domino1"      "$(server "$HTTPS/")"
check "Traveler goes to Domino server 2"     "domino2"      "$(server "$HTTPS/traveler")"
check "HTTP goes to Domino server 1"         "domino1"      "$(server "http://127.0.0.1:$HTTP_PORT/")"
check "NRPC port reaches an NGINX server"    "nrpc-nginx[12]" "$(server "http://127.0.0.1:$NRPC_PORT/")"

header "Load balancing"
check "Both NGINX servers are used"          "nginx1 nginx2" "$(servers "$HTTPS/whoami")"
check "One connection stays on one server"   "nginx[12]" \
  "$(ask "$HTTPS/whoami?n=[1-10]" | sed -n 's/^Name: //p' | sort -u | xargs)"

header "Client IP address (PROXY protocol sent by curl)"
ANSWER=$(docker compose exec -T nginx1 curl -s --cacert /tls/trust.pem --haproxy-clientip 8.8.8.8 \
  --resolve "$NAME:2443:127.0.0.1" "https://$NAME:2443/whoami" | tr -d '\r')
check "X-Forwarded-For"                      "8.8.8.8" "$(echo "$ANSWER" | sed -n 's/^X-Forwarded-For: //p')"

header "Certificates (key exchange X25519MLKEM768)"
check "ECDSA"                                "ok" "$(handshake ca-ecdsa.crt ecdsa_secp384r1_sha384)"
check "ML-DSA (post-quantum)"                "ok" "$(handshake ca-mldsa.crt mldsa65)"

# Start stopped containers again, also after Ctrl+C
trap 'docker compose start >/dev/null 2>&1' EXIT

header "Failover: Domino server 1 stopped"
docker compose stop backend1-http backend1 >/dev/null 2>&1
check "HTTPS goes to Domino server 2"        "domino2" "$(servers "$HTTPS/")"
docker compose start >/dev/null 2>&1
sleep 12
check "Domino server 1 is used again"        "domino1" "$(servers "$HTTPS/")"

header "Failover: NGINX server 1 stopped"
docker compose stop nginx1-whoami nginx1-nrpc nginx1 >/dev/null 2>&1
check "All requests go to NGINX server 2"    "nginx2" "$(servers "$HTTPS/whoami")"
docker compose start >/dev/null 2>&1
sleep 12
check "NGINX server 1 is used again"         "nginx1 nginx2" "$(servers "$HTTPS/whoami")"

echo

if [ "$FAILED" -eq 0 ]
then
  echo "All checks passed"
  echo
  exit 0
fi

echo "$FAILED check(s) failed"
echo
exit 1
