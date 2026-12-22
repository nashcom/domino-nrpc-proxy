# LEGO ACME Certificate Management Example

This example demonstrates automated TLS certificate management using LEGO with the Nash!Com NGINX container.

Both HTTP-01 challenge modes are supported:

- **Webroot:** NGINX serves the ACME challenge requests (default).
- **Standalone:** LEGO provides its own HTTP listener on port 80.

Both modes have been successfully tested with Let's Encrypt staging.

## Requirements

- Docker with Docker Compose
- A public DNS hostname pointing to the Docker host
- Inbound TCP port 80 accessible from the Internet
- Outbound HTTPS access to the ACME provider

## Quick Start

The example uses the fully qualified hostname of the Docker host.

```sh
./run.sh
```

By default, the example uses:

- HTTP-01 webroot validation
- Let's Encrypt staging
- ECDSA NIST P-256 (EC256)

## Command-Line Options

| Option | Description |
|---|---|
| `-standalone` | Use LEGO standalone mode |
| `-production` | Use Let's Encrypt production |
| `-staging` | Use Let's Encrypt staging (default) |
| `-ec256` | ECDSA NIST P-256 (default) |
| `-ec384` | ECDSA NIST P-384 |
| `-rsa2048` | RSA 2048 bit |
| `-rsa4096` | RSA 4096 bit |
| `-help` | Display available options |

## Examples

Test standalone validation:

```sh
./run.sh -standalone
```

Test with an ECDSA P-384 key:

```sh
./run.sh -ec384
```

Request a production certificate:

```sh
./run.sh -production
```

Request an RSA certificate using standalone validation:

```sh
./run.sh -standalone -production -rsa4096
```

## Persistent Data

| Directory | Content |
|---|---|
| `lego-data/` | LEGO account, certificates and private keys |
| `tls/` | Deployed NGINX certificates and private keys |

Both directories must be writable by the container user and are excluded from Git.

Use separate certificate state when testing different ACME environments or key types. Changing a parameter does not necessarily trigger immediate certificate reissuance.

## Configuration Files

| File | Description |
|---|---|
| `compose.yaml` | Docker Compose configuration |
| `run.sh` | Example startup script |
| `nginx-webroot.conf` | NGINX configuration with ACME challenge location |
| `nginx-standalone.conf` | NGINX configuration without an HTTP listener |

## Additional Information

The example uses Let's Encrypt staging by default to avoid production rate limits. Staging certificates are not publicly trusted.

LEGO is invoked periodically by the container entrypoint to check for certificate renewal. Updated certificates are deployed automatically and picked up by the NGINX reload mechanism.

For further configuration options, see:

- [LEGO container integration](../../lego.md)
- [Official LEGO documentation](https://go-acme.github.io/lego/)

