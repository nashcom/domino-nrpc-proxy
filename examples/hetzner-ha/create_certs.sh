#!/bin/sh

# Runs INSIDE the NGINX container, started by setup.sh. ML-DSA needs OpenSSL 3.5 or later.
#
# /out : server certificates, keys and CA certificates (mounted into the containers)
# /ca  : CA keys (not mounted into any container of the simulation)

# Host name of the server certificates, localhost is always included
HOST_NAME="${SIM_HOSTNAME:-localhost}"
SAN="subjectAltName=DNS:localhost,IP:127.0.0.1"

if [ "$HOST_NAME" != "localhost" ]
then
  SAN="subjectAltName=DNS:$HOST_NAME,DNS:localhost,IP:127.0.0.1"
fi
CA_DAYS=365
SERVER_DAYS=90


fail()
{
  echo "ERROR: $1" >&2
  exit 1
}


create_ca()
{
  # $1 = name, $2 = common name, remaining = additional options for signing
  local NAME="$1"
  local CN="$2"
  shift 2

  openssl req -x509 -new -key "/ca/ca-$NAME.key" -out "/out/ca-$NAME.crt" -days "$CA_DAYS" -subj "/CN=$CN" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" "$@" || fail "Cannot create CA $NAME"
}


create_server_cert()
{
  # $1 = CA name, $2 = file name without extension, remaining = additional options for signing
  local NAME="$1"
  local FILE="$2"
  shift 2

  # OpenSSL warns that the CA key is used for signing. That is intended: show output only on errors
  local OUTPUT
  OUTPUT=$(openssl req -x509 -new -key "/out/$FILE.key" -out "/out/$FILE.crt" -days "$SERVER_DAYS" \
    -CA "/out/ca-$NAME.crt" -CAkey "/ca/ca-$NAME.key" -subj "/CN=$HOST_NAME" \
    -addext "$SAN" \
    -addext "basicConstraints=critical,CA:FALSE" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=serverAuth" "$@" 2>&1) || fail "Cannot create server certificate $FILE: $OUTPUT"
}


openssl version || fail "No openssl in this image"

# ECDSA
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 -out /ca/ca-ecdsa.key || fail "ECDSA CA key"
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 -out /out/tls.key     || fail "ECDSA server key"
create_ca ecdsa "Simulation Test CA ECDSA" -sha384
create_server_cert ecdsa tls -sha384

# Post-quantum ML-DSA
openssl genpkey -algorithm ML-DSA-65 -out /ca/ca-mldsa.key     || fail "ML-DSA CA key (OpenSSL 3.5 needed)"
openssl genpkey -algorithm ML-DSA-65 -out /out/tls-mldsa.key   || fail "ML-DSA server key"
create_ca mldsa "Simulation Test CA ML-DSA"
create_server_cert mldsa tls-mldsa

echo "$HOST_NAME" > /out/hostname.txt || fail "hostname.txt"

# Written last: setup.sh uses this file to detect a complete set
cat /out/ca-ecdsa.crt /out/ca-mldsa.crt > /out/trust.pem || fail "trust.pem"

# Throw-away server keys, readable for the user of the containers. The CA keys stay private.
chmod 644 /out/tls.key /out/tls-mldsa.key /out/*.crt /out/trust.pem
