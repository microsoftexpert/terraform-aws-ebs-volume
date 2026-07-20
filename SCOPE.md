# terraform-aws-ebs-volume — SCOPE

Composite module for a secure-by-default Amazon EBS volume. It owns the volume plus
an optional attachment to an instance and an optional point-in-time snapshot, so one
module call produces an encrypted gp3 volume aligned with the Casey's (NPI / GLBA / FCA)
baseline.

- **Module type:** Composite
- **Primary resource (keystone):** `aws_ebs_volume.this`

## In-scope resources

The module manages **all** of the following (allow-list):

- `aws_ebs_volume` — keystone
- `aws_volume_attachment` — optional attachment to a target instance
- `aws_ebs_snapshot` — optional point-in-time snapshot of the volume

## Out-of-scope resources (consumed by reference)

Referenced by `arn`/`id`, never created here:

- Target EC2 instance — `instance_id` (from `terraform-aws-ec2-instance`)
- KMS CMK for encryption — `kms_key_arn` (from `terraform-aws-kms`)
- Source snapshot to restore from — `snapshot_id` (by id)

## Consumes

| Input | Type | Source module |
|---|---|---|
| `availability_zone` | `string` (AZ name) | `terraform-aws-vpc` (subnet AZ) |
| `instance_id` | `string` (instance id) | `terraform-aws-ec2-instance` |
| `kms_key_arn` | `string` (KMS key ARN) | `terraform-aws-kms` |
| `snapshot_id` | `string` (snapshot id) | external / prior snapshot |

## Required IAM permissions

Least-privilege actions the Terraform identity needs:

| Action | Required for |
|---|---|
| `ec2:CreateVolume`, `ec2:DeleteVolume` | Volume lifecycle |
| `ec2:DescribeVolumes`, `ec2:DescribeVolumeAttribute` | Read / refresh |
| `ec2:ModifyVolume`, `ec2:ModifyVolumeAttribute` | Resize / type / IOPS / throughput changes |
| `ec2:AttachVolume`, `ec2:DetachVolume`, `ec2:DescribeVolumeStatus` | Optional attachment |
| `ec2:CreateSnapshot`, `ec2:DeleteSnapshot`, `ec2:DescribeSnapshots` | Optional snapshot |
| `ec2:CreateTags`, `ec2:DeleteTags`, `ec2:DescribeTags` | Tagging volume + snapshot |
| `kms:DescribeKey`, `kms:CreateGrant`, `kms:GenerateDataKeyWithoutPlaintext` | Only when a CMK (`kms_key_arn`) encrypts the volume |

## AWS Prerequisites

- **No service-linked role** is required for EBS itself.
- **CMK (optional):** for customer-managed encryption, the KMS key (`kms_key_arn`)
  must exist and its key policy must allow the EC2/EBS service principals to use it
  (`kms:CreateGrant`, `kms:GenerateDataKeyWithoutPlaintext`).
- **AZ co-location:** a volume can only attach to an instance in the **same
  Availability Zone**; `availability_zone` must match the target instance's AZ.
- **Attachment requirements:** the target `instance_id` must exist and the chosen
  `device_name` must be free.
- **Quotas** (per [Quotas for Amazon EBS](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-resource-quotas.html),
  all per-Region and raisable via Service Quotas):
  - Aggregate **storage per volume type** (gp3, gp2, io1, io2, sc1, st1, standard) in TiB.
  - Aggregate **Provisioned IOPS** for io1/io2.
  - **Active snapshots** per Region (default 100,000).
  - **Per-volume limits:** gp3 max 16,000 IOPS / 1,000 MiB/s; io2 Block Express up to
    256,000 IOPS; size ranges differ by type (e.g. gp3 1 GiB–16 TiB).
- **Account "encryption by default" (optional):** enabling it is complementary —
  this module already forces `encrypted = true`, so the account setting is
  belt-and-suspenders, not a dependency.
