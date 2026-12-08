### Group Name: Karvani

### Members
- Kyle Zheng: kyz10@pitt.edu
- Sharvani Roy: shr176@pitt.edu

### Repository Url: https://github.com/KyleZheng11/cs1660_recipe_organizer_karvani

## Architecture Diagram of Deployed System

```mermaid
flowchart TB
    User["User<br/>Submits a recipe or asks a question"] --> Amplify["Amplify<br/>Hosts the web app"]
    Amplify --> Cognito["Cognito<br/>Sign-up and sign-in"]
    Amplify -->|Requests with ID token| API["API Gateway<br/>Validates tokens and routes requests"]
    Cognito -.->|User pool| API

    API -->|Recipe requests| Recipes["Recipe Lambda<br/>Recipe API"]
    Recipes -->|RecipeSaved| Events["EventBridge"]
    Events --> Categorizer["Categorizer Lambda<br/>Summarizes and labels recipes"]
    API -->|Recipe questions| Assistant["Assistant Lambda<br/>Answers questions"]

    Recipes -->|Recipe documents| S3["Private S3 bucket"]
    Recipes -->|Recipe index and status| DB["DynamoDB"]
    Categorizer -->|Reads recipe| S3
    Categorizer -->|Generates summary and labels| Bedrock["Bedrock<br/>Amazon Nova 2 Lite"]
    Categorizer -->|Updates labels and status| DB
    Assistant -->|Reads recipe| S3
    Assistant -->|Checks ownership and usage| DB
    Assistant -->|Generates answer| Bedrock

    classDef frontend fill:#393480,stroke:#9990df,color:#fff
    classDef background fill:#095344,stroke:#54ad98,color:#fff
    classDef shared fill:#41413d,stroke:#979791,color:#fff
    class Amplify,Cognito,API,Recipes,Assistant frontend
    class Events,Categorizer background
    class User,S3,DB,Bedrock shared
```

## Components

| Component | What it does |
|---|---|
| Amplify Hosting | hosts the web app |
| Cognito | handles sign-up, email verification, login, and logout; we use the ID token to verify users |
| API Gateway (REST API) | validates the users Cognito token and routes requests |
| Lambda: `recipes-api` | creates, stores, lists, gets, and deletes recipes, and applies the search and filters; runs from a container image |
| Lambda: `categorizer` | runs in the background after a recipe is saved; asks Bedrock for cuisine, difficulty, total time, and a summary, then stores them |
| Lambda: `assistant` | answers questions about one recipe by sending the recipe and the question to Bedrock |
| S3 | stores each recipe as a JSON document, under `users/<user id>/recipes/`; the bucket is private |
| DynamoDB | stores a small index of each user's recipes (title, labels, status) used for listing, filtering, and search, plus the daily assistant counter |
| EventBridge | called when recipes are created, so saving a recipe does not wait for the AI |
| Bedrock | AI model used for categorizing recipes and for the assistant. |
| ECR | stores the container image that runs all three Lambdas |
| GitHub Actions | On every push to `main`, builds the image, pushes it to ECR tagged with the commit SHA (authenticating with an OIDC role), and updates the Lambdas. |
| CloudWatch | on errors and Bedrock usage, a dashboard |

## How requests flow

**Saving a recipe**

1. The browser sends `POST /recipes` with the user's Cognito ID token.
2. API Gateway checks the token and passes the request to `recipes-api`.
3. `recipes-api` reads the user ID from the verified token, writes the recipe to S3 and an index item to DynamoDB (status `PENDING`), and publishes a `RecipeSaved` event.
4. It returns immediately. EventBridge starts `categorizer`, which asks Bedrock for the labels and summary and updates DynamoDB and S3 (status `CATEGORIZED`).
5. The page checks every few seconds and shows the labels when they are ready.

**Listing, filtering, and searching:** `GET /recipes` goes through API Gateway to `recipes-api`, which queries only the signed-in user's items in DynamoDB. Another user's recipes are never returned, and asking for one gives a 404.

**Asking the assistant:** `POST /recipes/{id}/assistant` goes through API Gateway to `assistant`, which checks the recipe belongs to the user, counts the message against the daily limit, loads the recipe from S3, and returns Bedrock's answer.

**Deploying a code change:** a push to `main` starts GitHub Actions, which builds the image, pushes it to ECR, and points the three Lambdas at it.

## Repositories

Repository Url: https://github.com/KyleZheng11/cs1660_recipe_organizer_karvani

### AI Usage
- We used LLMs to help us write the code for all parts of this project, however we created the design of our project including infrastructure and how all AWS services will work together on our own. 


Refer to docs/project-details.md for more details on setup
