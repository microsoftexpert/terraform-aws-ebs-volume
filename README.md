# 🟧 AWS **EBS Volume** Terraform Module

> **Provisions a secure-by-default Amazon EBS volume together with its optional instance attachment(s) and an optional point-in-time snapshot — an always-encrypted gp3 data disk and its lifecycle from one module call.** Built for the AWS provider **v6.x**.

[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.12-7B42BC)](https://www.terraform.io)
[![aws](https://img.shields.io/badge/aws-6.x-FF9900)](https://registry.terraform.io/providers/hashicorp/aws/latest)
[![module](https://img.shields.io/badge/module-v1.0.0-1F6FEB)](#)
[![type](https://img.shields.io/badge/type-composite-8957E5)](#)
[![resources](https://img.shields.io/badge/resources-3-2E7D32)](#)

---

## 🧩 Overview

- 💽 **One volume, fully wired.** Creates `aws_ebs_volume` plus everything directly coupled to it: optional `aws_volume_attachment`(s) to a target instance and an optional one-shot `aws_ebs_snapshot`.
- 🔐 **Encryption is non-negotiable.** `encrypted = true` is hardcoded — there is **no opt-out**. Supply `kms_key_arn` for a customer-managed CMK, or leave it null for the AWS-managed `aws/ebs` key.
- ⚡ **gp3 by default.** Defaults to `gp3` (better baseline price/performance than the provider's `gp2` default); `iops` and `throughput` are tunable where the type allows.
- 🔗 **AZ-aware attachments.** Attach the volume to one instance (or several with Multi-Attach on io1/io2) via a stable-keyed `map(object(...))`; the target must live in the volume's Availability Zone.
- 📸 **Recovery points on tap.** Take an optional point-in-time snapshot, and/or opt into a `final_snapshot` taken automatically just before the volume is destroyed.
- 🏷️ **Tags everywhere.** `var.tags` flows to the volume and the snapshot and merges with provider `default_tags`; the merged set is surfaced as `tags_all`.

> 💡 **Why it matters:** an unencrypted data volume is one of the largest avoidable blast radii in a regulated estate. This module makes encryption structural (not a default that can be flipped off) so PII-bearing disks are privacy-regulation-aligned by construction.

---

## ❤️ Support this project

If these Terraform modules have been helpful to you or your organization, I'd appreciate your support in any of the following ways:

- ⭐ **Star this repository** to help others discover this Terraform module.
- 🤝 **Connect with me on LinkedIn:** [linkedin.com/in/microsoftexpert](https://www.linkedin.com/in/microsoftexpert)
- ☕ **Buy me a coffee:** [buymeacoffee.com/microsoftexpert](https://buymeacoffee.com/microsoftexpert)

Whether it's a star, a professional connection, or a coffee, every gesture helps keep these modules actively maintained and continually improving. Thank you for being part of the community!

---

## 🗺️ Where this fits in the family

`terraform-aws-ebs-volume` is a **compute data-plane module** — it consumes an AZ from networking, a CMK from KMS, and an instance id from compute, and feeds backup/observability downstream.

```mermaid
flowchart LR
 vpc["terraform-aws-vpc<br/>subnet AZ"]
 kms["terraform-aws-kms<br/>CMK arn"]
 ec2["terraform-aws-ec2-instance<br/>instance id"]
 ebs["terraform-aws-ebs-volume"]
 backup["terraform-aws-backup<br/>vault / plan / selection"]
 cw["terraform-aws-cloudwatch-log-group<br/>+ EBS metrics"]

 vpc -->|"availability_zone"| ebs
 kms -->|"kms_key_arn"| ebs
 ec2 -->|"instance_id (attachment)"| ebs
 ebs -->|"volume arn (selection)"| backup
 ebs -->|"volume id (metrics)"| cw

 style ebs fill:#FF9900,color:#fff,stroke:#cc7a00,stroke-width:2px
```

---

## 🧬 What this module builds

```mermaid
flowchart TD
 subgraph mod["terraform-aws-ebs-volume"]
 vol["aws_ebs_volume.this<br/>(keystone)<br/>encrypted · gp3 · AZ-pinned"]
 att["aws_volume_attachment.this<br/>for_each attachments"]
 snap["aws_ebs_snapshot.this<br/>optional, guarded for_each"]
 end

 vol --> att
 vol --> snap

 style vol fill:#FF9900,color:#fff,stroke:#cc7a00,stroke-width:2px
 style att stroke-dasharray: 5 5
 style snap stroke-dasharray: 5 5
```

| Resource | Count | Created when |
|---|---|---|
| `aws_ebs_volume.this` | 1 | always (keystone) |
| `aws_volume_attachment.this` | 0..N | one per `attachments` entry (>1 requires Multi-Attach) |
| `aws_ebs_snapshot.this` | 0 or 1 | `snapshot != null` |

---

## ✅ Provider / Versions

| Requirement | Version |
|---|---|
| Terraform | `>= 1.12.0` |
| `hashicorp/aws` | `>= 6.0, < 7.0` |

The module declares only a `required_providers` block (`providers.tf`) and inherits the configured provider. There is **no `provider {}` block** and **no credential variable** — credentials resolve through the standard AWS chain at the root/pipeline level (env vars → SSO/shared credentials → `assume_role` → instance profile / IRSA → OIDC web identity).

---

## 🔑 Required IAM Permissions

Least-privilege actions the **Terraform execution identity** needs to manage this module.

| Action | Required for | Notes |
|---|---|---|
| `ec2:CreateVolume`, `ec2:DeleteVolume` | Volume lifecycle | Core create/destroy |
| `ec2:DescribeVolumes`, `ec2:DescribeVolumeAttribute` | Read / refresh / plan | Read-only |
| `ec2:ModifyVolume`, `ec2:ModifyVolumeAttribute` | In-place resize / type / IOPS / throughput | Elastic Volumes; 6-hour cooldown between modifications |
| `ec2:AttachVolume`, `ec2:DetachVolume`, `ec2:DescribeVolumeStatus` | Optional attachment(s) | Only when `attachments` is non-empty |
| `ec2:CreateSnapshot`, `ec2:DeleteSnapshot`, `ec2:DescribeSnapshots` | Optional snapshot + `final_snapshot` | `final_snapshot` is taken by AWS at destroy time |
| `ec2:CreateTags`, `ec2:DeleteTags`, `ec2:DescribeTags` | Tagging volume + snapshot | Tags applied on create (`CreateVolume`/`CreateSnapshot`) |
| `kms:DescribeKey`, `kms:CreateGrant`, `kms:GenerateDataKeyWithoutPlaintext` | CMK encryption | **Only** when `kms_key_arn` is set; also `kms:RetireGrant` for clean teardown |

> 🔒 Scope `ec2:*Volume*` actions with a `ResourceTag`/`aws:RequestTag` condition (e.g. require an `Owner` or `DataClass` tag) so the execution identity can only manage volumes it stamps. For the AWS-managed `aws/ebs` key, no `kms:*` grant is needed in the execution policy — AWS handles it.

> ⚠️ The **CMK key policy** (not this execution policy) must allow the EC2/EBS service principal and the execution identity to use the key. See AWS Prerequisites.

---

## 📋 AWS Prerequisites

- **No service-linked role** is required for EBS itself.
- **CMK (optional but recommended for PII).** When `kms_key_arn` is set, the KMS key must already exist and its **key policy** must allow the EC2/EBS usage path — `kms:CreateGrant`, `kms:GenerateDataKeyWithoutPlaintext`, `kms:DescribeKey`, `kms:Decrypt`, `kms:ReEncrypt*` — for the EC2 service and the principals that launch/attach the volume. Wire it from `terraform-aws-kms` (`arn` output).
- **AZ co-location (hard requirement).** A volume can attach **only** to an instance in the **same Availability Zone**; `availability_zone` must match the target instance's AZ. There is no cross-AZ attach.
- **Attachment requirements.** The target `instance_id` must exist and the chosen `device_name` (e.g. `/dev/sdf`, `/dev/xvdf`) must be free on that instance.
- **Account-level "encryption by default" (optional).** Enabling EBS encryption-by-default at the account/region level is complementary; this module already forces `encrypted = true`, so the account setting is belt-and-suspenders, not a dependency.
- **Quotas** (per [Quotas for Amazon EBS](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-resource-quotas.html), all per-Region and raisable via Service Quotas):
 - Aggregate **storage per volume type** (gp3, gp2, io1, io2, sc1, st1, standard) in TiB.
 - Aggregate **Provisioned IOPS** for io1/io2.
 - **Active snapshots** per Region (default 100,000).
 - **Per-volume limits:** gp3 max 16,000 IOPS / 1,000 MiB/s; io2 Block Express up to 256,000 IOPS; size ranges differ by type (e.g. gp3 1 GiB–16 TiB).
- **Region.** Provider-inherited — no `region` variable. EBS has no us-east-1 global constraint.

---

## 📁 Module Structure

```
terraform-aws-ebs-volume/
├── providers.tf # required_providers (aws >= 6.0, < 7.0); no provider block
├── variables.tf # name → AZ → capacity/source → perf → encryption → attachments → snapshot → tags → timeouts
├── main.tf # aws_ebs_volume.this + attachment(s) + optional snapshot
├── outputs.tf # id + arn + AZ/size/type/iops/throughput + snapshot ids + tags_all
├── README.md # this file
└── SCOPE.md # in/out-of-scope, IAM permissions, prerequisites, gotchas
```

---

## ⚙️ Quick Start

Smallest working call — an encrypted gp3 data volume in a known AZ:

```hcl
module "data_volume" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-app-data"
  availability_zone = "us-east-1a" # must match the target instance's AZ
  size              = 100          # GiB

  tags = {
    Environment = "prod"
    DataClass   = "internal"
  }
}
# Encryption is ALWAYS on (aws/ebs key here). Supply kms_key_arn for a CMK.
```

---

## 🔌 Cross-Module Contract

### Consumes

| Input | Type | Source module |
|---|---|---|
| `availability_zone` | `string` (AZ name) | `terraform-aws-vpc` (subnet AZ) |
| `kms_key_arn` | `string` (KMS key ARN) | `terraform-aws-kms` |
| `attachments[*].instance_id` | `string` (instance id) | `terraform-aws-ec2-instance` |
| `snapshot_id` | `string` (source snapshot) | external / prior snapshot |

### Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | Volume id (`vol-…`) | attachments, monitoring, backup selections |
| `arn` | Volume ARN — the cross-resource reference type | `terraform-aws-backup` selections, IAM policies, Config |
| `availability_zone` | AZ the volume lives in | instance co-location checks |
| `size` / `type` / `iops` / `throughput` | Provisioned capacity / performance | capacity planning, dashboards |
| `encrypted` | Always `true` | compliance assertions |
| `kms_key_id` | ARN of the key encrypting the volume (CMK or resolved `aws/ebs`) | audit |
| `multi_attach_enabled` | Whether Multi-Attach is on | cluster-FS automation |
| `create_time` | Volume creation timestamp | audit |
| `attachment_devices` | Map `key → device name` | OS mount automation |
| `attachment_instance_ids` | Map `key → instance id` | inventory |
| `snapshot_id` / `snapshot_arn` | The created snapshot's id / ARN (else `null`) | restores, AMI registration |
| `tags_all` | All tags incl. provider `default_tags` (resource tags win) | governance / audit |

---

## 📚 Example Library

<details>
<summary><strong>1 · Minimal encrypted gp3 volume (AWS-managed key)</strong></summary>

```hcl
module "data" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-data"
  availability_zone = "us-east-1a"
  size              = 50
}
```
</details>

<details>
<summary><strong>2 · Tags (merge with provider <code>default_tags</code>)</strong></summary>

```hcl
# Caller's provider block owns default_tags; the module never sets it.
provider "aws" {
  default_tags { tags = { Owner = "platform", ManagedBy = "terraform" } }
}

module "tagged" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-tagged"
  availability_zone = "us-east-1b"
  size              = 100

  tags = {
    Environment = "prod" # resource tag — wins over default_tags on key conflict
    DataClass   = "confidential"
  }
}
# module.tagged.tags_all == { Owner, ManagedBy, Environment, DataClass, Name = "casey-tagged" }
```
</details>

<details>
<summary><strong>3 · Customer-managed CMK wired from <code>terraform-aws-kms</code> (preferred for PII)</strong></summary>

```hcl
module "data_kms" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-kms?ref=v1.0.0"
  alias  = "casey/ebs-data"
  # key policy must allow EC2/EBS use: kms:CreateGrant, kms:GenerateDataKeyWithoutPlaintext,...
}

module "encrypted_data" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-npi-data"
  availability_zone = "us-east-1a"
  size              = 200
  kms_key_arn       = module.data_kms.arn # CMK — auditable & revocable independently
}
```
</details>

<details>
<summary><strong>4 · High-performance gp3 (custom IOPS + throughput)</strong></summary>

```hcl
module "fast" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-db-scratch"
  availability_zone = "us-east-1a"
  size              = 500
  type              = "gp3"
  iops              = 12000 # gp3 baseline 3000, max 16000
  throughput        = 500   # MiB/s; gp3 baseline 125, max 1000
}
```
</details>

<details>
<summary><strong>5 · Provisioned IOPS io2 for a latency-sensitive DB volume</strong></summary>

```hcl
module "io2_data" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-oracle-data"
  availability_zone = "us-east-1c"
  size              = 1000
  type              = "io2"
  iops              = 30000 # io2 supports very high provisioned IOPS (Block Express)
}
```
</details>

<details>
<summary><strong>6 · Attach to an instance wired from <code>terraform-aws-ec2-instance</code></strong></summary>

```hcl
module "app_volume" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-app-data"
  availability_zone = module.app_server.availability_zone # SAME AZ as the instance
  size              = 100

  attachments = {
    primary = {
      instance_id = module.app_server.id
      device_name = "/dev/sdf"
    }
  }
}
# Then mount /dev/sdf (often surfaced as /dev/xvdf or an NVMe name) in the OS.
```
</details>

<details>
<summary><strong>7 · Restore a volume from a source snapshot</strong></summary>

```hcl
module "restored" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-restored-data"
  availability_zone = "us-east-1a"
  snapshot_id       = "snap-0abc123def4567890" # size omitted → inherits snapshot size
  # size = 200 # optionally grow beyond the snapshot's size (shrink is unsupported)
}
```
</details>

<details>
<summary><strong>8 · Restore with pre-warmed initialization (eliminate first-access latency)</strong></summary>

```hcl
module "warm_restore" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name                       = "casey-warm-restore"
  availability_zone          = "us-east-1a"
  snapshot_id                = "snap-0abc123def4567890"
  volume_initialization_rate = 200 # MiB/s; only valid when restoring from a snapshot
}
```
</details>

<details>
<summary><strong>9 · One-shot point-in-time snapshot OF this volume</strong></summary>

```hcl
module "snapped" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-snapped-data"
  availability_zone = "us-east-1a"
  size              = 100

  snapshot = {
    description = "baseline before migration"
    tags        = { Purpose = "pre-migration-baseline" }
  }
}
# module.snapped.snapshot_id /.snapshot_arn expose the created snapshot.
```
</details>

<details>
<summary><strong>10 · Archived snapshot tier (cost-optimized cold copy)</strong></summary>

```hcl
module "archived" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-quarterly-archive"
  availability_zone = "us-east-1a"
  size              = 100

  snapshot = {
    description  = "Q2 retention copy"
    storage_tier = "archive" # standard | archive
  }
}
```
</details>

<details>
<summary><strong>11 · Snapshot-on-destroy safety hook (<code>final_snapshot</code>)</strong></summary>

```hcl
module "guarded" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-guarded-data"
  availability_zone = "us-east-1a"
  size              = 250
  final_snapshot    = true # AWS snapshots the volume immediately before deletion
}
```
</details>

<details>
<summary><strong>12 · Multi-Attach (io2 across two cluster nodes, same AZ)</strong></summary>

```hcl
module "cluster_disk" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name                 = "casey-cluster-shared"
  availability_zone    = "us-east-1a"
  size                 = 500
  type                 = "io2"
  iops                 = 16000
  multi_attach_enabled = true # io1/io2 only; requires a cluster-aware filesystem

  attachments = {
    node-a = { instance_id = module.node_a.id, device_name = "/dev/sdf" }
    node-b = { instance_id = module.node_b.id, device_name = "/dev/sdf" }
  }
}
```
</details>

<details>
<summary><strong>13 · Force-detach opt-out (use with care — risk of data loss)</strong></summary>

```hcl
module "scratch" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-scratch"
  availability_zone = "us-east-1a"
  size              = 20

  attachments = {
    primary = {
      instance_id  = module.scratch_host.id
      device_name  = "/dev/sdf"
      force_detach = true # detaches even if the OS hasn't unmounted — may corrupt data
    }
  }
}
```
</details>

<details>
<summary><strong>14 · Wire into <code>terraform-aws-backup</code> for ongoing protection</strong></summary>

```hcl
module "data" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-backed-up-data"
  availability_zone = "us-east-1a"
  size              = 300
  tags              = { Backup = "daily" }
}

module "backup" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-backup?ref=v1.0.0"
  # Select resources by ARN or by tag — the one-shot snapshot here is for ad-hoc baselines;
  # scheduled protection lives in AWS Backup.
  selection_resource_arns = [module.data.arn]
}
```
</details>

<details>
<summary><strong>15 · End-to-end composition — VPC + KMS + EC2 + attached, encrypted, snapshotted volume</strong></summary>

```hcl
# Networking foundation (supplies the AZ)
module "vpc" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-vpc?ref=v1.0.0"
  name   = "casey-app"
  #... cidr, subnets, etc.
}

# Customer-managed CMK
module "ebs_kms" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-kms?ref=v1.0.0"
  alias  = "casey/ebs"
}

# Application instance
module "app_server" {
  source    = "git::https://github.com/microsoftexpert/terraform-aws-ec2-instance?ref=v1.0.0"
  name      = "casey-app-01"
  subnet_id = module.vpc.private_subnet_ids[0]
  #... ami, instance_type, etc.
}

# This module — encrypted data volume, attached, with a baseline snapshot
module "app_data" {
  source = "git::https://github.com/microsoftexpert/terraform-aws-ebs-volume?ref=v1.0.0"

  name              = "casey-app-01-data"
  availability_zone = module.app_server.availability_zone # co-located by construction
  size              = 200
  type              = "gp3"
  iops              = 6000
  kms_key_arn       = module.ebs_kms.arn

  attachments = {
    primary = {
      instance_id = module.app_server.id
      device_name = "/dev/sdf"
    }
  }

  snapshot = {
    description = "post-provision baseline"
  }

  tags = {
    Environment = "prod"
    DataClass   = "confidential"
  }
}
```
</details>

---

## 📥 Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name` | `string` | `null` | Human-friendly name applied as the `Name` tag (EBS has no native name). |
| `availability_zone` | `string` | — **required** | AZ for the volume. **FORCE-NEW.** Must match the target instance's AZ. |
| `size` | `number` | `null` | Size in GiB. One of `size`/`snapshot_id` is required. Grows in place; cannot shrink. |
| `snapshot_id` | `string` | `null` | Source snapshot to restore FROM. **FORCE-NEW.** |
| `type` | `string` | `"gp3"` | `standard`/`gp2`/`gp3`/`io1`/`io2`/`sc1`/`st1`. |
| `iops` | `number` | `null` | Provisioned IOPS — `io1`/`io2`/`gp3` only. In-place modifiable. |
| `throughput` | `number` | `null` | Throughput MiB/s — `gp3` only. In-place modifiable. |
| `multi_attach_enabled` | `bool` | `false` | EBS Multi-Attach — `io1`/`io2` only. |
| `kms_key_arn` | `string` | `null` | CMK ARN. **FORCE-NEW.** Null → AWS-managed `aws/ebs`. Encryption is always on. |
| `volume_initialization_rate` | `number` | `null` | Snapshot pre-warm rate MiB/s — only with `snapshot_id`. |
| `outpost_arn` | `string` | `null` | Outpost ARN. **FORCE-NEW.** |
| `final_snapshot` | `bool` | `false` | Snapshot the volume just before deletion. |
| `attachments` | `map(object({...}))` | `{}` | Instance attachments keyed by stable name (>1 needs Multi-Attach). |
| `snapshot` | `object({...})` | `null` | Optional one-shot point-in-time snapshot OF this volume. |
| `tags` | `map(string)` | `{}` | Tags for all taggable resources (merge with `default_tags`). |
| `timeouts` | `object({create,update,delete})` | `{}` | Optional operation timeouts. |

See `variables.tf` for full heredoc schemas, nested object fields, and validation rules.

---

## 🧾 Outputs

| Name | Description |
|---|---|
| `id` | Volume id (`vol-…`). |
| `arn` | Volume ARN (cross-resource reference type). |
| `availability_zone` | AZ the volume lives in. |
| `size` / `type` / `iops` / `throughput` | Provisioned capacity & performance. |
| `encrypted` | Always `true`. |
| `kms_key_id` | ARN of the key encrypting the volume. |
| `multi_attach_enabled` | Whether Multi-Attach is enabled. |
| `create_time` | Volume creation timestamp. |
| `attachment_devices` | Map `key → device name`. |
| `attachment_instance_ids` | Map `key → instance id`. |
| `snapshot_id` / `snapshot_arn` | Created snapshot's id / ARN (else `null`). |
| `tags_all` | All tags incl. provider `default_tags`. |

---

## 🧠 Architecture Notes

- **ARN format:** `arn:aws:ec2:<region>:<account-id>:volume/vol-…` (regional). Snapshot ARN: `arn:aws:ec2:<region>::snapshot/snap-…` (note the **empty account segment** on snapshots).
- **ID format:** volume `id` is `vol-…`; snapshot id is `snap-…`. EBS volumes have **no native name** — the console/tooling key off the `Name` tag, which this module sets from `var.name`.
- **Force-new fields:** `availability_zone`, `encrypted`, `kms_key_id`, `snapshot_id`, and `outpost_arn` are **immutable** — changing any of them destroys and recreates the volume (and its data). `size`, `type`, `iops`, and `throughput` modify **in place** via Elastic Volumes.
- **Elastic Volumes cooldown:** after a successful in-place modification a volume must wait **at least 6 hours** (and reach `available`/`in-use`) before the next modification. Back-to-back `iops`/`size`/`type` changes across plans can fail with `VolumeModificationRateExceeded` until the cooldown clears.
- **`tags` ↔ `tags_all` ↔ `default_tags`:** `var.tags` (plus the injected `Name`) is applied to the volume and the snapshot; `tags_all` is the provider-computed merge of resource tags over provider `default_tags`, with **resource tags winning** on key conflict. `default_tags` is the caller's provider-block concern — **never** set inside this module. Volume tags **migrate to the `final_snapshot`** on destroy.
- **Eventual consistency:** a freshly created volume may briefly report `creating` and an attachment may lag; a volume restored from a snapshot lazy-loads blocks from S3 on first access (use `volume_initialization_rate` to pre-warm).
- **Destroy ordering (attachment dependency):** a volume **cannot be deleted while attached**. The graph tears down `aws_volume_attachment` → `aws_ebs_snapshot` → `aws_ebs_volume`. With `force_detach = false` (default), the OS must cleanly unmount first or the detach can hang; `skip_destroy = true` leaves the volume attached and only drops the attachment from state. This is the EBS analog of the ENI/NAT destroy-ordering traps elsewhere in the family.
- **AZ pinning:** the volume and every attached instance must share one AZ — there is **no cross-AZ attach**. Wire `availability_zone` from the same source as the instance's subnet.
- **us-east-1 globals:** N/A. EBS is a regional service with no global/us-east-1 coupling; no provider alias needed.

---

## 🧱 Design Principles

Secure-by-default posture and every opt-out, explicitly:

| Posture | Default | Opt-out |
|---|---|---|
| Encryption at rest | `encrypted = true` — **hardcoded** | **none** — encryption cannot be disabled |
| Encryption key | AWS-managed `aws/ebs` | supply `kms_key_arn` for a CMK (preferred for PII) |
| Volume type | `gp3` (better price/performance than the provider's `gp2`) | set `type` |
| Snapshot encryption | inherits the volume's encryption (always encrypted) | n/a |
| Accidental detach | `force_detach = false` (clean unmount expected) | `force_detach = true` (risk of data loss) |
| Snapshot on destroy | `final_snapshot = false` | `final_snapshot = true` |

> **Why encryption has no opt-out:** for a regulated FI, the cost of an accidentally-unencrypted PII volume far exceeds any convenience of toggling it off. Making `encrypted = true` structural removes the foot-gun entirely; the only decision left is *which key*.

Other principles:
- **One composite, one keystone.** The volume owns only what is meaningless without it — its attachment(s) and an optional baseline snapshot. The instance and CMK are **consumed by reference**, keeping blast radius to a single volume.
- **Root volumes are out of scope.** Those belong to `root_block_device` in `terraform-aws-ec2-instance`; this module is for additional data volumes and standalone volumes.
- **One-shot snapshot, not a backup schedule.** Ongoing protection belongs to `terraform-aws-backup` (AWS Backup / DLM) — referenced separately by ARN/tag.
- **`for_each`, never `count`,** for attachments — keyed by stable caller strings so reorders don't churn the plan.
- **Primary outputs `id` + `arn`**, plus volume attributes, snapshot identifiers, and `tags_all`.

---

## 🚀 Runbook

```powershell
# Validate without backend or credentials
terraform init -backend=false
terraform validate
terraform fmt -check
```

> `plan` / `apply` require valid AWS credentials (profile / SSO / OIDC) resolved through the standard provider chain, a configured region, and the IAM actions listed above. A CMK encrypts the volume only when `kms_key_arn` is supplied **and** its key policy permits EBS use.

---

## 🧪 Testing

- `terraform init -backend=false && terraform validate` — schema + reference integrity.
- `terraform fmt -check` — canonical formatting.
- `terraform plan` against a sandbox account to confirm the volume, attachment(s), and (if requested) snapshot materialize and that `encrypted = true`.
- Assert `module.<name>.arn`, `encrypted`, `kms_key_id`, `attachment_devices`, and `tags_all` in your root-module test harness.
- Negative checks: confirm `iops`/`throughput` on an incompatible `type`, or an `attachments` map with >1 entry without `multi_attach_enabled`, fail at plan via the variable `validation` blocks.

---

## 💬 Example Output

```text
module.app_data.aws_ebs_volume.this: Creation complete after 4s [id=vol-0abc123def4567890]
module.app_data.aws_volume_attachment.this["primary"]: Creation complete after 9s
module.app_data.aws_ebs_snapshot.this["this"]: Creation complete after 31s [id=snap-0fed987cba6543210]

Outputs:
arn = "arn:aws:ec2:us-east-1:123456789012:volume/vol-0abc123def4567890"
id = "vol-0abc123def4567890"
encrypted = true
kms_key_id = "arn:aws:kms:us-east-1:123456789012:key/1234abcd-..."
attachment_devices = { "primary" = "/dev/sdf" }
snapshot_arn = "arn:aws:ec2:us-east-1::snapshot/snap-0fed987cba6543210"
tags_all = { "DataClass" = "confidential", "Environment" = "prod", "Name" = "casey-app-01-data" }
```

---

## 🔍 Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `InvalidParameterValue: Invalid availability zone` or attach fails with AZ mismatch | Volume AZ ≠ instance AZ | Set `availability_zone` to the instance's AZ; there is no cross-AZ attach |
| `VolumeInUse` / `DeleteConflict` on destroy | Volume still attached | Detach first (graph handles it); ensure the OS unmounted — or use `skip_destroy`/`force_detach` deliberately |
| `VolumeModificationRateExceeded` | In-place change within the 6-hour Elastic Volumes cooldown | Wait out the cooldown, then re-apply |
| `InvalidParameterCombination` for `iops`/`throughput` | Set on an incompatible `type` (e.g. `throughput` on gp2) | Use `gp3` for throughput; `gp3`/`io1`/`io2` for `iops` |
| `MultiAttachNotSupported` / >1 attachment rejected | `multi_attach_enabled = false` with multiple `attachments` | Set `multi_attach_enabled = true` on an `io1`/`io2` volume |
| Restored volume slow on first read | Snapshot blocks lazy-load from S3 | Set `volume_initialization_rate` to pre-warm |
| `AccessDenied` referencing the KMS key | CMK **key policy** doesn't permit EC2/EBS use | Add `kms:CreateGrant`/`kms:GenerateDataKeyWithoutPlaintext`/`kms:Decrypt` for the EC2 principal in the key policy |
| Tag drift on every plan | A tag also set by provider `default_tags` with a different value | Let resource tags win, or remove the overlap from `default_tags` |
| Data corruption after destroy | `force_detach = true` detached before a clean unmount | Reserve `force_detach` for scratch volumes; unmount in the OS first |

---

## 🔗 Related Docs

- [Quotas for Amazon EBS](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-resource-quotas.html)
- [Amazon EBS volume types](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-volume-types.html)
- [Modify an EBS volume (Elastic Volumes)](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-modify-volume.html)
- [Amazon EBS encryption](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-encryption.html)
- [Attach an EBS volume to instances (Multi-Attach)](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-volumes-multi.html)
- Terraform: [`aws_ebs_volume`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ebs_volume) · [`aws_volume_attachment`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/volume_attachment) · [`aws_ebs_snapshot`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ebs_snapshot)
- Sibling modules: `terraform-aws-ec2-instance`, `terraform-aws-kms`, `terraform-aws-vpc`, `terraform-aws-backup`
- Module internals: `SCOPE.md`

---

> 🧡 *"Infrastructure as Code should be standardized, consistent, and secure."*
