<!-- Moved out of the README. Contains the full deploy, teardown, service justification, security, and AI usage notes. -->
# RecipeBox: full project details


RecipeBox is a private recipe library. Users sign up, add recipes (ingredients and steps), and the backend uses Amazon Bedrock to label each recipe with a **cuisine**, **difficulty**, **total time**, and a short **summary**. Users can search and filter their own recipes, delete them, and ask a per-recipe AI assistant for substitutions and improvements. Recipes are per user: nobody else can see them, and the app never recommends recipes.


## Architecture

```mermaid
graph LR
    User[Browser] -->|HTTPS| Amplify[Amplify Hosting<br/>React app]
    User -->|sign up / log in / refresh| Cognito[Cognito<br/>user pool]
    User -->|HTTPS + ID token| APIGW[API Gateway<br/>REST API + Cognito authorizer]
    APIGW -.->|verifies token| Cognito

    APIGW --> API[Lambda: recipes-api]
    APIGW --> ASK[Lambda: assistant]

    API -->|recipe JSON| S3[(S3<br/>recipe documents)]
    API -->|index items| DDB[(DynamoDB<br/>recipe index + usage counter)]
    API -->|RecipeSaved event| EB[EventBridge<br/>custom bus + rule]

    EB --> CAT[Lambda: categorizer]
    CAT -->|labels + summary| BR[Bedrock]
    CAT --> S3
    CAT --> DDB

    ASK -->|recipe + question| BR
    ASK --> S3
    ASK --> DDB

    API -.->|logs + metrics| CW[CloudWatch<br/>alarms + dashboard]
    CAT -.-> CW
    ASK -.-> CW
    CW -->|alarm notifications| SNS[SNS topic]

    subgraph CI [CI/CD: GitHub Actions on every push to main]
        GH[GitHub Actions] -->|OIDC role, push image<br/>tagged with commit SHA| ECR[ECR]
        GH -->|update-function-code| API
        GH -->|update-function-code| CAT
        GH -->|update-function-code| ASK
    end
    ECR -.->|container image runs the 3 Lambdas| API
```

Every service is serverless and reached through its AWS endpoint.

### What happens when a user saves a recipe

1. The browser sends `POST /recipes` with the Cognito ID token. API Gateway rejects bad tokens with 401.
2. `recipes-api` validates the recipe and takes the user ID from the verified token's `sub` claim, never from the request.
3. It writes the full recipe JSON to S3 (`users/<sub>/recipes/<id>.json`) and an index item to DynamoDB with status `PENDING`.
4. It publishes a `RecipeSaved` event to EventBridge and returns right away.
5. EventBridge invokes `categorizer`, which asks Bedrock for cuisine, difficulty, total minutes, and a summary, validates the answer, and updates DynamoDB and S3. The status becomes `CATEGORIZED` (or `FAILED`, which the user can retry).
6. The page polls `GET /recipes/{id}` and shows the labels when they arrive.


## Repository layout

```
backend/                  Lambda container image (Python): app/recipes_api.py, categorizer.py, assistant.py, common.py
frontend/                 React + Vite app (Amplify JS library for Cognito)
infra/                    Terraform: one root module, one file per concern
scripts/deploy-frontend.sh  Builds the frontend and uploads it to Amplify Hosting
.github/workflows/        Build and Push workflow
docs/api.md               API contract
```

## Data model

**DynamoDB** (one table, pay per request). Partition key `userId` (the Cognito `sub`), sort key `sk`.

| Access pattern | How it is served |
|---|---|
| List my recipes, newest first | Query `userId`, `sk` begins with `RECIPE#` |
| Get one of my recipes | GetItem `userId`, `RECIPE#<id>` |
| Filter by cuisine / difficulty / max time | GSIs `by-cuisine`, `by-difficulty`, `by-time` (each keyed by `userId`) |
| Search by keyword | Query my partition, match the lowercase `searchText` in the Lambda |
| Count today's assistant messages | UpdateItem `userId`, `USAGE#<date>` (expires with a TTL) |

**S3:** private bucket, `users/<sub>/recipes/<recipeId>.json`. The browser never reads S3 directly; only the Lambdas do, through IAM roles.


## Security

