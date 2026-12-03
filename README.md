# Highly Available Laptop Accessories Web App on AWS (ALB + 2 EC2, Multi-AZ)

A lightweight static web application ("TechGear" laptop accessories store) served by Nginx on **two EC2 instances in two Availability Zones**, behind an **internet-facing Application Load Balancer**. Users reach the app only through the ALB DNS name; the instances run in private subnets with no public IP.

- **Author:** Shahid Latif
- **Region:** `us-east-1` (N. Virginia)
- **Application URL (ALB DNS):** `http://laptop-alb-229536911.us-east-1.elb.amazonaws.com` *(deleted after assessment)*
- **Full report:** [docs/ALB_EC2_MultiAZ_Lab_Report.docx](docs/ALB_EC2_MultiAZ_Lab_Report.docx)

---

## Architecture

![Architecture](architecture/architecture.png)

```mermaid
flowchart TB
  U[User / Internet] --> ALB[ALB laptop-alb<br/>internet-facing, HTTP:80<br/>public subnets, SG alb-sg]
  ALB --> TG[Target group tg-laptop-shop<br/>HTTP:80, health check /health]
  TG --> E1[laptop-web-1 Nginx<br/>us-east-1a, private subnet]
  TG --> E2[laptop-web-2 Nginx<br/>us-east-1b, private subnet]
```

| Resource | Name / value |
|---|---|
| VPC | `laptop-vpc` (4 subnets: Public-subnets-01/02, Private-subnets-01/02) |
| Instances | `laptop-web-1` = Backend-1 (`us-east-1a`), `laptop-web-2` = Backend-2 (`us-east-1b`), t3.micro, Amazon Linux 2023, no public IP |
| Security groups | `alb-sg` (HTTP 80 from internet), `app-sg` (HTTP 80 from `alb-sg` only, no SSH) |
| Target group | `tg-laptop-shop`, HTTP:80, health check path `/health` |
| Load balancer | `laptop-alb`, internet-facing, IPv4, 2 AZs, listener HTTP:80 forwards to `tg-laptop-shop` |

## Repository structure

```
laptop-alb-lab/
├── README.md
├── user-data.sh                  # EC2 user data (set BACKEND_NAME per instance)
├── scripts/
│   ├── test-distribution.sh      # counts which backend answers N requests
│   └── test-failover.sh          # status counts every 10 s during a failure test
├── architecture/architecture.png
├── screenshots/                  # evidence referenced below
└── docs/ALB_EC2_MultiAZ_Lab_Report.docx
```

## Prerequisites, cost and approval

- AWS account with EC2, VPC and ELB permissions.
- **Get instructor/budget approval first.** The ALB and EC2 instances are billed while running, and private subnets need outbound access for package installation (for example a NAT gateway, which is also billed).
- Tag all resources `Project=laptop-alb-lab` for easy cleanup.
- Use test data only. Do not commit keys, credentials or real user data (see `.gitignore`).

## Deployment steps

1. **VPC** — Create `laptop-vpc` (10.0.0.0/16) with 2 AZs, one public and one private subnet per AZ. Public route table: `0.0.0.0/0` to the Internet Gateway. Private route table provides outbound access for package installs.
2. **Administrative access** — No SSH and no key pair. Attach an IAM instance profile with `AmazonSSMManagedInstanceCore` and connect via **Systems Manager Session Manager**.
3. **Security groups** (in `laptop-vpc`)
   - `alb-sg`: inbound HTTP 80 from `0.0.0.0/0`.
   - `app-sg`: inbound HTTP 80 with **source = `alb-sg`** (a security group, not a CIDR). No other inbound rules.
4. **EC2 instances** — Launch `laptop-web-1` (Private-subnets-01, `us-east-1a`) and `laptop-web-2` (Private-subnets-02, `us-east-1b`): Amazon Linux 2023, t3.micro, auto-assign public IP **disabled**, `app-sg`, IMDSv2 required. Paste [`user-data.sh`](user-data.sh) as user data, with `BACKEND_NAME="Backend-1"` on the first and `"Backend-2"` on the second instance.
5. **Target group** — `tg-laptop-shop`: instances, HTTP:80, health check path `/health`, healthy threshold 2, unhealthy threshold 2, timeout 5 s, interval 10 s, success code 200. Register both instances on port 80.
6. **Application Load Balancer** — `laptop-alb`: internet-facing, IPv4, `laptop-vpc`, both AZs with the **public** subnets, security group `alb-sg`, listener HTTP:80 forwarding to `tg-laptop-shop`.
7. Wait for the ALB to become **Active** and copy its DNS name.

## Validation

```bash
ALB=<ALB-DNS-NAME>
./scripts/test-distribution.sh $ALB 20     # expect about 10 / 10 across both backends
./scripts/test-failover.sh $ALB 12         # run while stopping nginx on one backend
```

Failure test: on `laptop-web-2` (Session Manager) run `sudo systemctl stop nginx`, watch the Targets tab and the script output, then restore with `sudo systemctl start nginx`.

## Test results

