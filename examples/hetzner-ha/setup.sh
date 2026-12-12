#!/bin/bash

# Creates the test CAs, certificates and log directories.
# Run it before the first "docker compose up".

cd "$(dirname "$0")" || exit 1

CERT_IMAGE="${CERT_IMAGE:-ghcr.io/nashcom/domino-nrpc-proxy:latest}"

# Name in the certificates: SIM_HOSTNAME, else the name used last time, else localhost
SIM_HOSTNAME="${SIM_HOSTNAME:-$(cat tls/hostname.txt 2>/dev/null)}"
SIM_HOSTNAME="${SIM_HOSTNAME:-localhost}"


create_certs()
{
  if [ -f tls/trust.pem ] && [ "$(cat tls/hostname.txt 2>/dev/null)" = "$SIM_HOSTNAME" ]
  then
    echo "Certificates for $SIM_HOSTNAME already exist in tls/"
    return 0
  fi

  # The image has OpenSSL 3.5, which the host might not have
  docker run --rm --user "$(id -u):$(id -g)" --entrypoint sh -e SIM_HOSTNAME="$SIM_HOSTNAME" \
    -v "$PWD/tls:/out" -v "$PWD/ca:/ca" -v "$PWD/create_certs.sh:/create_certs.sh:ro" \
    "$CERT_IMAGE" /create_certs.sh || exit 1
}


mkdir -p tls ca logs/loadbalancer logs/nginx1 logs/nginx2 || exit 1

# The containers run as user 1000
chmod 755 tls
chmod 700 ca
chmod 777 logs/loadbalancer logs/nginx1 logs/nginx2

create_certs

echo "Done. Start the simulation with: docker compose up -d"
