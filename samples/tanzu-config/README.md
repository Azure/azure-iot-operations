# Tanzu namespace configuration

[psa.yaml](psa.yaml) configures the Azure Arc and Azure IoT Operations namespaces
for Tanzu deployments.

The manifest sets the Pod Security Admission `enforce` and `audit` levels to
`privileged` for all six namespaces. It does not configure a restricted security
posture. Review the manifest and your cluster's security requirements before
applying it.

With `kubectl` connected to the intended Tanzu cluster and permissions to manage
namespaces, run from the repository root:

```bash
kubectl apply -f samples/tanzu-config/psa.yaml
```
