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
          "arn:aws:ssm:${var.aws_region}:${var.aws_account_id}:document/SSM-SessionManagerRunShell"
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
        Resource = "arn:aws:ssm:${var.aws_region}:${var.aws_account_id}:session/$${aws:username}-*"
      }
    ]
  })
}

resource "aws_iam_user" "ivan1" {
  name = "ivan1"
  path = "/"
}

resource "aws_iam_user" "assessment" {
  name = "assessment"
  path = "/"
}

resource "aws_iam_group" "ssm_session_users" {
  name = "ssm-session-users"
  path = "/"
}

resource "aws_iam_group_membership" "ssm_session_users" {
  name  = "ssm-session-users-membership"
  group = aws_iam_group.ssm_session_users.name
  users = [
    aws_iam_user.ivan1.name,
    aws_iam_user.assessment.name
  ]
}

resource "aws_iam_group_policy_attachment" "ssm_session_users" {
  group      = aws_iam_group.ssm_session_users.name
  policy_arn = aws_iam_policy.ssm_session_manager_policy.arn
}

output "ivan1_user" {
  value = aws_iam_user.ivan1.name
}

output "assessment_user" {
  value = aws_iam_user.assessment.name
}
