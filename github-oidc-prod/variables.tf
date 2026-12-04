variable "aws_region" {
  type        = string
  description = "Region for this prod-account provider. IAM is global. Use the same region as the rest of the foundation."

  validation {
    condition     = can(regex("^[a-z]{2}(-[a-z]+)+-[0-9]+$", var.aws_region))
    error_message = "aws_region must look like a commercial AWS region name, for example us-east-1."
  }
}

variable "aws_account_id" {
  type        = string
  description = "Prod account ID this root is applied in. Used to build role, provider, and boundary ARNs. A precondition checks it against the caller. Do not commit a real ID."

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be exactly 12 digits."
  }
}

variable "github_org" {
  type        = string
  description = "GitHub organization or user that may assume the role. No wildcard. Example placeholder: example-org."

  validation {
    condition = alltrue([
      can(regex("^[A-Za-z0-9][A-Za-z0-9-]{0,38}$", var.github_org)),
      !strcontains(var.github_org, "*"),
    ])
    error_message = "github_org must be a non-empty GitHub organization or user name of at most 39 characters, with no wildcard."
  }
}

variable "github_repo" {
  type        = string
  description = "Single GitHub repository allowed to assume the role. No wildcard. Example placeholder: example-repo."

  validation {
    condition = alltrue([
      can(regex("^[A-Za-z0-9_.-]{1,100}$", var.github_repo)),
      !strcontains(var.github_repo, "*"),
      !strcontains(var.github_repo, ".."),
    ])
    error_message = "github_repo must be a non-empty repository name with no wildcard."
  }
}

variable "trust_subject_suffix" {
  type        = string
  default     = "environment:prod"
  description = "The only subject suffix this role accepts, appended after repo:ORG/REPO:. It must stay environment:prod. Wildcards, pull_request, and ref subjects are rejected."

  validation {
    condition = alltrue([
      var.trust_subject_suffix == "environment:prod",
      !strcontains(var.trust_subject_suffix, "*"),
      !strcontains(var.trust_subject_suffix, "pull_request"),
      !strcontains(var.trust_subject_suffix, "ref:"),
    ])
    error_message = "Prod trust is only repo:ORG/REPO:environment:prod. Wildcards, pull_request subjects, and ref subjects are rejected."
  }
}

variable "thumbprint_list" {
  type        = list(string)
  default     = null
  description = "Optional OIDC thumbprints. Leave null. AWS does not validate thumbprints for token.actions.githubusercontent.com. Set this only to pin a value when the provider's fetched thumbprint causes a diff."

  validation {
    # || stays on one line so a null list is not measured. alltrue would evaluate length(null).
    condition = var.thumbprint_list == null || alltrue([
      length(var.thumbprint_list) > 0,
      alltrue([
        for thumbprint in var.thumbprint_list : can(regex("^[a-f0-9]{40}$", thumbprint))
      ]),
    ])
    error_message = "thumbprint_list must be null or one or more 40-character lowercase hex thumbprints."
  }
}

variable "boundary_policy_name" {
  type        = string
  default     = "GhaProdBoundary"
  description = "Permissions boundary name created in this prod account. Must match the policy ARN inside boundary/gha-prod-boundary.json."

  validation {
    condition     = can(regex("^[\\w+=,.@-]+$", var.boundary_policy_name))
    error_message = "boundary_policy_name must be a valid IAM policy name."
  }
}

variable "state_bucket_name" {
  type        = string
  description = "Terraform state bucket name. The bucket lives in the state account. This root only grants the role identity-policy access to it."

  validation {
    condition = alltrue([
      can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.state_bucket_name)),
      !strcontains(var.state_bucket_name, "*"),
    ])
    error_message = "state_bucket_name must be an S3 bucket name with no wildcard."
  }
}

variable "state_key_prefix" {
  type        = string
  default     = "envs/prod/"
  description = "State key prefix the role may use, with a trailing slash. Must not cover this root's own state key."

  validation {
    condition = alltrue([
      length(var.state_key_prefix) > 1,
      endswith(var.state_key_prefix, "/"),
      !startswith(var.state_key_prefix, "/"),
      !strcontains(var.state_key_prefix, "*"),
      !strcontains(var.state_key_prefix, ".."),
      can(regex("^[a-zA-Z0-9._/-]+$", var.state_key_prefix)),
      !startswith("github-oidc-prod/", var.state_key_prefix),
    ])
    error_message = "state_key_prefix must be a relative prefix ending in /, with no wildcard, and must not cover github-oidc-prod/terraform.tfstate."
  }
}

variable "state_kms_key_arn" {
  type        = string
  description = "KMS key ARN that encrypts the state bucket. Often a key in the state account, not this prod account. Do not commit a real ARN."

  validation {
    condition     = can(regex("^arn:aws:kms:[a-z0-9-]+:[0-9]{12}:key/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.state_kms_key_arn))
    error_message = "state_kms_key_arn must be a KMS key ARN in the aws partition."
  }
}

variable "deploy_actions" {
  type        = list(string)
  description = "Action allowlist for gha-prod-deploy. Narrower than the dev starting list: read-only calls only. Replace it with the actions the prod pipeline changes. iam:PassRole is rejected here; use pass_role_arns."
  default = [
    "ec2:DescribeInstances",
    "logs:DescribeLogGroups",
    "s3:GetBucketLocation",
    "s3:GetBucketVersioning",
    "s3:ListAllMyBuckets",
  ]

  validation {
    condition = alltrue([
      length(var.deploy_actions) > 0,
      alltrue([
        for action in var.deploy_actions : alltrue([
          can(regex("^[a-z0-9-]+:[A-Za-z0-9*]+$", action)),
          split(":", action)[1] != "*",
          !startswith(action, "iam:Pass"),
          !strcontains(lower(action), "administrator"),
          length(regexall("\\*", action)) <= 1,
          anytrue([
            length(regexall("\\*", action)) == 0,
            endswith(action, "*"),
          ]),
        ])
      ]),
    ])
    error_message = "deploy_actions must be service:Action entries. A service-wide star, iam:PassRole, and AdministratorAccess are rejected. A single trailing action wildcard such as ec2:Describe* is allowed."
  }
}

variable "deploy_resource_arns" {
  type        = list(string)
  description = "Resources for deploy_actions. Required. There is no default. An empty list fails validation. Do not use \"*\" for prod. iam:PassRole does not use this list."

  validation {
    condition = alltrue([
      length(var.deploy_resource_arns) > 0,
      alltrue([
        for resource in var.deploy_resource_arns : anytrue([
          resource == "*",
          alltrue([
            can(regex("^arn:aws[a-zA-Z-]*:[a-z0-9-]+:[a-z0-9-]*:[0-9]*:.+$", resource)),
            !strcontains(resource, "*"),
          ]),
        ])
      ]),
    ])
    error_message = "deploy_resource_arns must be a non-empty list of \"*\" or ARNs with no wildcard. An empty list is rejected."
  }
}

variable "pass_role_arns" {
  type        = list(string)
  default     = []
  description = "Role ARNs gha-prod-deploy may pass to a service. Empty grants no iam:PassRole. No wildcards."

  validation {
    condition = alltrue([
      for role in var.pass_role_arns : alltrue([
        can(regex("^arn:aws:iam::[0-9]{12}:role/[A-Za-z0-9+=,.@_/-]+$", role)),
        !strcontains(role, "*"),
      ])
    ])
    error_message = "pass_role_arns must be role ARNs with no wildcard."
  }
}
