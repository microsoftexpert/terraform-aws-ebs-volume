###############################################################################
# tf_mod_aws_ebs_volume — outputs
#
# Primary outputs (every module): id + arn + tags_all.
# Plus volume-specific attributes and the optional satellites' identifiers.
###############################################################################

output "id" {
 description = "The EBS volume id (e.g. vol-0abc...). Consumed by attachments, monitoring, and backup selections."
 value = aws_ebs_volume.this.id
}

output "arn" {
 description = "The EBS volume ARN (arn:aws:ec2:<region>:<account>:volume/vol-...) — the cross-resource reference type for IAM policies, AWS Backup, and Config."
 value = aws_ebs_volume.this.arn
}

output "availability_zone" {
 description = "Availability Zone the volume lives in (attachment targets must be in the same AZ)."
 value = aws_ebs_volume.this.availability_zone
}

output "size" {
 description = "Provisioned size of the volume in GiB."
 value = aws_ebs_volume.this.size
}

output "type" {
 description = "EBS volume type (e.g. gp3)."
 value = aws_ebs_volume.this.type
}

output "iops" {
 description = "Provisioned IOPS on the volume."
 value = aws_ebs_volume.this.iops
}

output "throughput" {
 description = "Provisioned throughput in MiB/s (gp3)."
 value = aws_ebs_volume.this.throughput
}

output "encrypted" {
 description = "Whether the volume is encrypted at rest (always true for this module)."
 value = aws_ebs_volume.this.encrypted
}

output "kms_key_id" {
 description = "ARN of the KMS key encrypting the volume (the supplied CMK, or the resolved aws/ebs key)."
 value = aws_ebs_volume.this.kms_key_id
}

output "multi_attach_enabled" {
 description = "Whether EBS Multi-Attach is enabled on the volume."
 value = aws_ebs_volume.this.multi_attach_enabled
}

output "create_time" {
 description = "Timestamp when volume creation was initiated."
 value = aws_ebs_volume.this.create_time
}

output "attachment_devices" {
 description = "Map of attachment key => device name exposed to the instance (empty when no attachments). Drives OS mount automation."
 value = { for k, v in aws_volume_attachment.this: k => v.device_name }
}

output "attachment_instance_ids" {
 description = "Map of attachment key => instance id the volume is attached to (empty when no attachments)."
 value = { for k, v in aws_volume_attachment.this: k => v.instance_id }
}

output "snapshot_id" {
 description = "Id of the snapshot created of this volume (null when no snapshot was requested). Used for restores and AMI registration."
 value = try(aws_ebs_snapshot.this["this"].id, null)
}

output "snapshot_arn" {
 description = "ARN of the snapshot created of this volume (null when no snapshot was requested)."
 value = try(aws_ebs_snapshot.this["this"].arn, null)
}

output "tags_all" {
 description = "All tags on the volume, including those inherited from provider default_tags (resource tags win on key conflict)."
 value = aws_ebs_volume.this.tags_all
}
