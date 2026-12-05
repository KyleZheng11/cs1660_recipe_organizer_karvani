# One image, three Lambda functions (same trick as week 11): each function
# overrides CMD through image_config.command in Terraform, so the CMD below is
# only the default.
#
# No dependencies to install: the handlers use only the standard library plus
# boto3, and boto3 already ships in the Lambda base image (week 11 relies on
# the same thing). If you add a dependency, switch to the two-stage uv
# Dockerfile from week-07/lambda and run `uv lock` first.
FROM public.ecr.aws/lambda/python:3.14

COPY ./app ${LAMBDA_TASK_ROOT}/app

CMD ["app.recipes_api.handler"]
