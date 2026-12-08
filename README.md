Group Name: Karvani

Members
- Kyle Zheng: kyz10@pitt.edu
- Sharvani Roy: shr176@pitt.edu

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

Amplify: hosts the web app
Cognito: allows users to sign up and sign in, we use the ID token to verify users
API Gateway: validates the users Cognito token and routes requests
Recipe Lambda: creates recipe and stores data in S3 and DynamoDB
EventBridge: called when recipes are created
Categorizer Lambda: summarizes recipe and labels cuisine type, difficulty, and totalMinutes. 
Assistant Lambda: Answers questions for user by calling Bedrock
Bedrock: uses data from recipe to help answer user questions

Repository Url: https://github.com/KyleZheng11/cs1660_recipe_organizer_karvani
