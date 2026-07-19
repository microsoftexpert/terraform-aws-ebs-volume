###############################################################################
# tf_mod_aws_ebs_volume — main
#
# Keystone: aws_ebs_volume.this (always created, always encrypted)
# Satellites: aws_volume_attachment.this (for_each over var.attachments)
# aws_ebs_snapshot.this (for_each toggle over var.snapshot)
###############################################################################

locals {
 # var.name becomes the Name tag; module tags are the base applied everywhere.
 base_tags = merge(var.name != null ? { Name = var.name }: {},
 var.tags,)
}

# ---------------------------------------------------------------------------
# Keystone — the EBS volume. Encryption is hardcoded ON (secure baseline,
# no opt-out); kms_key_id selects a CMK when supplied, else the aws/ebs key.
# ---------------------------------------------------------------------------
resource "aws_ebs_volume" "this" {
 availability_zone = var.availability_zone

 encrypted = true
 kms_key_id = var.kms_key_arn

 type = var.type
 size = var.size
 iops = var.iops
 throughput = var.throughput
 snapshot_id = var.snapshot_id
 multi_attach_enabled = var.multi_attach_enabled
 outpost_arn = var.outpost_arn
 volume_initialization_rate = var.volume_initialization_rate
 final_snapshot = var.final_snapshot

 tags = local.base_tags

 dynamic "timeouts" {
 for_each = length(var.timeouts) > 0 ? [var.timeouts]: []
 content {
 create = try(timeouts.value.create, null)
 update = try(timeouts.value.update, null)
 delete = try(timeouts.value.delete, null)
 }
 }
}

# ---------------------------------------------------------------------------
# Optional attachments — one per instance (multiple only with Multi-Attach).
# ---------------------------------------------------------------------------
resource "aws_volume_attachment" "this" {
 for_each = var.attachments

 volume_id = aws_ebs_volume.this.id
 instance_id = each.value.instance_id
 device_name = each.value.device_name

 force_detach = each.value.force_detach
 skip_destroy = each.value.skip_destroy
 stop_instance_before_detaching = each.value.stop_instance_before_detaching
}

# ---------------------------------------------------------------------------
# Optional one-shot snapshot of the volume (inherits the volume's encryption).
# ---------------------------------------------------------------------------
resource "aws_ebs_snapshot" "this" {
 for_each = var.snapshot != null ? { this = var.snapshot }: {}

 volume_id = aws_ebs_volume.this.id

 description = try(each.value.description, null)
 outpost_arn = try(each.value.outpost_arn, null)
 storage_tier = try(each.value.storage_tier, null)
 permanent_restore = try(each.value.permanent_restore, null)
 temporary_restore_days = try(each.value.temporary_restore_days, null)

 tags = merge(local.base_tags, try(each.value.tags, {}))
}
