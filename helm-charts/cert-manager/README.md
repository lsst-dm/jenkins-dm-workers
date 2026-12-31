# cert-manager

Issues and renews the HTTPS certificates of the Ingresses in this cluster.

```bash
helm repo add jetstack https://charts.jetstack.io && helm repo update
helm install cert-manager jetstack/cert-manager --version v1.22.0 \
  -n cert-manager --create-namespace --set crds.enabled=true --wait
kubectl apply -f cluster-issuer.yaml
kubectl get clusterissuer        # READY must be True
```

## New Ingress

The Google load balancer is not set up until the TLS secret named in the Ingress exists,
and cert-manager needs the load balancer to get the certificate. Create a temporary
certificate first, before the Ingress. cert-manager replaces it. For Jenkins:

```bash
openssl req -x509 -newkey rsa:2048 -nodes -days 7 -subj "/CN=ci.lsst.cloud" \
  -keyout tmp.key -out tmp.crt
kubectl create secret tls jenkins-tls -n jenkins --cert=tmp.crt --key=tmp.key
rm tmp.key tmp.crt
```
