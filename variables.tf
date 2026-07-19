###############################################################################
# tf_mod_aws_ebs_volume — variables
#
# A secure-by-default Amazon EBS volume (keystone: aws_ebs_volume.this) plus an
# optional set of instance attachments and an optional point-in-time snapshot.
#
# Variable order (house style): name/identity first, then required arguments,
# then optional configuration, then tags, then timeouts.
###############################################################################

variable "name" {
 description = <<-EOT
 Human-friendly name for the volume, applied as the `Name` tag (EBS volumes
 have no native name attribute — the console and most tooling key off the
 `Name` tag). Merged into `var.tags` and flows to the optional snapshot.
 Leave null to omit the `Name` tag entirely.
 EOT
 type = string
 default = null
}

# ---------------------------------------------------------------------------
# Required / placement
# ---------------------------------------------------------------------------

variable "availability_zone" {
 description = <<-EOT
 Availability Zone in which the volume is created (e.g. `us-east-1a`).
 FORCE-NEW — changing this destroys and recreates the volume.

 A volume can only attach to an instance in the SAME AZ, so this must match
 the target instance's AZ. Typically wired from a subnet's AZ exposed by
 tf_mod_aws_vpc.
 EOT
 type = string
}

# ---------------------------------------------------------------------------
# Capacity / source — at least one of `size` or `snapshot_id` is required
# ---------------------------------------------------------------------------

variable "size" {
 description = <<-EOT
 Size of the volume in GiB. Either `size` or `snapshot_id` must be set; when
 restoring from a snapshot, `size` may be omitted (inherits the snapshot
 size) or set larger to grow the volume. Growing in place is online and
 subject to the 6-hour EBS modification cooldown; shrinking is not supported.
 EOT
 type = number
 default = null

 validation {
 condition = var.size != null || var.snapshot_id != null
 error_message = "At least one of `size` or `snapshot_id` must be set (AWS requires a size or a source snapshot)."
 }

 validation {
 condition = var.size == null || try(var.size > 0, false)
 error_message = "`size` must be a positive number of GiB when set."
 }
}

variable "snapshot_id" {
 description = <<-EOT
 Source snapshot id to restore the volume from (e.g. `snap-0abc...`).
 FORCE-NEW — changing this replaces the volume. Either `size` or
 `snapshot_id` must be set. This is the snapshot the volume is RESTORED FROM;
 see `var.snapshot` to CREATE a snapshot OF this volume.
 EOT
 type = string
 default = null
}

# ---------------------------------------------------------------------------
# Performance / type
# ---------------------------------------------------------------------------

