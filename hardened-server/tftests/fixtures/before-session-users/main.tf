# The two IAM users as separate resources, as the module had them before session_users.
resource "aws_iam_user" "ivan1" {
  name = "ivan1"
  path = "/"
}

resource "aws_iam_user" "assessment" {
  name = "assessment"
  path = "/"
}
