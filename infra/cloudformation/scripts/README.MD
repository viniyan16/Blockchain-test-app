# DNS records and Certificate creation

### If you did not request the certificate, set the hosted zone and pointed the NS servers from the DNS to Route 53 yet, you can run this command to request the certificate
´´´
aws acm request-certificate \
  --region us-east-1 \
  --domain-name example.com \
  --subject-alternative-names "*.example.com" \
  --validation-method DNS
´´´

### After this, create the hosted zone with the following command, and after this, point the NS servers to Route 53 in the console.
´´´
aws route53 create-hosted-zone \
  --name example.com \
  --caller-reference "$(date +%s)" \
  --hosted-zone-config Comment="Public zone for example.com",PrivateZone=false
´´´
### After doing this, you will need to copy the hosted zone ID and place it in the environment files inside infra/cloudformation/environments, including the respective record name.
-----------------------------------------------------------------------------------------------------
# Infra


### To create the infra from scratch, first run the infra/cloudformation/scripts/deploy/create-ecr-repo.sh following this command:
´´´
./deploy/create-ecr-repo.sh {repo_name} us-east-2 (or the equivalent region) true (if you want to create it with the cleanup policy, which is advised)
´´´

### You can check the environment variables for dev and prod scenarios in the following folder:
´´´
infra/cloudformation/environments
´´´

### After this, run the pipeline 1 time to push the image to the ECR. After doing this, the pipe will fail, and you can create the stack using this command:
´´´
./create-stack all-infra-stack dev (you can also run in for the "prod" environment)
´´´

### If you ever need to change something in the infrastructure, you need to run the update-stack script, and for this you need to have jq installed, if you do not have, you can run these commands to install
```
curl -L https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64 -o jq
chmod +x jq
sudo mv jq /usr/local/bin/jq
jq --version
```

### You will also need the most recent version of the AWS CLI, you can run these commands to install
```
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip awscliv2.zip
sudo ./aws/install --update
```

### With all the depedencies, you can run it like this 
´´´
./update-stack.sh all-infra-stack dev (or prod)
´´´

### The script will raise an alert if any deletion or replacement action is included in the changeset, but you can also double check by searching for these terms in the changesets folder:
´´´
"Action": "Remove"
"Replacement": "True"
"Replacement": "Conditional"
´´´

### After checking for any deletion/replacement actions, you can proceed to update the stack by answering "y" when it prompts:
´´´
Do you want to execute this changeset? [y/n]:
´´´