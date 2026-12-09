### Group Name: Karvani

### Members
- Kyle Zheng: kyz10@pitt.edu
- Sharvani Roy: shr176@pitt.edu

### Repository Url: https://github.com/KyleZheng11/cs1660_recipe_organizer_karvani

## Architecture Diagram of Deployed System

```mermaid
graph LR
    User[Browser] -->|HTTPS| Amplify[Amplify Hosting<br/>React app]
    User -->|sign up / log in| Cognito[Cognito<br/>user pool]
    User -->|HTTPS + ID token| APIGW[API Gateway<br/>REST API + Cognito authorizer]
    APIGW -.->|verifies token| Cognito

    APIGW --> API[Lambda: recipes-api]
    APIGW --> ASK[Lambda: assistant]

    API -->|recipe JSON| S3[(S3)]
    API -->|index items| DDB[(DynamoDB)]
    API -->|RecipeSaved event| EB[EventBridge]

    EB --> CAT[Lambda: categorizer]
    CAT --> BR[Bedrock]
    CAT --> S3
    CAT --> DDB

    ASK --> BR
    ASK --> S3
    ASK --> DDB

    API -.->|logs + metrics| CW[CloudWatch<br/>alarms + dashboard]
    CAT -.-> CW
    ASK -.-> CW
    APIGW -.->|request + error metrics| CW
    EB -.->|delivery metrics| CW
    CW -->|alarm notifications| SNS[SNS]

    subgraph CI [GitHub Actions, on every push to main]
        GH[GitHub Actions] -->|OIDC role, push image<br/>tagged with commit SHA| ECR[ECR]
        GH -->|update-function-code| API
        GH -->|update-function-code| CAT
        GH -->|update-function-code| ASK
    end
    API -.->|pulls image| ECR
    CAT -.->|pulls image| ECR
    ASK -.->|pulls image| ECR
```

Arrows point from the caller to the thing being called, and every call gets its answer (or its error) back along the same path, so replies are not drawn. Dotted arrows are supporting calls (token checks, logs and metrics, pulling the image).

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
