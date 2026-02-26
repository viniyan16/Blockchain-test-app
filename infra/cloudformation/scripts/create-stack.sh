#!/bin/bash -e

SCRIPTS_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && cd .. && pwd )"
ROOT_DIR="$( cd $SCRIPTS_DIR && cd .. && pwd )"


function printUsage() {
  echo "Usage:"
  echo "- With stack without parameters:"
  echo "  create-stack.sh <stack_name>"
  echo "- With stack template and parameters:"
  echo "  create-stack.sh <template_name> <environment_name>"
}

function deployResourcesToS3() {
  echo "Making sure latest templates are in S3"
  infra/cloudformation/scripts/deploy/deploy-templates.sh
}

templateHasParameters() {
  local template_file="$1"
  if grep -qE '^[[:space:]]*Parameters[[:space:]]*:' "$template_file"; then
    return 0
  fi
  return 1
}

validateTemplate() {
  local template_file="$1"
  echo "🔎 Validating template: $template_file"
  aws cloudformation validate-template --template-body "file://$template_file" >/dev/null
  echo "✅ Template is syntactically valid."
}

function showStack() {
  STACK_NAME="$1"
  echo "Stack creation initialized:"
  aws cloudformation \
    describe-stacks \
    --stack-name "$STACK_NAME"
}

createStack_NoParams() {
  local stack_name="$1"
  local template_file
  template_file="$(findTemplateFile "$stack_name")" || { echo "ERROR: Template for '$stack_name' not found in:
  - $DEFAULT_STACKS_DIR
  - $LEGACY_STACKS_DIR"; exit 1; }

  deployResourcesToS3
  validateTemplate "$template_file"

  echo "🧱 Creating stack '$stack_name' (no parameters) with $template_file"
  aws cloudformation create-stack \
    --stack-name "$stack_name" \
    --capabilities CAPABILITY_NAMED_IAM \
    --template-body "file://$template_file"

  showStack "$stack_name"
}


function createStack() {
  STACK_NAME="$1"
  STACK="$ROOT_DIR/stacks/$STACK_NAME.yml"
  if [ ! -f  "$STACK" ]; then
    echo "ERROR: Stack '$STACK_NAME' does not exist ($STACK)"
    printUsage
    exit
  fi



  deployResourcesToS3
##################################
  validateTemplate "$STACK"
##################################


  echo "Creating stack '$STACK_NAME' with $STACK"
  aws cloudformation \
    create-stack \
    --stack-name $STACK_NAME \
    --capabilities CAPABILITY_NAMED_IAM \
    --template-body file://$STACK \
    --parameters file://$ENVIRONMENT_CONFIG

  

  showStack $STACK_NAME
}

function createStackFromTemplateAndParams() {
  STACK_NAME="$1"
  STACK_TEMPLATE="$ROOT_DIR/cloudformation/stacks/$STACK_NAME.yml"
  if [ ! -f  "$STACK_TEMPLATE" ]; then
    echo "ERROR: Stack template '$STACK_NAME' does not exist ($STACK_TEMPLATE)"
    printUsage
    exit
  fi

  ENVIRONMENT_NAME="$2"
  if [ -z  "$ENVIRONMENT_NAME" ]; then
    printUsage
    exit
  fi

  ENVIRONMENT_CONFIG="infra/cloudformation/environments/$ENVIRONMENT_NAME/$STACK_NAME.json"
  if [ ! -f  "$ENVIRONMENT_CONFIG" ]; then
    echo "ERROR: Environment file '$ENVIRONMENT_NAME' does not exist"
    printUsage
    exit
  fi

  STACK_INSTANCE_NAME="$ENVIRONMENT_NAME-$STACK_NAME"

  deployResourcesToS3
  #################
  validateTemplate "$STACK_TEMPLATE"
  #################
  echo "Creating stack '$STACK_NAME' with '$STACK_TEMPLATE' "
  if templateHasParameters "$STACK_TEMPLATE" && [ -n "$ENVIRONMENT_CONFIG" ]; then
    echo "📦 Template has Parameters: sending --parameters $ENVIRONMENT_CONFIG"
    aws cloudformation create-stack \
      --disable-rollback \
      --stack-name "$STACK_INSTANCE_NAME" \
      --capabilities CAPABILITY_NAMED_IAM \
      --template-body file://"$STACK_TEMPLATE" \
      --parameters file://"$ENVIRONMENT_CONFIG"
  else 
    echo "ℹ️ Template has NO Parameters (or no env file): NOT sending --parameters"
    aws cloudformation create-stack \
      --disable-rollback \
      --stack-name "$STACK_INSTANCE_NAME" \
      --capabilities CAPABILITY_NAMED_IAM \
      --template-body file://"$STACK_TEMPLATE"
  fi

  showStack $STACK_INSTANCE_NAME
}

if [ -z "$1" ]; then
  printUsage
  exit
fi

if [ -z "$2" ]; then
  createStack $1
  exit
fi

createStackFromTemplateAndParams $1 $2
