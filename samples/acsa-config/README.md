# ACSA resource provider configuration

[enable-rp-on-arc.sh](enable-rp-on-arc.sh) creates or updates the `k8bridge`
ClusterRoleBinding, granting the Azure Arc Kubernetes resource bridge identity
the permissions defined by the existing `acsa-rp-role` ClusterRole.

## Prerequisites

- Bash, `kubectl`, `jq`, and Azure CLI.
- `kubectl` connected to the intended Arc-enabled cluster.
- The `acsa-rp-role` ClusterRole already installed.
- Permissions to read connected clusters and create the ClusterRoleBinding.
- Access to look up the resource bridge service principal in the cluster's
  Microsoft Entra tenant.

## Usage

Review the role permissions and the target Kubernetes context before running the
script. This changes cluster-wide access.

Look up the resource bridge service principal object ID:

```bash
az ad sp list \
  --filter "appId eq '319f651f-7ddb-4fc6-9857-7aef9250bd05'" \
  --query '[].id' -o tsv
```

Set `K8_BRIDGE` to the appropriate object ID, then run from the repository root:

```bash
export K8_BRIDGE="<resource-bridge-service-principal-object-id>"
bash samples/acsa-config/enable-rp-on-arc.sh
```
