# What Jenkins may read. Load with: bao policy write jenkins jenkins-policy.hcl
path "secret/data/rubin/rubin-jenkins-control/*" {
  capabilities = ["read"]
}

path "secret/data/sonarqube/jenkins-token" {
  capabilities = ["read"]
}