- **Region:** provider-inherited (no `region` variable); EBS has no us-east-1 global constraint.

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | Volume id (`vol-...`) | attachments, monitoring, backup selections |
| `arn` | Volume ARN — cross-resource reference type | IAM policies, Backup, Config |
| `availability_zone` | AZ the volume lives in | instance co-location checks |
| `size` / `type` / `iops` / `throughput` | Provisioned capacity / performance | capacity planning |
| `encrypted` | Always `true` | compliance assertions |
| `kms_key_id` | ARN of the key encrypting the volume (CMK or resolved `aws/ebs`) | audit |
| `multi_attach_enabled` | Whether Multi-Attach is enabled | cluster-FS automation |
| `create_time` | Volume creation timestamp | audit |
| `attachment_devices` | Map `key => device name` (empty when no attachments) | OS mount automation |
| `attachment_instance_ids` | Map `key => instance id` (empty when no attachments) | inventory |
| `snapshot_id` / `snapshot_arn` | Id / ARN of the created snapshot (if any) | restores, AMI registration |
| `tags_all` | All tags incl. provider `default_tags` | governance / audit |

## Provider gotchas

- **`tags` vs `tags_all`.** `var.tags` flows to `aws_ebs_volume.this.tags` and the
  optional snapshot; `tags_all` is the computed merge of resource tags over provider
  `default_tags` (resource tags win). `default_tags` is the **caller's**
  provider-block concern, never set in the module.
- **`arn` is the cross-resource reference type** (`arn:aws:ec2:<region>:<account>:volume/vol-...`).
  Snapshot ARN is `arn:aws:ec2:<region>::snapshot/snap-...` — note the **empty account
  segment** on snapshots.
- **FORCE-NEW fields:** `availability_zone`, `encrypted`, `kms_key_id`, `snapshot_id`,
  and `outpost_arn` are immutable — changing them replaces the volume (and its data).
  `size`, `type`, `iops`, and `throughput` modify in place via Elastic Volumes.
- **Elastic Volumes cooldown:** after a successful in-place modification a volume must
  wait **≥ 6 hours** before the next; back-to-back changes across plans fail with
  `VolumeModificationRateExceeded` until it clears.
- **`final_snapshot` tag migration:** when `final_snapshot = true`, the volume's tags
  migrate to the snapshot AWS takes at destroy time.
- **Attachment destroy ordering.** A volume cannot be deleted while attached; the
  `aws_volume_attachment` must be detached first (the OS should unmount cleanly to
  avoid `force_detach` data loss). Destroy ordering: attachment → snapshot → volume.
- **gp3 vs gp2.** `iops` and `throughput` are configurable only on gp3/io1/io2;
  setting them on gp2 errors.

## Secure-by-default decisions

| Posture | Default | Opt-out |
|---|---|---|
| Encryption at rest | `encrypted = true` (AWS-managed key; CMK when `kms_key_arn` set) | not exposed — always on |
| Volume type | `gp3` (better price/performance than gp2) | `type` override |
| Snapshot encryption | inherits the source volume's encryption (encrypted) | n/a |
| Accidental detach | `force_detach = false` (clean unmount expected) | `force_detach = true` (risk of data loss) |
| Final snapshot | optional snapshot-on-destroy hook available | leave unset |

## Design decisions

- One composite owns the volume and its directly-coupled satellites (attachment,
  snapshot) so a data disk and its lifecycle are defined in one call.
- The target instance and CMK are **consumed by reference** from sibling modules,
  keeping this module's blast radius to a single volume.
- Root volumes are deliberately **out of scope** — those belong to the instance's
  `root_block_device` in `terraform-aws-ec2-instance`; this module is for additional
  data volumes and standalone volumes.
- Snapshot is optional and one-shot; ongoing scheduled backups belong to
  `terraform-aws-backup` (Data Lifecycle / AWS Backup), referenced separately.
