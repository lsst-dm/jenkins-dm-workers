# OpenBao Guide

This repository contains the configuration and operational procedures for Openbao, an open-source credentials manager forked from Hashicorp Vault.

In our infrastructure, Openbao serves credentials used by Jenkins.

* **Access URL:** [https://ci-vault.lsst.cloud](https://ci-vault.lsst.cloud)

---

## Login

Administrative credentials and recovery keys are stored securely in the jenkins-prod-build project in Google Secrets Manager.

* **Secret Name:** `vault-creds`
* **Contents:**
    * **Token:** Current login token for administrative access.
    * **Unseal Keys:** Required to unseal the vault - the vault will become sealed after every google cloud node upgrade.

---
## First Install in a New Cluster

The KMS key and service account come from `terraform/jenkins-prod-build`. Keep the release
name and the namespace both `openbao`: Jenkins and Workload Identity use them.

1. Install without the public ingress. The pod stays `0/1` until step 2.
   ```bash
   helm install openbao openbao/openbao --version 0.30.4 -n openbao --create-namespace \
     -f values-openbao.yaml --set server.ingress.enabled=false
   ```
2. Initialize it, and store the recovery keys and root token in `vault-creds`. Never paste
   them anywhere else.
   ```bash
   gcloud secrets create vault-creds --project jenkins-prod-build --replication-policy=automatic
   (umask 077; kubectl exec -n openbao openbao-0 -- bao operator init \
     -recovery-shares=5 -recovery-threshold=3 -format=json > ~/vault-creds.json)
   gcloud secrets versions add vault-creds --project jenkins-prod-build --data-file="$HOME/vault-creds.json"
   gcloud secrets versions access latest --secret vault-creds --project jenkins-prod-build \
     | cmp - ~/vault-creds.json && rm ~/vault-creds.json
   ```
3. Set up what Jenkins needs. `bao login` asks for the root token.
   ```bash
   kubectl exec -i -n openbao openbao-0 -- sh -c 'cat > /tmp/jenkins-policy.hcl' < jenkins-policy.hcl
   kubectl exec -it -n openbao openbao-0 -- sh
   bao login
   bao secrets enable -path=secret -version=2 kv
   bao auth enable approle
   bao policy write jenkins /tmp/jenkins-policy.hcl
   bao write auth/approle/role/jenkins token_policies=jenkins token_ttl=20m token_max_ttl=1h \
     secret_id_ttl=0 secret_id_num_uses=0
   rm -f ~/.vault-token ~/.bao-token; exit
   ```
4. Load the credentials. `--check` lists what is missing without asking for anything.
   ```bash
   kubectl port-forward -n openbao svc/openbao 8200:8200    # in another terminal
   ./load_jenkins_secrets.py ../../../jenkins-dm-jobs/seeds/gcp-values/values.yaml
   ```
5. Turn the ingress on after cert-manager is installed and DNS points at the new address:
   run the upgrade below, which leaves out `server.ingress.enabled=false`.

---
## Upgrade Helm Procedure

We use the official Openbao Helm chart for deployments.

Chart Source: [Openbao](https://artifacthub.io/packages/helm/openbao/openbao)

Namespace: `openbao`

### Add the official repository
```bash
helm repo add openbao https://openbao.github.io/openbao-helm
helm repo update
```

### Upgrade the release
Use the values file listed in this repo.
```bash
helm upgrade openbao openbao/openbao -n openbao -f values-openbao.yaml --force-conflicts
```

---

## Auto-Unsealing the Vault
Google KMS has been configured to auto-unseal the vault in the event of a restart of the pod. Since enabled, manual unsealing should not be required. The auto-unseal is configured in the openbao helm chart, and on google cloud a keyring and crypto key have been set up. 

## Manuall Unsealing the Vault

If the Openbao pod is in a `Running` state but shows `0/1` ready, it is likely sealed. While sealed, the vault is encrypted and cannot serve requests to Jenkins, breaking Jenkins runs. The macs will also be unable to connect to Jenkins.

### 1. Check Sealed Status
Exec into the pod to verify the current status:
```bash
kubectl exec -it <openbao-pod-name> -n openbao -- sh
bao status
``` 
This will show if the pod is initialized but sealed.
### 2. Unseal the Vault
Unseal the vault:
```bash
bao operator unseal
```
Use the unseal keys listed in `vault-creds` in GSM when prompted, you will have to do the command three times for the three keys. Do `bao status` at the end to check if vault is now unsealed. The pod should now be in a `Running` `1/1` state.



