# ADR-0001: K3s on a single EC2 instance instead of EKS

**Status:** Accepted · **Date:** 2026-08

## Context

NextFill needs a Kubernetes control plane. The obvious managed choice on AWS is
EKS. The workload is one exporter pod plus a monitoring stack, polling an
external portal every five minutes for a fleet in the tens of terminals.

## Decision

Run K3s on a single free-tier EC2 instance, provisioned by Terraform.

## Rationale

- **Cost.** EKS bills roughly $73/month for the control plane before any worker
  nodes. For a workload whose steady-state CPU is near zero, that is the entire
  budget spent on an idle API server. K3s costs nothing beyond the instance.
- **The workload has no availability requirement that HA would satisfy.** If
  the exporter is down for ten minutes, no ATM is affected — only the
  observation of it is delayed, and the freshness SLO explicitly budgets for
  this.
- **K3s is real Kubernetes.** Same API, same manifests, same kubectl. Migrating
  to EKS later requires no application changes, only a different
  `kubeconfig` and an ingress swap.
- **Operator-deployable.** This project is meant to be run by ATM operators,
  not platform teams. `terraform apply` is a bar they can clear; an EKS cluster
  with IRSA, managed node groups, and a VPC CNI is not.

## Consequences

**Accepted:**
- Single point of failure. Node loss means total monitoring loss until it is
  rebuilt. Mitigated by Terraform making rebuild a ten-minute operation, and by
  the fact that no cash is at risk from monitoring downtime — only visibility.
- No rolling updates without a gap. `strategy: Recreate` is used deliberately;
  see [ADR-0003](0003-single-worker.md).
- etcd on a single disk. Losing the volume loses cluster state, but not data —
  everything is declared in Git and Prometheus history is a nice-to-have.

**Rejected alternatives:**
- **EKS** — cost, and operational complexity disproportionate to the workload.
- **ECS/Fargate** — cheaper still, but the project's stated purpose includes
  demonstrating Kubernetes operations. Also worse for the self-host audience.
- **Lambda + CloudWatch** — genuinely the cheapest correct answer for a pure
  polling workload, and worth naming as such. Rejected because it does not
  produce a portable, self-hostable artifact and locks operators into AWS.

## Migration path to HA

If the fleet grows past a few hundred terminals or an operator wants HA:
1. Move Prometheus to Amazon Managed Prometheus, Grafana to Amazon Managed
   Grafana.
2. Move the exporter to EKS or ECS with the poll loop extracted into a
   scheduled job, so multiple replicas no longer conflict.
3. Externalize provider state to DynamoDB or Postgres.

Steps 2 and 3 are the real work; step 1 is configuration.
