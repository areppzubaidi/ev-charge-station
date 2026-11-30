# EV Charging Station — Terraform on AWS, Ansible on the instances

A three-tier deployment of a small static site, built to practise the part that tutorials usually skip:
letting the infrastructure replace itself and letting configuration management configure the
replacement.

**Live shape:** internet → Application Load Balancer → auto scaling group (2–4 instances) → nginx
serving the site. Terraform owns everything above the operating system; Ansible owns everything below it.

```
                    ┌──────────────────────────────┐
   internet :80 ───▶│  Application Load Balancer   │
                    │  public subnets, us-east-1a/b│
                    └──────────────┬───────────────┘
                                   │ :80, from the ALB security group only
                    ┌──────────────▼───────────────┐
                    │  Auto Scaling Group  2 → 4   │
                    │  launch template · IAM role  │
                    │  ┌─────────┐   ┌─────────┐   │
                    │  │ nginx   │   │ nginx   │   │  ← Ansible installs and enables nginx
                    │  └─────────┘   └─────────┘   │    on every instance that replaces one
                    └──────────────────────────────┘
                                   │
                            S3 bucket (site artifacts)
```

## What it actually creates

```
networking.tf    VPC 10.0.0.0/16 · subnet 10.0.1.0/24 in us-east-1a · subnet 10.0.2.0/24 in us-east-1b
                 internet gateway · public route table · two associations          (7 resources)
security.tf      ALB security group:  :80 from 0.0.0.0/0   ← the only public entry point
                 EC2 security group:  :80 from the ALB security group
                                      :22 from ${var.my_ip}/32                        (2 resources)
alb_asg.tf       Application Load Balancer · listener · target group
                 auto scaling group: min 2 · desired 2 · max 4                    (4 resources)
iam.tf           IAM role · instance profile · policy attachment                 (3 resources)
launch_template  image, t2.micro, security groups, user data                      (1 resource)
s3.tf            artifact bucket · logs bucket · random suffix                    (3 resources)

                 ── 20 resources in total, counted with: grep -c '^resource' terraform/*.tf
```

Two deliberate choices worth naming, because most tutorials get them wrong:

1. **The instances are only reachable from the load balancer.** The instance security group accepts
   HTTP from the ALB's security group by reference, not from `0.0.0.0/0`. The only thing exposed to the
   internet is the load balancer.
2. **SSH is restricted to one address**, `var.my_ip/32`, rather than open to the world.

## Deploy

```bash
# 1 — infrastructure
cd terraform
terraform init
terraform plan  -var="my_ip=$(curl -s https://checkip.amazonaws.com)"
terraform apply -var="my_ip=$(curl -s https://checkip.amazonaws.com)"
```

`my_ip` has **no default on purpose** — passing it explicitly is the only way to be sure the SSH rule
points at the machine you are actually on. The variable validates the format, so a CIDR suffix or a
hostname fails at plan time rather than creating a rule that silently does not match.

# 2 — configuration (dynamic inventory: finds instances by tag, not by IP)
cd ../ansible
ansible-playbook playbook.yml
```

Ansible uses the `aws_ec2` inventory plugin, filtered on the instance tag and state, with
`ansible_host` composed from each instance's public IP. No inventory file to keep in sync, and no
stale IP after a scaling event.

## CI

`.github/workflows/deploy.yml` runs on every push to `main`:

```
1  build the Docker image
2  run it on localhost:8080 and curl it      ← fails here, before AWS credentials are used
3  configure AWS credentials from repository secrets
4  push the artifact to S3 and refresh the instances
```

The smoke test sits deliberately before the credential step: a broken image should cost nothing.

## Cost, and how to stop paying for it

While running, this is a load balancer plus a minimum of two instances — the load balancer alone is
roughly 16 USD/month, and two t2.micro instances are free-tier eligible for the first year. **It is not free tier.**

```bash
cd terraform
terraform destroy -var="my_ip=$(curl -s https://checkip.amazonaws.com)"
```

## Requirements

```
terraform >= 1.5      AWS provider ~> 5.0
ansible-core >= 2.14  amazon.aws collection (for the aws_ec2 inventory plugin)
AWS credentials       with permission to create VPC, EC2, ELB, IAM and S3 resources
```

## What I would change next

- the state file is local; moving it to S3 with DynamoDB locking is the next step before this is
  shared with anyone else
- HTTPS on the listener, with the certificate in ACM and HTTP redirecting to it
- the instances are in public subnets for simplicity; a private subnet plus NAT gateway is the
  production shape, at roughly 32 USD/month more
