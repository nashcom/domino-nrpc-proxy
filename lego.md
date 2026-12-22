# ACME Certificate Management with LEGO

The Nash!Com proxy container provides the framework for automated ACME certificate management using LEGO. LEGO is included in the image but remains inactive unless explicitly enabled with `LEGO_ACCEPT_TOS=true`.

The container handles startup integration, periodic certificate checks (once per day by default), certificate deployment and automatic NGINX reload when certificates change. Administrators configure LEGO using its native environment variables.

For the complete set of options and supported providers, see the [LEGO documentation](https://go-acme.github.io/lego/).

## HTTP-01 challenge modes

The integration supports two modes, both validated against Let's Encrypt.

### NGINX webroot mode (default)

NGINX listens on port 80 and serves ACME challenge files from a shared webroot. LEGO writes the challenge files into this directory without starting its own HTTP listener.

If no deployed certificate exists, the container generates a temporary self-signed certificate so NGINX can start. The initial ACME request is deferred until after NGINX starts. The deployment hook installs the issued certificate and key, and the existing certificate watcher triggers an NGINX reload.

The NGINX configuration must include a location such as:

```nginx
location ^~ /.well-known/acme-challenge/ {
    root /tmp/lego_web_root;
    default_type text/plain;
    try_files $uri =404;
}
```

The root must match `LEGO_HTTP_WEBROOT`. Place any HTTP-to-HTTPS redirect inside a separate `location /` block, not at server scope.

### LEGO standalone mode

Set `NGINX_LEGO_STANDALONE=true` to use LEGO's built-in HTTP listener. The integration unsets `LEGO_HTTP_WEBROOT` and performs the initial ACME request before starting NGINX.

LEGO listens on port 80 only when needed for HTTP-01 validation. NGINX must not occupy the same listener during issuance or renewal. This mode is particularly useful for HTTPS-only deployments that do not require a permanent HTTP listener.

The image provides the capability required for LEGO to bind to port 80 without running as root.

## Configuration

| Variable | Default / behavior | Description |
| --- | --- | --- |
| `LEGO_ACCEPT_TOS` | Disabled unless `true` | Enables LEGO and accepts the ACME provider's terms. |
| `NGINX_LEGO_STANDALONE` | `false` | Container-specific switch for standalone mode. |
| `LEGO_DOMAINS` | Container hostname | Explicit domain configuration takes precedence over the hostname. |
| `LEGO_EMAIL` | Unset | Optional ACME account contact email. |
| `LEGO_SERVER` | `letsencrypt` | ACME provider. The examples default to `letsencrypt-staging`. |
| `LEGO_HTTP` | `true` | HTTP-01 challenge. |
| `LEGO_HTTP_WEBROOT` | `/tmp/lego_web_root` | Challenge directory in webroot mode; unset in standalone mode. |
| `LEGO_PATH` | `/tmp/lego` | LEGO state directory. Use a persistent directory for deployments. |
| `LEGO_KEY_TYPE` | `EC256` in the examples | Key type; configurable using native LEGO settings. |
| `LEGO_CERT_NAME` | `nginx` | Certificate basename used by the deployment hook. |
| `LEGO_CERT_CHECK_INTERVAL` | `86400` | Container-specific interval between certificate checks, in seconds. |

An explicitly configured `LEGO_DOMAINS` takes precedence. Otherwise, the integration uses `HOSTNAME`, falling back to `hostname -f`.

An email address is optional for Let's Encrypt. Registration without an email address has been validated with LEGO 5.10.3.

## Deployment examples

See [examples/lego](examples/lego/) for a simple Docker Compose deployment with separate NGINX configurations for standalone and webroot mode.

Requirements:

- A publicly resolvable fully qualified domain name pointing to the Docker host.
- Inbound TCP port 80 for HTTP-01 validation and outbound HTTPS access to the ACME provider.
- Writable persistent directories for LEGO state and deployed certificates.
- A container hostname matching the public DNS name, unless `LEGO_DOMAINS` is explicitly configured.

The example publishes only port 80 for certificate validation. Publish port 443 as well if you want to access the HTTPS service externally.

### Run the examples

```sh
cd examples/lego
./run.sh
```

By default, the example uses NGINX webroot mode, Let's Encrypt staging and ECDSA NIST P-256.

```sh
./run.sh -standalone
./run.sh -ec384
./run.sh -standalone -production -ec384
```

| Parameter | Description |
| --- | --- |
| `-standalone` | Use LEGO's built-in HTTP listener and standalone NGINX configuration. |
| `-staging` | Use Let's Encrypt staging (default). |
| `-production` | Use Let's Encrypt production. |
| `-ec256` | ECDSA NIST P-256 (example default). |
| `-ec384` | ECDSA NIST P-384. |
| `-rsa2048` | RSA 2048 bit. |
| `-rsa4096` | RSA 4096 bit. |
| `-h`, `-help` | Display help. |

The Compose example allows `LEGO_SERVER` and `LEGO_KEY_TYPE` to be overridden through environment variables. LEGO 5.10.3 recommends EC384 and emits a warning for EC256. Both challenge modes have been validated with EC384 certificates.

Staging certificates are not publicly trusted. Use separate staging and production state and deployment directories when switching environments. Changing the key type does not automatically replace an existing ACME account key or force certificate reissuance.

## Persistent storage

The examples use the following bind mounts:

```yaml
volumes:
  - ./lego-data:/var/lib/lego
  - ./tls:/tls
```

`LEGO_PATH` is set to `/var/lib/lego`. Do not mount a volume over `/lego`, which is the executable in the image.

The `lego-data` directory contains ACME account credentials, certificate private keys and issued certificates. The `tls` directory contains the deployed certificate and private key used by NGINX. Both directories must be writable by the container user. Restrict access, preserve them across container recreation and include them in secure backups.

Both directories are excluded from Git by the example's `.gitignore`.

## Certificate lifecycle and logging

LEGO manages its own certificate lifecycle using the certificates stored in `LEGO_PATH`. The deployment hook copies newly issued certificate material to `/tls/tls.crt` and `/tls/tls.key`. The existing NGINX certificate watcher handles reloads.

The entrypoint checks certificates every 24 hours by default. This is a check interval, not a certificate lifetime or a promise of daily issuance. LEGO decides whether renewal is due.

The startup and renewal logs identify the effective challenge mode, for example:

```text
Running LEGO run (standalone)
Running LEGO run (webroot: /tmp/lego_web_root)
```

The integration also displays the deployed certificate details, including subject, SAN, issuer, expiration, key type and fingerprint.

LEGO checks its own stored certificate, not the deployed copy in `/tls`. Removing only the deployed certificate does not force issuance of a new certificate. If the deployed files are lost while LEGO still has a valid certificate, restore or redeploy the existing certificate and key. For a fresh staging issuance test, use separate empty state and deployment directories.

## Advanced configuration

Use native LEGO options for alternative ACME providers, DNS-01 validation and wildcard certificates. Consult the [LEGO DNS provider reference](https://go-acme.github.io/lego/dns/) for provider-specific credentials and configuration. Review environment logging and use provider-supported file-based credentials where possible.

## Implementation references

- [Entrypoint documentation](entrypoint.md)
- [Entrypoint implementation](entrypoint.sh)
- [Certificate deployment hook](lego_deploy_hook.sh)

