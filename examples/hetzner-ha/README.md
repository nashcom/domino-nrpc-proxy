# Building a highly available Domino infrastructure with Hetzner Cloud and NGINX

A highly available Domino infrastructure requires more than just multiple Domino servers. We also need a highly available network entry point, flexible application routing, appropriate security controls and a way to monitor incoming connections.

Hetzner Cloud provides an interesting and cost-effective platform for building such an infrastructure.

Instead of relying entirely on the application-level functionality of a managed load balancer, we can combine the Hetzner Cloud Load Balancer with our own NGINX infrastructure.

This gives us the best of both worlds: managed network availability and full control over application delivery.

## In short

- The **Hetzner Load Balancer** is the public entry point. It only forwards TCP connections
- Two **NGINX servers** do TLS, routing and logging
- **PROXY protocol** hands the client IP address from the load balancer to NGINX
- If a server fails, new connections go to the other one

![Architecture: Hetzner load balancer, two NGINX servers and two Domino servers](hetzner-loadbalancer-setup.svg)

Each NGINX server can reach both Domino servers.

Next steps: [Try it on your own machine](#try-it-on-your-own-machine) or [Set it up on Hetzner](#set-it-up-on-hetzner).

## Combining Layer 4 and Layer 7 load balancing

The Hetzner Cloud Load Balancer provides a relatively inexpensive, highly available network entry point. However, its application-level load-balancing capabilities are relatively restrictive.

Instead of using Hetzner as an HTTPS reverse proxy, we use its Layer 4 TCP stream load-balancing functionality and implement application-level routing on our own NGINX servers.

This gives us a number of advantages:

- Full control over TLS termination and encryption
- TLS private keys remain on our own servers
- Support for modern cryptographic algorithms, including ECDSA certificates and post-quantum key exchange
- HTTPS re-encryption between NGINX and Domino
- Preservation of the original client IP address using PROXY protocol
- Flexible hostname and URL-based routing
- Protocol-specific session affinity and failover strategies
- Independent NGINX and OpenSSL update cycles
- Centralized network security and observability

Hetzner provides network availability. We retain control over security and application delivery.

## Separating the proxy and application layers

The NGINX instances can run on ARM-based cloud servers, independently of the Intel-based Domino servers.

ARM is an interesting option for network infrastructure because of its resource efficiency and potentially better CPU performance at the same price point.

The Nash!Com NGINX container image supports both ARM64 and x86-64, giving customers the flexibility to choose either architecture.

Separating the proxy layer from the Domino application servers also allows us to independently scale, maintain and update both layers.

Using the Nash!Com NGINX container image simplifies deployment and ongoing operations. The container already supports automatic configuration updates and certificate downloads.

Both NGINX instances can use identical configurations.

The architecture can be distributed across two Hetzner data center parks:

- FSN1 – Falkenstein
- NBG1 – Nuremberg

All communication between the load balancer, NGINX instances and Domino servers takes place over the private cloud network.

## Making better use of load balancer services

The entry-level Hetzner Cloud Load Balancer supports up to five service listeners.

Although an HTTPS listener can be configured with multiple certificates, all requests share the same backend target pool and service configuration.

Adding certificates does not provide additional independent application routing capabilities.

By using TCP stream load balancing instead, we can multiplex virtually unlimited HTTPS virtual hosts over a single listener on port 443.

Our own NGINX instances handle:

- SNI and certificate selection
- TLS termination
- Virtual host configuration
- Hostname and URL-based routing
- Individual backend server groups
- Session affinity
- Application-specific failover

A possible service configuration on the Hetzner load balancer looks like this:

| Protocol | Public port | NGINX port | Load balancer mode |
|----------|------------:|-----------:|--------------------|
| HTTP     |          80 |       2080 | TCP                |
| HTTPS    |         443 |       2443 | TCP                |
| NRPC     |        1352 |       2352 | TCP                |

This leaves two additional service listeners available for other protocols.

There is no fixed Hetzner-imposed limit on the number of virtual hosts we can implement behind these TCP listeners.

## Keeping control over encrypted traffic

The Hetzner load balancer does not terminate TLS in this architecture. Encrypted traffic is forwarded to our NGINX instances.

For HTTPS, TLS termination takes place on NGINX, and traffic is re-encrypted for communication with the Domino backend servers over the private cloud network.

This reduces the cryptographic trust boundary and gives us full control over certificates, TLS policies and the lifecycle of the cryptographic components.

We can independently decide which versions of NGINX and OpenSSL to use and which cryptographic algorithms to enable.

This is particularly interesting when adopting new cryptographic technologies, such as hybrid post-quantum key exchange.

We do not have to wait for the managed load balancer to support new TLS functionality.

## Understanding TCP connection affinity

There is an important difference between Layer 4 and Layer 7 load balancing.

A TCP load balancer selects a backend when establishing a TCP connection. All subsequent traffic on that connection is forwarded to the same backend.

An HTTP load balancer can make an independent routing decision for each HTTP request, even when multiple requests use the same frontend connection.

We can demonstrate this difference using curl and the whoami container.

The following command runs against the real Hetzner setup. It sends ten HTTP requests using a single connection:

```bash
curl -s -w 'Connection: %{conn_id}, New: %{num_connects}\n' 'https://lb.nashcom.de/whoami?test=[1-10]' | grep -E 'IP: 10\.0\.0\.|Connection:'
```

In our test environment, all ten requests reached the same NGINX instance:

```text
IP: 10.0.0.2
Connection: 0, New: 1
IP: 10.0.0.2
Connection: 0, New: 0
IP: 10.0.0.2
Connection: 0, New: 0
...
```

We configured an additional HTTPS service on the Hetzner load balancer on port 8443 for comparison.

```bash
curl -s -w 'Connection: %{conn_id}, New: %{num_connects}\n' 'https://lb.nashcom.de:8443/whoami?test=[1-10]' | grep -E 'IP: 10\.0\.0\.|Connection:'
```

Although curl continued to use the same frontend connection, the requests were distributed across both NGINX instances.

```text
IP: 10.0.0.3
Connection: 0, New: 1
IP: 10.0.0.2
Connection: 0, New: 0
IP: 10.0.0.3
Connection: 0, New: 0
...
```

This demonstrates the difference between TCP connection-level load balancing and HTTP request-level load balancing.

With our TCP-based architecture, the Hetzner load balancer provides connection affinity, while we control application-level routing and session affinity on NGINX.

An established TCP connection cannot be transparently moved to another server if a proxy or backend fails. Failover applies to new connections or requests that can safely be retried.

## Preserving the original client IP address

When using a TCP load balancer, the receiving NGINX instance normally sees the IP address of the load balancer instead of the original client IP address.

This is where PROXY protocol comes into play.

PROXY protocol transmits the original connection information at the beginning of each TCP connection, before the actual application data or TLS handshake.

It is independent of the application protocol and can therefore be used for HTTPS, NRPC, SMTP and other TCP-based services.

The Hetzner load balancer adds the PROXY protocol header when establishing the connection to NGINX.

NGINX processes this header before processing the actual application traffic.

For HTTPS, the basic NGINX configuration looks like this:

```nginx
    listen 2443 ssl proxy_protocol;

    set_real_ip_from 10.0.0.5;
    real_ip_header proxy_protocol;
```

The IP address 10.0.0.5 is the private IP address of the load balancer in our test environment.

NGINX can now use the original client IP address for logging, access restrictions and forwarding the address to the application.

## Securing the PROXY protocol listeners

PROXY protocol does not authenticate the supplied client IP address.

We must therefore ensure that only trusted systems can connect to our PROXY protocol listeners.

We implement this at two levels:

- NGINX trusts client address information only from the load balancer.
- The Linux firewall restricts incoming connections to the load balancer's private IP address and network interface.

In our Ubuntu-based environment, the private network interface is ens10.

```bash
sudo ufw allow in on ens10 proto tcp from 10.0.0.5 to any port 2080
sudo ufw allow in on ens10 proto tcp from 10.0.0.5 to any port 2443
sudo ufw allow in on ens10 proto tcp from 10.0.0.5 to any port 2352
```

The corresponding ports do not need to be accessible over the public network.

For local testing, we can additionally configure NGINX to trust connections originating from localhost.

## Does Domino need the original client IP address?

The answer depends on the application protocol.

We should distinguish between situations where the application needs the original client IP address to make security decisions and situations where the address is primarily required for logging and monitoring.

### HTTP and HTTPS

For HTTP, the original client IP address is relevant for authentication-related security controls, including IP-based lockout.

NGINX can forward the original address to Domino using standard HTTP headers.

```nginx
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $remote_addr;
```

By replacing the incoming X-Forwarded-For header rather than blindly appending to it, we avoid trusting client-supplied address information.

Domino must be configured to use the forwarded client IP information, and direct access that could bypass the trusted proxy should be restricted.

### SMTP

For SMTP, the original client IP address is particularly important for anti-spam decisions.

DNS blocklist checks, IP reputation and other connection-based anti-spam mechanisms depend on knowing the actual connecting SMTP server.

Unlike HTTP, SMTP does not have an X-Forwarded-For header. However, there is an SMTP extension called XCLIENT.

Both a dedicated SMTP proxy and the NGINX mail proxy module can be used to communicate client information using XCLIENT in a suitable SMTP proxy configuration.

While Domino does not support XCLIENT, SpamGeek does.

This allows us to preserve the original client IP address for anti-spam processing without introducing complex network-level transparent proxying.

XCLIENT must only be accepted from explicitly trusted SMTP proxies.

### NRPC

For NRPC, the situation is different.

Authentication and authorization are primarily based on the Notes identity. Domino generally does not require the original client IP address for the same type of security decisions that are relevant for HTTP and SMTP.

We can perform network-level logging and access restrictions directly on NGINX.

There are technical possibilities to preserve the original client IP address at the TCP socket level using transparent proxying and Linux policy routing.

However, this introduces additional network complexity and requires additional Linux capabilities.

For our architecture, there is generally no compelling reason to introduce this complexity.

| Protocol   | Why the original IP matters                          | Solution              |
|------------|------------------------------------------------------|-----------------------|
| HTTP/HTTPS | Authentication-related security and IP-based lockout | X-Forwarded-For       |
| SMTP       | Anti-spam and IP reputation                          | XCLIENT with SpamGeek |
| NRPC       | Network-level security and observability             | NGINX stream logging  |

Preserve the original client IP address where it matters. Log it centrally where that is sufficient.

## Application-specific backend routing and failover

Both NGINX instances can use the same configuration, independently of their physical location.

We can define different preferred Domino servers for different application services.

For example, one Domino server could be the preferred backend for Notes and Verse, while the other server could be the preferred backend for Traveler.

```nginx
    upstream domino_https {
        zone domino_https 64k;
        server 10.0.0.2:443 max_fails=1 fail_timeout=10s;
        server 10.0.0.3:443 max_fails=1 fail_timeout=10s backup;
        keepalive 16;
    }

    upstream domino_http {
        zone domino_http 64k;
        server 10.0.0.2:80 max_fails=1 fail_timeout=10s;
        server 10.0.0.3:80 max_fails=1 fail_timeout=10s backup;
        keepalive 16;
    }

    upstream domino_traveler {
        zone domino_traveler 64k;
        server 10.0.0.3:443 max_fails=1 fail_timeout=10s;
        server 10.0.0.2:443 max_fails=1 fail_timeout=10s backup;
        keepalive 16;
    }
```

A `location` block selects which group of servers is used. Requests for Traveler go to `domino_traveler`, everything else to `domino_https`:

```nginx
        location /traveler {
            proxy_pass https://domino_traveler;
        }

        location / {
            proxy_pass https://domino_https;
        }
```

The routing decision is independent of which NGINX instance receives the incoming connection.

This allows us to distribute the application workload across both Domino servers while maintaining predictable preferred backend selection.

NGINX can handle backend connection failures independently of the Hetzner load balancer.

For HTTPS upstream connections, we also need to configure backend certificate verification and the appropriate TLS server name. The example configuration sets the server name, but does not verify the backend certificate yet.

Application-level high availability still requires the corresponding Domino and Traveler configurations. Network-level failover alone does not provide application session continuity.

## Centralized network security and observability

NGINX provides an excellent opportunity to implement centralized network-level security and observability.

Because we have the original client IP address available through PROXY protocol, we can generate detailed structured logs for both HTTP and TCP stream connections.

For NRPC, we can log information such as:

- Original client IP address
- Selected Domino backend
- Upstream connection establishment time
- Connection duration
- Transferred bytes
- Connection status and upstream failures

An OpenTelemetry Collector can ingest these structured logs, enrich them with infrastructure metadata and forward them to a centralized observability platform.

This gives us consistent monitoring across both NGINX instances without requiring additional functionality in Domino.

One consideration for long-running NRPC connections is that standard NGINX stream access logs are written when a connection closes. Additional monitoring is required if we want real-time visibility into active connections.

## Try it on your own machine

We do not need a Hetzner Cloud account or a Domino server to try this. Everything runs with Docker Compose on a single Linux machine or notebook with WSL.

### What runs

| Container    | Stands for            |
|--------------|-----------------------|
| loadbalancer | Hetzner Load Balancer |
| nginx1       | First NGINX server    |
| nginx2       | Second NGINX server   |
| backend1     | First Domino server   |
| backend2     | Second Domino server  |

The Domino servers are replaced by [whoami](https://hub.docker.com/r/traefik/whoami), a small web server which shows its name and the request it received.

`docker compose ps` lists some more small `whoami` containers. They are helpers, for example for a second port of a server.

The NGINX configuration of both proxies is [nginx.conf](nginx.conf). The load balancer uses the short [loadbalancer.conf](loadbalancer.conf).

### Requirements

- Linux or WSL with Docker Compose and `curl`
- The network `10.0.0.0/24` must not be in use. Do not run this on the real Hetzner servers
- The ports 8080, 8443 and 11352 must be free

### Start

```bash
bash setup.sh
docker compose up -d
```

`setup.sh` creates the test certificates. It only needs to run once.

### Try it

Which server answers:

```bash
curl -s --cacert tls/trust.pem https://localhost:8443/
```

The line `Name:` shows the server, here `domino1`. For Traveler the other server is preferred:

```bash
curl -s --cacert tls/trust.pem https://localhost:8443/traveler
```

Which NGINX server took the request:

```bash
curl -s --cacert tls/trust.pem https://localhost:8443/whoami
```

### Client IP address

On your own machine NGINX reports the client as `10.0.0.1`, not `127.0.0.1`. Docker forwards the connection into its own network, so it arrives from the Docker gateway. On Hetzner you see the real client address.

We can send the PROXY protocol header with curl, the same way the load balancer does:

```bash
docker compose exec nginx1 curl -s --cacert /tls/trust.pem --haproxy-protocol --haproxy-clientip 8.8.8.8 --resolve localhost:2443:127.0.0.1 https://localhost:2443/whoami
```

The answer contains the address we sent:

```text
X-Forwarded-For: 8.8.8.8
X-Real-Ip: 8.8.8.8
```

The script `showip.sh` prints the complete `whoami` answer for both cases, with and without a chosen address:

```bash
sh showip.sh
sh showip.sh 192.0.2.10
```

### Failover

Stop the first Domino server and ask again. The answer now comes from `domino2`:

```bash
docker compose stop backend1-http backend1
curl -s --cacert tls/trust.pem https://localhost:8443/
docker compose start
```

The same works for an NGINX server:

```bash
docker compose stop nginx1-whoami nginx1-nrpc nginx1
curl -s --cacert tls/trust.pem https://localhost:8443/whoami
docker compose start
```

NGINX notices a failed server when a connection to it fails. The Hetzner Load Balancer also checks its targets actively.

### Run all checks

```bash
sh test.sh
```

The script checks routing, load balancing, the client IP address, both certificates and failover. Each line shows `[ PASS ]` or `[ FAIL ]`.

### Stop

```bash
docker compose down
```

### Certificates

`setup.sh` creates two test certificate authorities, one for classic ECDSA and one for the post-quantum algorithm ML-DSA. Each signs a server certificate. NGINX offers both, and the client gets the one it supports.

The certificates are for `localhost`. For another name:

```bash
SIM_HOSTNAME=lb.example.com bash setup.sh
docker compose up -d --force-recreate
```

These certificates are for testing only.

## Set it up on Hetzner

### 1. Private network

Create a private network and connect the load balancer and all servers to it. The example configuration uses these addresses:

| System          | Private address |
|-----------------|-----------------|
| Load balancer   | 10.0.0.5        |
| Domino server 1 | 10.0.0.2        |
| Domino server 2 | 10.0.0.3        |

If your addresses differ, change them in [nginx.conf](nginx.conf).

### 2. Load balancer

In the Hetzner Cloud Console, open your project, select **Load Balancers** and then **Create Load Balancer**.

| Field     | What to choose                                                         |
|-----------|------------------------------------------------------------------------|
| Location  | A location in the same network zone as the servers, for example `fsn1` |
| Type      | `LB11`, the smallest type, is enough to start                          |
| Network   | Your private network                                                   |
| Targets   | Both NGINX servers, with their **private IP**                          |
| Services  | The three services below                                               |
| Algorithm | Round Robin                                                            |
| Name      | Any name, for example `domino-lb`                                      |

The services:

| Protocol | Source port | Destination port | Used for |
|----------|------------:|-----------------:|----------|
| TCP      |          80 |             2080 | HTTP     |
| TCP      |         443 |             2443 | HTTPS    |
| TCP      |        1352 |             2352 | NRPC     |

For **each** service, open the advanced settings with the pencil icon and switch on **Proxy Protocol**.

All three NGINX ports expect the PROXY protocol header. A service without it does not work.

After you have created the load balancer:

- Note its private IP address. If it is not `10.0.0.5`, replace `10.0.0.5` in `nginx.conf` and in the firewall rules
- Note its public IP addresses, and point your host name in DNS to them

The targets can only become healthy when NGINX is running, see step 6.

### 3. Firewall

Allow the three NGINX ports only from the load balancer. See [Securing the PROXY protocol listeners](#securing-the-proxy-protocol-listeners).

### 4. Certificates

Put these files into a `tls` directory on each NGINX server:

| File                             | Content                                 |
|----------------------------------|-----------------------------------------|
| `tls.crt`, `tls.key`             | Your server certificate and key         |
| `tls-mldsa.crt`, `tls-mldsa.key` | Post-quantum ML-DSA certificate and key |

Without an ML-DSA certificate, remove the two `tls-mldsa` lines from `nginx.conf`. Public certificate authorities do not issue them for this use yet.

Do not use the certificates created by `setup.sh`. They are for testing only.

### 5. NRPC and /whoami

The example `nginx.conf` sends NRPC to `127.0.0.1:1352`. This expects Domino on the same server as NGINX. If Domino runs on separate servers, change this line to the Domino address.

The `/whoami` location expects a `whoami` service on `127.0.0.1:8087`. It is only needed for testing and can be removed.

### 6. Start NGINX

On each NGINX server, create a `compose.yml` next to `nginx.conf`:

```yaml
services:

  nginx-lb:
    container_name: nginx-lb
    image: ghcr.io/nashcom/domino-nrpc-proxy:latest
    hostname: lb.example.com
    restart: always
    network_mode: host

    volumes:
      - ./nginx.conf:/run/config/nginx/nginx.conf:ro
      - ./logs:/logs
      - ./tls:/tls:ro
```

The container runs as user 1000. That user must be able to read the files in `tls` and to write to `logs`.

```bash
docker compose up -d
docker compose logs
```

### 7. Check the load balancer

1. In the console, both targets must be shown as healthy for all three services.
2. From a computer outside Hetzner, open `https://lb.example.com/` with your own host name.
3. On the NGINX servers, look at `logs/access.log`. It must show the public address of that computer, not `10.0.0.5`.

If the log shows `10.0.0.5`, check the `set_real_ip_from` lines in `nginx.conf`. If there is no answer at all, check that Proxy Protocol is switched on and that the firewall allows the load balancer.

## Conclusion

Combining a managed Layer 4 load balancer with customer-controlled NGINX instances provides a flexible foundation for building highly available application infrastructure.

We benefit from the managed network availability provided by Hetzner while retaining control over TLS, certificates, application routing, security policies and observability.

We can independently update and scale the individual infrastructure layers and introduce new technologies without being restricted by the application-level functionality of the managed load balancer.

And we can build this infrastructure without requiring any changes to Domino itself.

Sometimes the best way to use a managed service is to deliberately use less of its functionality.
