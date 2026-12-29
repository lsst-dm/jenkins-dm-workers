# Jenkins cluster in `jenkins-prod-build`

Replaces the cluster in `prompt-proto` (`../prod`). Everything here is created new, with
its own state. Do not import anything from the old project.

Run Terraform by hand as a named admin. Atlantis is not set up for this project.

## Before the first apply

1. Request quota in `us-central1`. New projects start with almost none, and the pools
   stay empty without it: CPUs for C4D, C4, N4, C4A and N4A, and Hyperdisk Balanced
   capacity. Eight 32-CPU nodes of one family need 256 CPUs and about 7.2 TB of disk.
   The restore also needs about 2 TB of Persistent Disk SSD, which covers pd-balanced.
2. Create the state bucket. Only cluster admins should have access to it.

   ```bash
   gcloud config set project jenkins-prod-build
   gcloud storage buckets create gs://jenkins-prod-build-tf-state \
     --location=US --uniform-bucket-level-access --public-access-prevention
   gcloud storage buckets update gs://jenkins-prod-build-tf-state --versioning
   ```
3. If the project has a `default` network, delete it. Nothing here uses it, and its
   firewall rules allow SSH and RDP from anywhere.

## Apply

```bash
gcloud auth application-default login
gcloud services enable cloudresourcemanager.googleapis.com serviceusage.googleapis.com
terraform init

# First only the APIs and the transfer service account
terraform apply -target=data.google_storage_transfer_project_service_account.default
```

Give that account read access to the old buckets (step 2 of the bucket copy below), because
creating the copy jobs may already need it. Then apply the rest:

```bash
terraform plan -out=plan.out     # expect only additions: 0 to change, 0 to destroy
terraform apply plan.out
terraform output
```

Then connect with the command in the `get_credentials` output. It uses the DNS endpoint,
which needs a recent `gcloud` and the `container.clusters.connect` permission.

## Copy the EUPS and doxygen buckets

Terraform creates `jenkins-prod-build-<old name>` for `eups-prod`, `doxygen` and
`doxygen-dev`. They stay empty until their copy job is started. The steps below show
`eups-prod`; repeat steps 1, 3, 4 and 5 for each doxygen bucket you want to copy.
Files uploaded at or after `copy_cutoff` (start of 2026-12-23 UTC) are left out. If an
older file was replaced after the cutoff, neither version is copied.

1. List what will be left out. This only reads the old bucket:

   ```bash
   ./check_bucket_copy.py eups-prod > eups-prod.before.txt
   ```
2. Let the transfer service read the old buckets, if not done before the apply. Run this as an admin of `prompt-proto`:

   ```bash
   SA=$(terraform output -raw transfer_service_account)
   for b in eups-prod doxygen doxygen-dev; do
     for role in roles/storage.objectViewer roles/storage.legacyBucketReader; do
       gcloud storage buckets add-iam-policy-binding gs://$b --member="serviceAccount:$SA" --role=$role
     done
   done
   ```
3. Start its job, listed by `terraform output copy_jobs`, and wait for it to finish:

   ```bash
   gcloud transfer jobs run JOB_NAME --project jenkins-prod-build
   ```
4. Check the copy. It must end with `OK`:

   ```bash
   ./check_bucket_copy.py eups-prod jenkins-prod-build-eups-prod
   ```
5. Add the checked bucket to `public_buckets` and apply.
6. Repeat step 2 with `remove-iam-policy-binding` to take the access away again.

## Restore the Jenkins build history

Terraform makes the disk `jenkins-snapshot` from `pvc-jenkins-2026-11-20`. That needs
permission to use the snapshot in `prompt-proto`.

1. Before the first Helm install, copy the build records into a new Jenkins home:

   ```bash
   kubectl create namespace jenkins
   kubectl apply -f ../../agents-yaml/prod/restore/jenkins-history.yaml
   kubectl logs -n jenkins -f job/jenkins-history
   ```
2. Set `persistence.existingClaim: jenkins-home` in the prod Helm values and install.
3. Restart Jenkins once. On its first start with old build records, it does not show
   `seed-job` until it is restarted:

   ```bash
   kubectl rollout restart statefulset/jenkins -n jenkins
   ```
4. Build `seed-job` as an admin. Each job shows its old builds once it is created.
5. Remove the copy: delete the Job, then the `jenkins-snapshot` claim and volume. Then set
   `jenkins_snapshot = null` and apply.

## Before go-live

- Set `enable_arm_reservation = true`. The nightly's `jenkins-workers-arm-reserved`
  ComputeClass names a pool that exists only when this is on.
- Add the secrets Jenkins reads from Secret Manager to `jenkins_secret_ids`. Create the
  secrets first, with newly issued values.
- Change DNS to the addresses in the `ingress_ips` output.

## Not covered here

- Whatever serves `eups.lsst.cloud`. It is not in `../prod` either.
- The buckets `eups`, `eups-dev`, `eups-gc-storage-dev` and `doxygen-archive`.
- Kubernetes objects: ComputeClasses, StorageClasses, the cert-manager ClusterIssuer,
  the static agents' volumes and all Helm releases.