| # | Action | Expected | Observed |
|---|---|---|---|
| T1 | ALB just created, no healthy target | Errors until a target passes | 20/20 requests returned 503 |
| T2 | Only Backend-1 healthy | All traffic to Backend-1 | 20/20 to Backend-1 |
| T3 | Both targets healthy, 20 requests | About 50/50 split | 10 Backend-1 / 10 Backend-2 |
| T4 | Stop Nginx on Backend-2, 20 requests | Errors until detection (about 20 s) | 10 x 200 and 10 x 502 |
| T5 | Loop: 10 requests every 10 s after stop | 502s until target marked unhealthy | About 5 x 200 / 5 x 502 per round in the first 25 s (4/6, 6/4, 5/5); a later 12-round run shows 10 x 200 in every round |
| T6 | Start Nginx on Backend-2 | Healthy again, traffic to both | 10 Backend-1 / 10 Backend-2 |

## Health-check explanation

| Setting | Value | Meaning |
|---|---|---|
| Path | `/health` | Dedicated lightweight endpoint (static file), independent of the main page |
| Interval | 10 s | The ALB probes each target every 10 seconds |
| Timeout | 5 s | No reply within 5 s counts as a failure |
| Success codes | 200 | Only HTTP 200 is healthy |
| Unhealthy threshold | 2 | Two consecutive failures remove the target from routing |
| Healthy threshold | 2 | Two consecutive successes return it to routing |

**Observed behavior.** When Nginx stopped on Backend-2, requests sent during the detection window returned **502**, because the target was still considered healthy. Detection time is about *interval x unhealthy threshold* (about 20 s here); after that the ALB sends traffic only to Backend-1. The same logic explains the earlier **503** (no healthy target at all) and the Backend-1-only result while Backend-2 failed its checks because the `/health` file did not exist yet. Shorter intervals/thresholds detect failures faster but add health-check traffic and a risk of flapping.

## Troubleshooting notes

- First `curl localhost/health` failed and `nginx.service` was not found: the user-data install had not completed. The user data was read back from IMDSv2 and re-run; the script now retries `dnf install` until it succeeds.
- Backend-2 was unhealthy until `/usr/share/nginx/html/health` was created. Writing there needs root (`sudo tee`), otherwise the write fails with *Permission denied*.

## Evidence (screenshots)

| | |
|---|---|
| VPC, subnets, route tables | ![](screenshots/01-vpc-subnets-route-tables.png) |
| `alb-sg` inbound rule | ![](screenshots/02-alb-sg-inbound.png) |
| `app-sg` inbound rule | ![](screenshots/03-app-sg-inbound.png) |
| EC2 instances in two AZs (no public IPv4 DNS) | ![](screenshots/04-ec2-instances-two-azs.png) |
| Health check settings (web-1 / web-2) | ![](screenshots/06-healthcheck-settings-web1.png) ![](screenshots/07-healthcheck-settings-web2.png) |
| ALB listener | ![](screenshots/08-alb-listener.png) |
| App via ALB DNS: Backend-1 / Backend-2 | ![](screenshots/09-app-via-alb-backend1.png) ![](screenshots/10-app-via-alb-backend2.png) |
| 503 then Backend-1 only | ![](screenshots/11-503-then-backend1-only.png) |
| 10 / 10 traffic split | ![](screenshots/12-traffic-split-10-10.png) |
| Failure window (502) | ![](screenshots/13-failure-window-502.png) ![](screenshots/15-failure-loop-detection-window.png) |
| Later loop, all 200 | ![](screenshots/16-loop-all-200.png) |
| Recovery 10 / 10 | ![](screenshots/14-recovery-10-10.png) |
| user-data re-run (troubleshooting) | ![](screenshots/05-troubleshooting-userdata-rerun.png) |

> Screenshots 05, 11–14 are terminal captures re-rendered from the session logs.

## Security notes

- Instances are in **private subnets with no public IPv4 address**.
- App port 80 is allowed **only from `alb-sg`**, never `0.0.0.0/0`.
- **No SSH rule exists.** Administration uses Session Manager.
- IMDSv2 is required. Test data only; no secrets in this repository.

## Cleanup (in this order)

1. Delete the ALB `laptop-alb` (listeners go with it).
2. Delete the target group `tg-laptop-shop`.
3. Terminate both EC2 instances.
4. Delete security groups: `app-sg` first, then `alb-sg`.
5. Delete the NAT gateway and release its Elastic IP, if one was created.
6. Delete the VPC `laptop-vpc` (subnets, route tables, IGW).
7. Check Billing / Cost Explorer to confirm nothing is still running.

## Acceptance criteria

| Criterion | Status |
|---|---|
| Two instances in different Availability Zones | Met (`us-east-1a`, `us-east-1b`) |
| ALB internet-facing across two AZs | Met |
| Both targets healthy; ALB DNS serves the app | Met |
| App traffic accepted only from the ALB security group | Met (app-sg rule source = alb-sg) |
| Unhealthy-target scenario demonstrated and explained | Demonstrated (502 window, later all-200 run) |

## Optional challenges (not implemented)

- Auto Scaling (min 2, max 3, ELB health checks, CPU target tracking) with instructor approval.
- HTTPS with an ACM certificate on an ALB `443` listener and an HTTP-to-HTTPS redirect.
