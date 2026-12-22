# HCL Traveler HTTPS Reverse Proxy Example

A hardened NGINX reverse proxy in front of HCL Traveler. It lets through only what the Traveler mobile apps need:
their URLs, their HTTP methods and the apps themselves. Everything else is rejected before it reaches Domino.

The proxy terminates TLS and uses TLS again for the connection to Domino. Web browsers are not
allowed, this configuration is for mobile apps only.

HCL documentation: [Planning a reverse proxy](https://help.hcl-software.com/traveler/14.5.0/Plan_reverse_proxy.html)

## Quick Start

The configuration is made for the `domino-nrpc-proxy` image of this repository.

**1. Create a `compose.yml`** next to `nginx.conf`:
```yaml
services:
  proxy:
    image: ghcr.io/nashcom/domino-nrpc-proxy:latest
    network_mode: host
    restart: unless-stopped
    volumes:
      - ./nginx.conf:/run/config/nginx/nginx.conf:ro
      - ./tls:/tls:ro
      - ./logs:/logs
```

**2. Set the values for your environment** in `nginx.conf`:

| Setting                         | Example value                        | Description                                |
|---------------------------------|--------------------------------------|--------------------------------------------|
| `listen` (both server blocks)   | `192.0.2.10:443`                     | Public IP address of the proxy             |
| `server_name`                   | `traveler.example.com`               | Public host name of Traveler               |
| `server` in `upstream`          | `127.0.0.1:443`                      | Domino HTTPS address                       |
| `client_max_body_size`          | `100m`                               | Largest upload, for example a mail to send |

Put the certificate chain into `tls/tls.crt` and its private key into `tls/tls.key`.

**3. Start the proxy** and check the log:
```sh
docker compose up -d
```
```sh
docker compose logs proxy
```

**4. Test it** with the commands in [Try It With curl](#try-it-with-curl).

## Why This Setup

Mobile devices have to reach Traveler from the internet. Traveler runs inside the Domino HTTP
server, so publishing that server directly also publishes everything else it serves: other
databases, web applications and login pages.

The proxy publishes only what the mobile apps need:

| Measure                      | What it is good for                                            |
|------------------------------|----------------------------------------------------------------|
| Only Traveler URLs           | `names.nsf` and other applications cannot be reached           |
| Only the needed HTTP methods | Requests with other methods never reach Domino                 |
| Only known mobile apps       | Browsers and simple scanners are turned away                   |
| Unknown host names refused   | Scans by IP address get no TLS connection and no certificate   |
| TLS ends at the proxy        | Protocols and the public certificate are managed in one place  |
| TLS to Domino                | Traffic stays encrypted behind the proxy                       |
| Separate log for `403`       | Rejected requests are easy to watch                            |

## Harden the Domino Server Too

The proxy reduces what an attacker can reach. It does not check who the user is: every request
which passes the checks goes to Domino, and anyone can send the `User-Agent` of a supported app.
The Domino server has to protect itself:

| Measure                                | Where to set it                                       |
|----------------------------------------|-------------------------------------------------------|
| Allow authenticated users only         | Server document, Internet Ports: Anonymous = `No`     |
| Allow only selected users for Traveler | Server document, Traveler tab: list users or groups   |
| No anonymous access to databases       | ACL entry `Anonymous` with `No Access`                |
| Lock accounts after failed sign-ins    | Configuration document: Internet password lockout     |
| Require strong internet passwords      | Password policy, more secure password format          |
| Accept HTTPS from the proxy only       | Firewall, or bind Domino HTTP to the loopback address |
| Keep Domino and Traveler up to date    | Install current fix packs                             |

This list is a starting point, not a complete hardening guide.

## Try It With curl

These commands show how the proxy behaves, one rule at a time. Set your host name and an app
identification first:

```sh
HOST=traveler.example.com
USER_AGENT="Apple-iPhone16C1/2201.80"    # an iPhone
```

The parameters used below:

| Parameter                  | What it does                                                      |
|----------------------------|-------------------------------------------------------------------|
| `-i`                       | Shows the HTTP status and the headers of the answer               |
| `-v`                       | Shows the whole exchange, including the TLS handshake             |
| `-A "name"`                | Sets the `User-Agent`, this is how the proxy identifies the app   |
| `-u "user"`                | Signs in with this user, `curl` asks for the password             |
| `-L`                       | Follows redirects                                                 |
| `-X METHOD`                | Uses this HTTP method instead of `GET`                            |
| `-k`                       | Does not verify the certificate                                   |
| `--path-as-is`             | Sends the path as written, `curl` does not resolve `..`           |
| `--connect-to "a:p:b:p"`   | Connects to `b` instead of `a`, the request still names `a`       |

### Allowed Requests

Traveler status of a user. `curl` asks for the password:

```sh
curl -L -u "John Doe" -A "$USER_AGENT" "https://$HOST/traveler?action=getStatus"
```

What ActiveSync offers, as a phone asks for it:

```sh
curl -i -X OPTIONS -u "John Doe" -A "$USER_AGENT" "https://$HOST/Microsoft-Server-ActiveSync"
```

A known app without a user reaches Domino, which answers `401` and asks for name and password:

```sh
curl -i -A "$USER_AGENT" "https://$HOST/traveler"
```

### Rejected Requests

Each of these gets `403` from the proxy. The error page of the proxy names `nginx`.

Unknown client, here `curl` with its own identification:

```sh
curl -i "https://$HOST/traveler"
```

A web browser:

```sh
curl -i -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" "https://$HOST/traveler"
```

A mail app which is not on the list:

```sh
curl -i -A "Android-Mail/2024.01" "https://$HOST/Microsoft-Server-ActiveSync"
```

A URL outside Traveler, even with a known app:

```sh
curl -i -A "$USER_AGENT" "https://$HOST/names.nsf"
```

A path which tries to leave Traveler. Without `--path-as-is`, `curl` resolves the `..` itself
before it sends the request:

```sh
curl -i --path-as-is -A "$USER_AGENT" "https://$HOST/traveler/../names.nsf"
```

The same with encoded dots (`%2e` is `.`):

```sh
curl -i --path-as-is -A "$USER_AGENT" "https://$HOST/traveler/%2e%2e/names.nsf"
```

A method Traveler does not need:

```sh
curl -i -X DELETE -A "$USER_AGENT" "https://$HOST/traveler"
```

### Unknown Host Name

The proxy ends the TLS handshake, so there is no HTTP answer. `curl` reports error `35`:

```sh
curl -i -k --connect-to "unknown.invalid:443:$HOST:443" "https://unknown.invalid/traveler"
```

### Seeing the Details

To test a new proxy before DNS points to it, add `--connect-to "$HOST:443:192.0.2.10:443"` with
the address of the proxy.

Add `-v` to see the TLS handshake and all headers. With `-u`, the `Authorization` line contains the
password in encoded form, so remove that line before passing the output on.

## What Gets Through

A request has to pass all three checks, otherwise it gets `403`.

| Check  | Allowed                                                                   |
|--------|---------------------------------------------------------------------------|
| Client | Apple Mail (iPhone, iPad), HCL Verse (iOS, Android), Companion, To Do     |
| URL    | `/Microsoft-Server-ActiveSync`, `/servlet/traveler`, `/traveler`          |
| Method | `GET`, `POST`, `OPTIONS`                                                  |

The URL check includes all paths below these three.

TLS connections for any other host name are refused during the handshake.

The client is identified by the `User-Agent` header. Any program can send any value, so this check
reduces unwanted traffic but does not replace authentication.

To allow another client, add a line to the `map $http_user_agent $traveler_client` block.

## Things to Know

- **Browsers and monitoring probes are rejected.** The client check applies to every URL, including
  the web pages below `/traveler` and `/servlet/traveler`.
- **Other mail apps are rejected**, for example native Android mail apps and Outlook.
- **Proxy and Domino on the same host:** NGINX binds the public address, so Domino HTTP must not
  listen on it. The example expects Domino on `127.0.0.1:443`.
- **The Domino certificate is not verified.** The connection to Domino is encrypted, but NGINX
  accepts any certificate. To verify it, enable the `proxy_ssl_` lines in `nginx.conf`. With a
  certificate from an internal CA, point `proxy_ssl_trusted_certificate` to that CA certificate.
- **Domino gets the checked path.** The trailing slash in `proxy_pass https://domino_https/;` makes
  NGINX forward the normalized path, the same one the URL check uses. Keep the slash.
- **Error pages:** if Domino cannot be reached, the image answers with its own error page.
- **Long connections:** read and send timeouts are one hour and buffering is off, for ActiveSync
  push.

## Logging

| Log                        | Content                            |
|----------------------------|------------------------------------|
| `logs/traveler-access.log` | All requests for the Traveler host |
| `logs/traveler-denied.log` | Requests answered with `403`       |
| `docker compose logs`      | Errors and warnings                |

The access and denied logs contain no query strings, cookies or authorization headers. NGINX error
log entries can contain the full request line, including the query string.

Each line shows `client`, `url_allowed` and `method_allowed`, so you can see which check rejected a
request. A `403` with all three checks passed comes from Domino (see `upstream_status`).