variable "type" {
 description = <<-EOT
 EBS volume type. Defaults to `gp3` (better baseline price/performance than
 the provider's `gp2` default). Valid: `standard`, `gp2`, `gp3`, `io1`,
 `io2`, `sc1`, `st1`. `iops` is configurable only on `io1`/`io2`/`gp3`;
 `throughput` only on `gp3`; Multi-Attach only on `io1`/`io2`.
 EOT
 type = string
 default = "gp3"

 validation {
 condition = contains(["standard", "gp2", "gp3", "io1", "io2", "sc1", "st1"], var.type)
 error_message = "`type` must be one of: standard, gp2, gp3, io1, io2, sc1, st1."
 }
}

variable "iops" {
 description = <<-EOT
 Provisioned IOPS. Only valid for `type` of `io1`, `io2`, or `gp3`. Leave
 null to use the type's baseline (gp3 baseline is 3,000 IOPS). Modifiable in
 place subject to the 6-hour EBS modification cooldown.
 EOT
 type = number
 default = null

 validation {
 condition = var.iops == null || contains(["io1", "io2", "gp3"], var.type)
 error_message = "`iops` is only valid when `type` is io1, io2, or gp3."
 }
}

variable "throughput" {
 description = <<-EOT
 Throughput in MiB/s. Only valid for `type` of `gp3`. Leave null to use the
 gp3 baseline (125 MiB/s). Modifiable in place subject to the cooldown.
 EOT
 type = number
 default = null

 validation {
 condition = var.throughput == null || var.type == "gp3"
 error_message = "`throughput` is only valid when `type` is gp3."
 }
}

variable "multi_attach_enabled" {
 description = <<-EOT
 Enable Amazon EBS Multi-Attach (attach the volume to multiple instances in
 the same AZ concurrently). Supported ONLY on `io1`/`io2` volumes and
 requires a cluster-aware filesystem. Defaults to false.
 EOT
 type = bool
 default = false

 validation {
 condition = var.multi_attach_enabled == false || contains(["io1", "io2"], var.type)
 error_message = "`multi_attach_enabled` is only supported on io1 or io2 volumes."
 }
}

# ---------------------------------------------------------------------------
# Encryption (secure-by-default — encryption is ALWAYS on; only the key is
# configurable). regulated-industry: prefer a customer-managed CMK for PII-bearing data.
# ---------------------------------------------------------------------------

variable "kms_key_arn" {
 description = <<-EOT
 ARN of a customer-managed KMS key (CMK) used to encrypt the volume.
 FORCE-NEW — changing this replaces the volume. Null uses the AWS-managed
 `aws/ebs` key. Wire from tf_mod_aws_kms (`arn` output) for a CMK whose use is
 auditable via CloudTrail and revocable independently of the volume.

 Encryption at rest is ALWAYS enabled by this module (no opt-out) per the secure baseline. The Terraform identity needs
 `kms:GenerateDataKeyWithoutPlaintext` and `kms:CreateGrant` on the CMK.
 EOT
 type = string
 default = null
}

# ---------------------------------------------------------------------------
# Restore / lifecycle options
# ---------------------------------------------------------------------------

variable "volume_initialization_rate" {
 description = <<-EOT
 EBS provisioned rate for volume initialization, in MiB/s, at which snapshot
 blocks are downloaded from Amazon S3 to the volume (eliminates first-access
 latency). May ONLY be set when restoring from `snapshot_id`.
 EOT
 type = number
 default = null

 validation {
 condition = var.volume_initialization_rate == null || var.snapshot_id != null
 error_message = "`volume_initialization_rate` can only be set when `snapshot_id` is also set."
 }
}

variable "outpost_arn" {
 description = "ARN of the AWS Outpost on which to create the volume. Null creates the volume in-Region. FORCE-NEW."
 type = string
 default = null
}

variable "final_snapshot" {
 description = <<-EOT
 If true, AWS creates a snapshot of the volume immediately BEFORE the volume
 is deleted (a snapshot-on-destroy safety hook). Volume tags migrate to that
 snapshot. Defaults to false (provider default; opt in for a recovery point
 on teardown). Ongoing scheduled backups belong in tf_mod_aws_backup.
 EOT
 type = bool
 default = false
}

# ---------------------------------------------------------------------------
# Attachments (child collection) — for_each over a stable-keyed map.
# One entry per instance. Multiple entries require multi_attach_enabled = true.
# ---------------------------------------------------------------------------

variable "attachments" {
 description = <<-EOT
 Map of instance attachments keyed by a stable caller-supplied name. Each
 entry is one aws_volume_attachment. A standard (non-multi-attach) volume
 accepts at most one entry; Multi-Attach (io1/io2 with
 `multi_attach_enabled = true`) accepts several. The target instance must be
 in the same AZ as the volume.

 Fields:
 - instance_id: id of the instance to attach to (from tf_mod_aws_ec2_instance)
 - device_name: device to expose (e.g. /dev/sdf, /dev/xvdf)
 - force_detach: force-detach on destroy (RISK of data loss; default false — expects clean unmount)
 - skip_destroy: remove only from state on destroy, leave volume attached (default false)
 - stop_instance_before_detaching: stop the instance before detaching (default false)
 EOT
 type = map(object({
 instance_id = string
 device_name = string
 force_detach = optional(bool, false)
 skip_destroy = optional(bool, false)
 stop_instance_before_detaching = optional(bool, false)
 }))
 default = {}
}

# ---------------------------------------------------------------------------
# Snapshot (optional single point-in-time snapshot OF this volume)
# ---------------------------------------------------------------------------

variable "snapshot" {
 description = <<-EOT
 Optional one-shot point-in-time snapshot taken OF this volume (not to be
 confused with `snapshot_id`, the source the volume is restored FROM). The
 snapshot inherits the volume's encryption. Leave null to create no snapshot.

 Fields:
 - description: free-text description of the snapshot
 - outpost_arn: Outpost ARN for a local snapshot (null = in-Region)
 - storage_tier: `standard` or `archive` (default standard)
 - permanent_restore: permanently restore an archived snapshot
 - temporary_restore_days: days to temporarily restore an archived snapshot
 - tags: extra tags merged over the module tags for this snapshot
 EOT
 type = object({
 description = optional(string)
 outpost_arn = optional(string)
 storage_tier = optional(string)
 permanent_restore = optional(bool)
 temporary_restore_days = optional(number)
 tags = optional(map(string), {})
 })
 default = null

 validation {
 condition = var.snapshot == null || try(var.snapshot.storage_tier, null) == null || contains(["standard", "archive"], var.snapshot.storage_tier)
 error_message = "`snapshot.storage_tier` must be either `standard` or `archive`."
 }
}

# ---------------------------------------------------------------------------
# Universal tail: tags, then timeouts
# ---------------------------------------------------------------------------

variable "tags" {
 description = <<-EOT
 A map of tags to assign to all taggable resources created by this module
 (volume and any snapshot). These merge with provider-level default_tags;
 resource tags win on key conflict. The computed tags_all output reflects the
 merged set. If `var.name` is set it is injected as the `Name` tag.
 EOT
 type = map(string)
 default = {}
}

variable "timeouts" {
 description = "Optional Terraform operation timeouts for the EBS volume (e.g. { create = \"10m\", delete = \"15m\" })."
 type = object({
 create = optional(string)
 update = optional(string)
 delete = optional(string)
 })
 default = {}
}
