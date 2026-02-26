  #!/bin/bash -e

set -e

set -euo pipefail

# --- force AWS CLI v2 path 
export PATH="/usr/local/bin:$PATH"
AWS_BIN="${AWS_BIN:-$(command -v aws)}"

echo "Using AWS: $AWS_BIN"
"$AWS_BIN" --version || { echo "AWS CLI not found"; exit 1; }

SCRIPTS_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && cd .. && pwd )"
ROOT_DIR="$( cd $SCRIPTS_DIR && cd .. && pwd )"

STATUS_DIR="infra/cloudformation/scripts/changesets"


function printUsageAndExit() {
  echo "Usage:"
  echo "- With stack without parameters:"
  echo "  update-stack.sh <stack_name>"
  echo "- With stack template and parameters:"
  echo "  update-stack.sh <template_name> <environment_name>"
  exit 1
}

function deployResourcesToS3() {
  echo "Making sure latest templates are in S3"
  infra/cloudformation/scripts/deploy/deploy-templates.sh
}

saveFullChangeSetToFile() {
  local stack_name="$1" change_set_name="$2" outfile="$3"

  local next_token="" first_page=1 page
  local summary_written=0

  # arquivo temporário de Changes
  local tmp_changes
  tmp_changes="$(mktemp)"
  : > "$tmp_changes"

  while : ; do
    if [ "$first_page" -eq 1 ]; then
      page=$("$AWS_BIN" cloudformation describe-change-set \
        --stack-name "$stack_name" \
        --change-set-name "$change_set_name" \
        --output json) 
      first_page=0
    else
      page=$("$AWS_BIN" cloudformation describe-change-set \
        --stack-name "$stack_name" \
        --change-set-name "$change_set_name" \
        --next-token "$next_token" \
        --output json) 
    fi

    if [ $summary_written -eq 0 ]; then
      echo "$page" | jq '{
        Summary: {
          StackName, ChangeSetName, Status, StatusReason, ExecutionStatus, CreationTime, Capabilities
        }
      }' > "$outfile"
      summary_written=1
    fi

    local changes
    changes=$(echo "$page" | jq -c '.Changes // []')
    if [ ! -s "$tmp_changes" ]; then
      echo "$changes" > "$tmp_changes"
    else
      jq -c --argjson new "$changes" '. + $new' "$tmp_changes" > "${tmp_changes}.new" && mv "${tmp_changes}.new" "$tmp_changes"
    fi

    next_token=$(echo "$page" | jq -r '.NextToken // empty')
    [ -z "$next_token" ] && break
  done

  changes_json="$(cat "$tmp_changes")"
  jq --argjson ch "$changes_json" '. + {Changes: $ch}' "$outfile" > "${outfile}.new" && mv "${outfile}.new" "$outfile"
  rm -f "$tmp_changes"
}


# Paginate describe-change-set and dump to a temp JSON file (with nested changes)
fetchFullChangeSet() {
  local stack_name="$1" change_set_name="$2" tmpfile="$3"

  : > "$tmpfile"
  local next_token="" first_page=1 page changes

  while : ; do
    if [ "$first_page" -eq 1 ]; then
      page=$("$AWS_BIN" cloudformation describe-change-set \
        --stack-name "$stack_name" \
        --change-set-name "$change_set_name" \
        --output json)
      first_page=0
    else
      page=$("$AWS_BIN" cloudformation describe-change-set \
        --stack-name "$stack_name" \
        --change-set-name "$change_set_name" \
        --next-token "$next_token" \
        --output json)
    fi

    changes=$(echo "$page" | jq -c '.Changes // []')
    if [ ! -s "$tmpfile" ]; then
      echo "$changes" > "$tmpfile"
    else
      jq -c --argjson new "$changes" '. + $new' "$tmpfile" > "${tmpfile}.new" && mv "${tmpfile}.new" "$tmpfile"
    fi

    next_token=$(echo "$page" | jq -r '.NextToken // empty')
    [ -z "$next_token" ] && break
  done
}