- **Authentication:** Cognito user pool, email verification, SRP login (the password is never sent). API Gateway validates the token before any Lambda runs.
- **Authorization:** all DynamoDB queries use the token's `sub` as partition key and all S3 keys start with `users/<sub>/`. Another user's recipe returns 404.
- **IAM:** one execution role per Lambda, each limited to its own table, bucket prefix, event bus, log group, and Bedrock model. The CI role can only push to our ECR repository and update our three functions, and only for workflow runs on `main` of this repo.
- **Cost guards:** API Gateway throttling, a daily per-user cap on assistant messages (429 when reached), size limits on recipes, and a maximum output length on every Bedrock call.
- **Secrets:** none are needed. No credentials are in the repo; `*.tfvars`, state files, and `frontend/.env` are git-ignored.
- **Wildcards we could not avoid:**
  - `ecr:GetAuthorizationToken` on `*`: logging in to ECR is not tied to a repository.
  - `arn:aws:bedrock:*::foundation-model/...` (wildcard region): a cross-region inference profile can route a call to any of several regions, so the underlying model ARN must allow them.
  - `s3:...` on `.../users/*`: the prefix is per user and chosen at runtime, so the policy covers the `users/` prefix of this one bucket.
  - API Gateway permission `.../*/*`: allows any method and path of this one API to invoke its Lambdas.

## Prerequisites

- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html), configured for `us-east-1`
- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.10
- Docker, Node.js 20+ with npm, `zip`, `curl`
- [GitHub CLI](https://cli.github.com/) (to look up the repo ID), Python 3.14 (only to run the backend unit tests)
- **Bedrock model access** in your account, confirmed before you deploy: call the model you plan to use in the Bedrock console playground. Bedrock bills per token, so check the model's price first.

## Deploy

Run from the repository root.

**1. Remote state bucket (once)**

```bash
bash infra/bootstrap-state.sh itcc-tfstate-<id>
cd infra
terraform init -backend-config="bucket=itcc-tfstate-<id>"
```

**2. Fill in your variables**

```bash
cp terraform.tfvars.example terraform.tfvars   # then edit it
gh api repos/pitt-itcc/<repo-name> --jq '.id'  # the value for github_repo_id
git rev-parse HEAD                              # the commit SHA you will use as image_tag
```

Set `bedrock_model_id` and `bedrock_resource_arns` to the model you confirmed. Use the exact ARNs from the Bedrock console: a model ID starting with `us.` is an inference profile and needs both the profile ARN and the foundation-model ARN.

**3. Create the ECR repository and push a first image**

Lambda container functions need an image in ECR before they can be created, so this takes two steps.

```bash
terraform apply -target=aws_ecr_repository.backend
REPO=$(terraform output -raw ecr_repository_url)
TAG=$(git rev-parse HEAD)          # must equal image_tag in terraform.tfvars

aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin "${REPO%%/*}"
docker build --provenance=false --platform linux/amd64 -t "$REPO:$TAG" ../backend
docker push "$REPO:$TAG"
```

**4. Create everything else**

```bash
terraform apply
```

**5. Connect GitHub Actions**

Push to `main`. The **Build and Push** workflow builds the image, pushes it to ECR tagged with the commit SHA, and updates the three Lambdas.

**6. Deploy the frontend**

```bash
cd ..
bash scripts/deploy-frontend.sh
terraform -chdir=infra output -raw frontend_url
```

Open that URL, sign up (Cognito emails a verification code), and add a recipe.

**Optional:** set `alarm_email` in `terraform.tfvars` to get CloudWatch alarm emails (confirm the subscription link AWS sends). The dashboard is named `terraform output -raw dashboard_name` in the CloudWatch console.

## Test

```bash
API=$(terraform -chdir=infra output -raw api_url)
curl "$API/health"

cd backend
python3 -m unittest discover -s tests
```

For the full flow, use the frontend. To check privacy, sign in with a second account: it sees no recipes, and a recipe URL copied from the first account shows "Recipe not found".



## AI usage

Claude (claude.ai) helped build parts of this project. 

- **Backend** (`backend/`): Lambda handlers, validation, and unit tests were drafted with Claude and adjusted to the frontend's API contract.
- **Terraform** (`infra/`) and the deploy script: drafted with Claude, based on the course labs and assignment 3.
- **GitHub Actions workflow:** drafted with Claude from the course OIDC walkthrough and assignment 3's working workflow.
- **Frontend and Cognito module** (`frontend/`, `infra/cognito.tf`): 
- **Docs:** drafted with Claude and edited by the team.

How it was used: code generation, explanations, and troubleshooting. We cross-checked the output against the course repository and read the code before using it, and we can explain it in the demo.
