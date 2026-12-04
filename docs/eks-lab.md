# EKS lab: the best-window API on Amazon EKS

A same-day lab, run on **1 December 2026**: build an EKS cluster with Terraform, deploy the
best-window Helm chart on it, check that it serves real data, then destroy everything.
The cluster no longer exists (it bills by the hour). This page keeps the evidence.

Code: [`labs/eks/`](../labs/eks/) · Chart: [`charts/best-window/`](../charts/best-window/) ·
API: [`services/best-window/`](../services/best-window/)

## What was built

```mermaid
flowchart LR
  subgraph PC["My workstation"]
    TF["Terraform<br/>labs/eks"]
    DOCKER["docker build + push<br/>best-window:0.2.0"]
    KCTL["kubectl / helm<br/>(SSO credentials)"]
  end

  subgraph AWS["AWS · eu-west-3 · created and destroyed the same day"]
    ECR[("ECR<br/>immutable tags · scan on push · KMS")]
    API["EKS control plane<br/>Kubernetes 1.36<br/>API open to one /32 only"]
    subgraph VPC["VPC 10.20.0.0/16 · 2 public subnets · no NAT"]
      NODE["Managed node group<br/>1 × t3.medium"]
      PODS["best-window Pods ×2<br/>non-root · probes"]
    end
  end

  CF["CloudFront<br/>watt-next site · latest.json"]

  TF -- "48 resources" --> API
  TF --> ECR
  DOCKER -- "push" --> ECR
  KCTL -- "helm install<br/>(image from ECR)" --> API
  API --> NODE
  NODE -- "pull image<br/>(node role: ECR read-only)" --> ECR
  NODE --> PODS
  PODS -- "HTTPS GET latest.json" --> CF
  KCTL -. "port-forward + curl" .-> PODS
```

- **Network:** a VPC with two public subnets in two Availability Zones and **no NAT gateway**
  (~$35/month saved): the node gets a public IP to reach ECR and the EKS API.
  *SIMPLIFICATION: in production, nodes go in private subnets behind NAT or VPC endpoints.*
- **Cluster:** `terraform-aws-modules/eks` 21.30.2, Kubernetes 1.36, add-ons vpc-cni, kube-proxy
  and coredns, one managed node group (t3.medium). The API endpoint is public but **restricted to
  a single IP** (`my_ip_cidr`, validated as a /32 and passed with `-var`, never stored in the repo).
- **Access:** my IAM Identity Center (SSO) role becomes cluster admin through an EKS access entry.
  No access keys anywhere.
- **Registry:** an ECR repository with immutable tags, scan on push and KMS encryption
  (AWS-managed key, no monthly fee).

## Evidence (terminal outputs, 1 Dec 2026)

Account ID and the node's public IP are redacted.

**1. Terraform builds the platform**
```
Apply complete! Resources: 48 added, 0 changed, 0 destroyed.

Outputs:

cluster_name = "watt-next-lab"
ecr_repository_url = "<ACCOUNT_ID>.dkr.ecr.eu-west-3.amazonaws.com/watt-next/best-window"
```

**2. kubectl talks to EKS, and the node is ready**
```
$ kubectl config current-context
arn:aws:eks:eu-west-3:<ACCOUNT_ID>:cluster/watt-next-lab

$ kubectl get nodes -o wide
NAME                                        STATUS   ROLES    AGE     VERSION               INTERNAL-IP   EXTERNAL-IP   OS-IMAGE                        KERNEL-VERSION                            CONTAINER-RUNTIME
ip-10-20-1-158.eu-west-3.compute.internal   Ready    <none>   4m18s   v1.36.5-eks-9adbfea   10.20.1.158   <public-ip>   Amazon Linux 2023.12.20261118   6.18.62-127.179.amzn2023.x86_64 (amd64)   containerd://2.3.7+unknown
```

**3. The node role can pull images, nothing more from ECR**
```
$ aws iam list-attached-role-policies --role-name <node-role> --query 'AttachedPolicies[].PolicyName' --output table
|  AmazonEKS_CNI_Policy                |
|  AmazonEC2ContainerRegistryReadOnly  |
|  AmazonEKSWorkerNodePolicy           |
```

**4. The same Helm chart as on minikube, with one value changed**
```
$ helm install best-window charts/best-window --set image.repository="$ECR_URL"

$ kubectl get pods -o wide
NAME                           READY   STATUS    RESTARTS   AGE   IP            NODE
best-window-7b48b974d5-gwzx7   1/1     Running   0          15s   10.20.1.130   ip-10-20-1-158.eu-west-3.compute.internal
best-window-7b48b974d5-n62gz   1/1     Running   0          15s   10.20.1.6     ip-10-20-1-158.eu-west-3.compute.internal
```
The Pods get **real VPC addresses** (10.20.1.x, from the subnet): that's the VPC CNI at work.

**5. The API answers from the cluster, with live grid data**
```
$ kubectl port-forward svc/best-window 8080:80
$ curl -s "localhost:8080/best-window?hours=2"
{"version": "0.2.0", "hours": 2, "window_start": "2026-12-01T01:30:00+00:00", "window_last_reading": "2026-12-01T03:15:00+00:00", "avg_g_co2_per_kwh": 33.0, "based_on": "observed data, last 24 h"}
```
The cleanest 2 hours of the previous 24 were overnight (02:30 to 04:15 Paris time), at about
33 gCO₂/kWh.

**6. Everything destroyed the same day, and checked**
```
$ helm uninstall best-window
$ terraform -chdir=labs/eks destroy
Plan: 0 to add, 0 to change, 48 to destroy.
...
$ aws eks list-clusters --region eu-west-3          → "clusters": []
$ aws ec2 describe-instances (pending/running)       → (none)
$ aws ec2 describe-vpcs (tag Name=watt-next-lab)     → (none)
```
`helm uninstall` comes first on purpose: anything Kubernetes creates in AWS (a load balancer for a
`LoadBalancer` Service, an EBS volume for a PersistentVolumeClaim) is not in Terraform's state, and
would block the VPC deletion and keep billing.

## Cost

About one hour of cluster time: **~$0.20 estimated** (EKS control plane ~$0.10/hour + one t3.medium
+ public IPv4 addresses). The rest of watt-next runs serverless for about $0.05 per month: that's
why the core stays serverless and EKS is a lab (see design decision #11 in the README).

## Known limits and next steps

- **One node, two replicas on it:** no high availability. Production would use several nodes
  across AZs, `topologySpreadConstraints` and a PodDisruptionBudget.
- **The CNI permissions sit on the node role** (`AmazonEKS_CNI_Policy`): any process that gets the
  node's credentials could modify network interfaces. Next lab: move them to a dedicated role for
  the vpc-cni add-on and block Pod access to instance metadata, then show the before/after.
- **The image was built and pushed by hand.** Next chapter: build, scan, push and sign it in
  GitHub Actions with OIDC, to a long-lived ECR repository.
- **checkov scans this lab's own code, not the inside of the registry modules** it calls
  (`--download-external-modules`).