printDeletionWarningsOnly() {
  local stack_name="$1" change_set_name="$2"

  if ! command -v jq >/dev/null 2>&1; then
    return 0
  fi

  local TMP_CHANGES
  TMP_CHANGES="$(mktemp)"
  fetchFullChangeSet "$stack_name" "$change_set_name" "$TMP_CHANGES"

  local deletes_table
  deletes_table=$(jq -r '
    [.[] | select(.ResourceChange.Action=="Remove")] |
    if length==0 then "" else
      (["LogicalResourceId","ResourceType","Scope"] | @tsv),
      (.[] | [.ResourceChange.LogicalResourceId,
               .ResourceChange.ResourceType,
               ((.ResourceChange.Scope // [])|join(","))] | @tsv)
    end' "$TMP_CHANGES")

  if [ -n "$deletes_table" ]; then
    echo
    echo "⚠️  CHANGE SET CONTÉM DELEÇÕES (Action=Remove):"
    echo "----------------------------------------------"
    echo -e "$deletes_table" | column -t -s $'\t'
    echo
  fi

  rm -f "$TMP_CHANGES"
}



reviewAndExecuteChangeSet() {
  local STACK_NAME="$1" CHANGE_SET_NAME="$2"

  "$AWS_BIN" cloudformation wait change-set-create-complete \
    --stack-name "$STACK_NAME" \
    --change-set-name "$CHANGE_SET_NAME" || true

  local ts
  ts="$(date +%Y%m%d-%H%M%S)"
  local STATUS_FILE="$STATUS_DIR/${STACK_NAME}__${CHANGE_SET_NAME}__${ts}.json"
  saveFullChangeSetToFile "$STACK_NAME" "$CHANGE_SET_NAME" "$STATUS_FILE"
  echo "📄 Change Set status saved in: $STATUS_FILE"

  if command -v jq >/dev/null 2>&1; then
    has_remove=$(jq -e '.Changes[]? | select(.ResourceChange.Action=="Remove")' "$STATUS_FILE" >/dev/null 2>&1 && echo 1 || echo 0)
    has_replacement=$(jq -e '.Changes[]? | select(.ResourceChange.Replacement=="True" or .ResourceChange.Replacement=="Conditional")' "$STATUS_FILE" >/dev/null 2>&1 && echo 1 || echo 0)
    has_recreation=$(jq -e '.Changes[]? | select([.ResourceChange.Details[]?.Target.RequiresRecreation] | any(.=="Always" or .=="Conditionally"))' "$STATUS_FILE" >/dev/null 2>&1 && echo 1 || echo 0)

    if [ "$has_remove" -eq 1 ]; then
      echo "⚠️  Encontrado Action=Remove (deleção de recurso)."
    fi
    if [ "$has_replacement" -eq 1 ]; then
      echo "⚠️  Replacement=True/Conditional (recriação de recurso)."
    fi
    if [ "$has_recreation" -eq 1 ]; then
      echo "⚠️  RequiresRecreation=Always/Conditionally em alguma mudança."
    fi
  fi

  printDeletionWarningsOnly "$STACK_NAME" "$CHANGE_SET_NAME"

  echo -n "Do you want to execute this changeset? [y/n]: "
  read -r executeChangeset

  if [ "$executeChangeset" = "y" ]; then
    echo -n "Applying changes"
    "$AWS_BIN" cloudformation execute-change-set \
      --stack-name "$STACK_NAME" \
      --change-set-name "$CHANGE_SET_NAME"

    "$AWS_BIN" cloudformation wait stack-update-complete \
      --stack-name "$STACK_NAME" || true
    echo -n "Done"
  else
    "$AWS_BIN" cloudformation delete-change-set \
      --stack-name "$STACK_NAME" \
      --change-set-name "$CHANGE_SET_NAME" || true
  fi
}


function createChangeSetFromStack() {
  STACK_NAME=$1
  STACK_TEMPLATE="$ROOT_DIR/stacks/$STACK_NAME.yml"

  if [ ! -f $STACK_TEMPLATE ]; then
    echo "Template file $STACK_TEMPLATE does not exist"
    printUsageAndExit
  fi

  deployResourcesToS3

  CHANGE_SET_NAME="$STACK_NAME-$(git rev-parse --short HEAD)"

  echo "Creating change set '$STACK_NAME' ..."
  aws cloudformation \
    create-change-set \
    --stack-name $STACK_NAME \
    --change-set-name $CHANGE_SET_NAME \
    --capabilities CAPABILITY_NAMED_IAM \
    --include-nested-stacks \
    --template-body file://$STACK_TEMPLATE

  reviewAndExecuteChangeSet $STACK_NAME $CHANGE_SET_NAME
}

function createChangeSetFromStackTemplateAndVariables() {
  STACK_NAME="$1"
  STACK_TEMPLATE="infra/cloudformation/stacks/$STACK_NAME.yml"

  if [ ! -f  "$STACK_TEMPLATE" ]; then
    echo "ERROR: Stack template '$STACK_NAME' does not exist"
    printUsageAndExit
  fi

  ENVIRONMENT_NAME="$2"
  if [ -z  "$ENVIRONMENT_NAME" ]; then
    printUsageAndExit
  fi
  ENVIRONMENT_CONFIG="infra/cloudformation/environments/$ENVIRONMENT_NAME/$STACK_NAME.json"
  if [ ! -f  "$ENVIRONMENT_CONFIG" ]; then
    echo "ERROR: Environment file '$ENVIRONMENT_NAME' does not exist"
    printUsageAndExit
  fi

  deployResourcesToS3

  STACK_INSTANCE_NAME="$ENVIRONMENT_NAME-$STACK_NAME"
  CHANGE_SET_NAME="$STACK_INSTANCE_NAME-$(git rev-parse --short HEAD)"

  echo "Creating change set '$STACK_NAME' ..."
  aws cloudformation \
    create-change-set \
    --stack-name $STACK_INSTANCE_NAME \
    --change-set-name $CHANGE_SET_NAME \
    --capabilities CAPABILITY_NAMED_IAM \
    --include-nested-stacks \
    --template-body file://$STACK_TEMPLATE \
    --parameters file://$ENVIRONMENT_CONFIG

  reviewAndExecuteChangeSet $STACK_INSTANCE_NAME $CHANGE_SET_NAME
}

if [ -z "$1" ]; then
  printUsageAndExit
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "WARNING: 'jq' not found. This script needs jq for nested change-set analysis. Install with: sudo apt-get install jq (ou brew install jq)."
fi

if [ -z $2 ]; then
  createChangeSetFromStack $1
else
  createChangeSetFromStackTemplateAndVariables $1 $2
fi
