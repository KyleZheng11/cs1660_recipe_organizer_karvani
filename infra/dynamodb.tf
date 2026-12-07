# Access patterns first (week 10), then the table that serves them:
#
#   | Access pattern                           | Operation                                          |
#   |------------------------------------------|----------------------------------------------------|
#   | List my recipes, newest first            | Query(userId, begins_with(sk, "RECIPE#")), reverse |
#   | Get one of my recipes                    | GetItem(userId, "RECIPE#<id>")                     |
#   | My recipes of one cuisine                | Query GSI by-cuisine(userId, cuisine)              |
#   | My recipes of one difficulty             | Query GSI by-difficulty(userId, difficulty)        |
#   | My recipes under N minutes               | Query GSI by-time(userId, totalMinutes <= N)       |
#   | Search my recipes by keyword             | Query my partition, filter searchText in the Lambda|
#   | Count today's assistant messages         | UpdateItem(userId, "USAGE#<date>")                 |
#
# Same shape as the week-10 orders table: the owner's ID is the partition key (so a
# query can only ever return one user's data), and the sort key sorts by time.
# Recipe IDs start with a millisecond timestamp, like week 10's "<ISO date>#<id>".

resource "aws_dynamodb_table" "recipes" {
  name         = local.name
  billing_mode = "PAY_PER_REQUEST"

  hash_key  = "userId" # the Cognito `sub` claim
  range_key = "sk"     # "RECIPE#<time-sortable id>" or "USAGE#<yyyy-mm-dd>"

  # only key attributes go here, everything else is schemaless
  attribute {
    name = "userId"
    type = "S"
  }
  attribute {
    name = "sk"
    type = "S"
  }
  attribute {
    name = "cuisine"
    type = "S"
  }
  attribute {
    name = "difficulty"
    type = "S"
  }
  attribute {
    name = "totalMinutes"
    type = "N"
  }

  # Sparse indexes: a recipe appears here only after the categorizer sets these attributes.
  global_secondary_index {
    name            = "by-cuisine"
    hash_key        = "userId"
    range_key       = "cuisine"
    projection_type = "ALL"
  }
  global_secondary_index {
    name            = "by-difficulty"
    hash_key        = "userId"
    range_key       = "difficulty"
    projection_type = "ALL"
  }
  global_secondary_index {
    name            = "by-time"
    hash_key        = "userId"
    range_key       = "totalMinutes"
    projection_type = "ALL"
  }

  # old daily usage counters delete themselves
  ttl {
    attribute_name = "expiresAt"
    enabled        = true
  }

  deletion_protection_enabled = false # dev: so terraform destroy works
}
