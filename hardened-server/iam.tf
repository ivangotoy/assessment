resource "aws_iam_policy" "ssm_session_manager_policy" {
  name        = "SSMSessionManagerPolicy"
  path        = "/"
  description = "Allow SSM Session Manager access to the assessment instance only."

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "ssm:StartSession"
        ],
        Resource = [
          aws_instance.assessment_instance.arn,
          "arn:aws:ssm:${data.aws_region.current.name}:${var.aws_account_id}:document/SSM-SessionManagerRunShell"
        ],
        Condition = {
          BoolIfExists = {
            "ssm:SessionDocumentAccessCheck" = "true"
          }
        }
      },
      {
        Effect = "Allow",
        Action = [
          "ssm:DescribeSessions",
          "ssm:GetConnectionStatus",
          "ssm:DescribeInstanceInformation",
          "ssm:DescribeInstanceProperties",
          "ec2:DescribeInstances"
        ],
        Resource = "*"
      },
      {
        Effect = "Allow",
        Action = [
          "ssm:TerminateSession",
          "ssm:ResumeSession"
        ],
        Resource = "arn:aws:ssm:${data.aws_region.current.name}:${var.aws_account_id}:session/$${aws:username}-*"
      }
    ]
  })
}

resource "aws_iam_user" "session" {
  for_each = toset(var.session_users)
  name     = each.key
  path     = "/"
}

# The users were separate resources before; these keep them in the state instead of recreating them.
moved {
  from = aws_iam_user.ivan1
  to   = aws_iam_user.session["ivan1"]
}

moved {
  from = aws_iam_user.assessment
  to   = aws_iam_user.session["assessment"]
}

resource "aws_iam_group" "ssm_session_users" {
  name = "ssm-session-users"
  path = "/"
}

resource "aws_iam_group_membership" "ssm_session_users" {
  name  = "ssm-session-users-membership"
  group = aws_iam_group.ssm_session_users.name
  users = [for u in aws_iam_user.session : u.name]
}

resource "aws_iam_group_policy_attachment" "ssm_session_users" {
  group      = aws_iam_group.ssm_session_users.name
  policy_arn = aws_iam_policy.ssm_session_manager_policy.arn
}

output "session_users" {
  description = "IAM users that may open SSM sessions on the instance"
  value       = sort([for u in aws_iam_user.session : u.name])
}

# Kept from before session_users; null when the user is not in session_users.
output "ivan1_user" {
  description = "Name of the IAM user ivan1 (null when not in session_users)"
  value       = try(aws_iam_user.session["ivan1"].name, null)
}

output "assessment_user" {
  description = "Name of the IAM user assessment (null when not in session_users)"
  value       = try(aws_iam_user.session["assessment"].name, null)
}
